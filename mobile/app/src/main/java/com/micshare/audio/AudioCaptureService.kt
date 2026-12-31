package com.micshare.audio

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Binder
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.os.SystemClock
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import com.micshare.R
import com.micshare.network.AudioSender
import com.micshare.protocol.AudioFrame
import com.micshare.protocol.Protocol
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.isActive

/**
 * Serviço de foreground que captura o microfone e envia os frames ao PC.
 *
 * Fica em foreground para que o streaming continue com o app em segundo
 * plano (é o que exige `FOREGROUND_SERVICE_MICROPHONE`).
 *
 * O estado é exposto via [LocalBinder] — a UI observa o [StateFlow] sem
 * recorrer a estado global.
 */
class AudioCaptureService : Service() {

    private val _status = MutableStateFlow(StreamingStatus())

    /**
     * Nível do áudio capturado, publicado em taxa alta (20 Hz).
     *
     * Fica fora do [StreamingStatus] de propósito: o status completo é
     * publicado a 2 Hz (cada emissão vira uma recomposição inteira), e o
     * medidor precisa ser reativo. Quem lê só o medidor não acorda o resto
     * da tela.
     */
    private val _level = MutableStateFlow(AudioLevel.SILENCE)
    private val serviceScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    private var captureJob: Job? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var targetHost: String? = null
    private var targetPort: Int = Protocol.AUDIO_PORT
    private var sequence: Long = 0

    /** Fonte de áudio escolhida (`MediaRecorder.AudioSource`). */
    private var audioSource: Int = AudioSourcePlanner.SOURCE_MIC

    /** Microfone escolhido (`NO_DEVICE` = padrão do sistema). */
    private var micDeviceId: Int = MicDevices.NO_DEVICE

    /** AGC ligado pelo usuário (padrão: desligado — o app tem slider de volume). */
    private var agcEnabled: Boolean = false

    /** Codec concedido pelo PC no `welcome` (vinculante). */
    private var requestedCodec: String = Protocol.CODEC_PCM16

    /** Chamado quando o app cai para PCM no meio da stream (o VM avisa o PC). */
    var onCodecFallback: ((String) -> Unit)? = null

    /** Binder que expõe o estado e o controle de mute do serviço. */
    inner class LocalBinder : Binder() {
        /** Estado atual do streaming. */
        val status: StateFlow<StreamingStatus> = _status.asStateFlow()

        /** Nível capturado (pico/RMS em dBFS), atualizado a 20 Hz. */
        val level: StateFlow<AudioLevel> = _level.asStateFlow()

        /** Liga ou desliga o mute (os frames continuam sendo enviados com a flag). */
        fun setMuted(muted: Boolean) {
            _status.update { it.copy(muted = muted) }
        }

        /**
         * Ouvinte do downgrade de codec em runtime (encoder abriu e falhou no
         * meio da stream). O ViewModel usa para avisar o PC via `codec`.
         */
        var onCodecFallback: ((String) -> Unit)?
            get() = this@AudioCaptureService.onCodecFallback
            set(value) {
                this@AudioCaptureService.onCodecFallback = value
            }
    }

    private val binder = LocalBinder()

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onBind(intent: Intent): IBinder = binder

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopStreaming()
            stopSelf()
            return START_NOT_STICKY
        }

        startForegroundNotification()

        audioSource = intent?.getIntExtra(EXTRA_AUDIO_SOURCE, audioSource) ?: audioSource
        micDeviceId = intent?.getIntExtra(EXTRA_MIC_DEVICE_ID, micDeviceId) ?: micDeviceId
        agcEnabled = intent?.getBooleanExtra(EXTRA_AGC, agcEnabled) ?: agcEnabled
        requestedCodec = intent?.getStringExtra(EXTRA_CODEC) ?: requestedCodec

        val host = intent?.getStringExtra(EXTRA_HOST) ?: targetHost
        val port = intent?.getIntExtra(EXTRA_AUDIO_PORT, targetPort) ?: targetPort
        if (host.isNullOrBlank()) {
            stopSelf()
            return START_NOT_STICKY
        }

        startStreaming(host, port)
        return START_STICKY
    }

    override fun onDestroy() {
        stopStreaming()
        releaseWakeLock()
        serviceScope.cancel()
        super.onDestroy()
    }

    /** Inicia a captura e o envio de frames. */
    private fun startStreaming(host: String, port: Int) {
        if (captureJob?.isActive == true) return

        targetHost = host
        targetPort = port
        sequence = 0

        acquireWakeLock()

        captureJob = serviceScope.launch {
            val sender = AudioSender(host, port)
            _status.update { it.copy(active = true, error = null, framesSent = 0, bytesSent = 0, framesPerSecond = 0) }

            // Contadores acumulados localmente; o status só é publicado a 2 Hz
            // (cada emissão do StateFlow vira uma recomposição do Compose).
            val throttle = StatusThrottle()
            var framesSincePublish = 0
            var bytesSincePublish = 0L
            var windowStart = SystemClock.elapsedRealtime()

            // Codec em uso. O `welcome` do PC é vinculante; se o encoder falhar
            // no meio da stream, caímos para PCM **no mesmo frame** (a PCM do
            // capturador já existe) — sem buraco de `seq` e sem silêncio.
            var codec = requestedCodec
            var encoder: OpusEncoder? = null

            try {
                if (codec == Protocol.CODEC_OPUS) {
                    val candidate = OpusEncoder()
                    encoder = if (candidate.open()) candidate else null
                    if (encoder == null) {
                        codec = Protocol.CODEC_PCM16
                        _status.update { it.copy(codec = codec, codecFallback = true) }
                        onCodecFallback?.invoke(Protocol.CODEC_PCM16)
                    }
                }
                _status.update { it.copy(codec = codec) }

                // Medidor do nível capturado. O cálculo é feito aqui, na
                // thread do `AudioRecord` (que já é dedicada): o buffer do
                // frame é lido **depois** de montado, fora do caminho de
                // tempo real do áudio.
                val meter = LevelMeter()
                var lastLevelPublishMs = 0L

                AudioCapture(
                    context = applicationContext,
                    source = audioSource,
                    deviceId = micDeviceId.takeIf { it != MicDevices.NO_DEVICE },
                    includeAgc = agcEnabled,
                ).frames().collect { frame ->
                    val measured = meter.measure(frame.pcm)
                    val now = SystemClock.elapsedRealtime()
                    if (now - lastLevelPublishMs >= LEVEL_PUBLISH_INTERVAL_MS) {
                        lastLevelPublishMs = now
                        _level.value = measured
                    }

                    val flags = if (_status.value.muted) AudioFrame.FLAG_MUTED else 0
                    val seq = (sequence++ and 0xFFFFFFFFL).toInt()
                    // `val` local: `encoder` é var capturado pela closure e o
                    // Kotlin não faz smart cast dele.
                    val active = encoder
                    val opus = active?.encode(frame.pcm)
                    val datagram = if (opus != null && OpusPacket.isTenMsMono(opus)) {
                        AudioFrame.encodePayload(
                            seq = seq,
                            captureTsMs = frame.captureTsMs,
                            flags = flags,
                            codec = AudioFrame.CODEC_OPUS,
                            payload = opus,
                        )
                    } else {
                        if (active != null) {
                            // Encoder abriu mas falhou no frame: PCM daqui para
                            // a frente, e o PC é avisado.
                            active.close()
                            encoder = null
                            codec = Protocol.CODEC_PCM16
                            _status.update { it.copy(codec = codec, codecFallback = true) }
                            onCodecFallback?.invoke(codec)
                        }
                        AudioFrame.encode(
                            seq = seq,
                            captureTsMs = frame.captureTsMs,
                            flags = flags,
                            pcm = frame.pcm,
                        )
                    }
                    sender.send(datagram)
                    framesSincePublish++
                    bytesSincePublish += datagram.size
                    if (throttle.shouldPublish(now)) {
                        val elapsed = (now - windowStart).coerceAtLeast(1)
                        val fps = (framesSincePublish * 1000L / elapsed).toInt()
                        _status.update {
                            it.copy(
                                framesSent = it.framesSent + framesSincePublish,
                                bytesSent = it.bytesSent + bytesSincePublish,
                                framesPerSecond = fps,
                                peakDb = measured.peakDb,
                                rmsDb = measured.rmsDb,
                            )
                        }
                        framesSincePublish = 0
                        bytesSincePublish = 0
                        windowStart = now
                    }
                }
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (error: Exception) {
                _status.update { it.copy(error = error.message ?: error::class.simpleName) }
            } finally {
                // O handle nativo tem de voltar junto da stream: deixar o
                // encoder vivo em restart de sessão acumula memória nativa.
                encoder?.close()
                sender.close()
                _status.update { it.copy(active = false) }
            }
        }
    }

    /** Adquire o WakeLock parcial para evitar Doze durante o streaming. */
    private fun acquireWakeLock() {
        if (wakeLock != null) return
        val pm = getSystemService(PowerManager::class.java) ?: return
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Micshare::Streaming").apply {
            setReferenceCounted(false)
            acquire(WakeLockPolicy.LOCK_TIMEOUT_MS)
        }
        // Renovação periódica: o lock expira em 10 min; renovamos a cada 4 min
        // (RENEWAL_INTERVAL_MS < LOCK_TIMEOUT_MS, invariante testada em WakeLockPolicy).
        serviceScope.launch {
            while (isActive) {
                delay(WakeLockPolicy.RENEWAL_INTERVAL_MS)
                runCatching { wakeLock?.acquire(WakeLockPolicy.LOCK_TIMEOUT_MS) }
            }
        }
    }

    /** Libera o WakeLock. */
    private fun releaseWakeLock() {
        runCatching { wakeLock?.release() }
        wakeLock = null
    }

    /** Encerra a captura e o envio de frames. */
    private fun stopStreaming() {
        captureJob?.cancel()
        captureJob = null
        serviceScope.coroutineContext.cancelChildren()
        releaseWakeLock()
        _status.update { it.copy(active = false) }
        // Sem captura não há nível: o medidor volta ao piso (silêncio).
        _level.value = AudioLevel.SILENCE
    }

    /** Sobe a notificação de foreground com o tipo `microphone`. */
    private fun startForegroundNotification() {
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
        } else {
            0
        }
        ServiceCompat.startForeground(this, NOTIFICATION_ID, buildNotification(), type)
    }

    /** Constrói a notificação de foreground (com ação de parar). */
    private fun buildNotification(): Notification {
        val stopIntent = Intent(this, AudioCaptureService::class.java).setAction(ACTION_STOP)
        val pendingIntent = PendingIntent.getService(
            this,
            0,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle(getString(R.string.notification_streaming_title))
            .setContentText(getString(R.string.notification_streaming_text))
            .setSmallIcon(R.drawable.ic_mic)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(pendingIntent)
            .build()
    }

    /** Cria o canal de notificações (API 26+). */
    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return

        val manager = getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel(
            CHANNEL_ID,
            getString(R.string.notification_channel_name),
            NotificationManager.IMPORTANCE_LOW,
        )
        manager.createNotificationChannel(channel)
    }

    companion object {
        /** Canal de notificações do streaming. */
        const val CHANNEL_ID = "micshare_streaming"

        /**
         * Intervalo entre publicações do nível (ms) — 20 Hz.
         *
         * O medidor precisa ser reativo, mas 100 Hz (um frame de 10 ms) é
         * desperdício: cada emissão vira uma recomposição do Compose.
         */
        const val LEVEL_PUBLISH_INTERVAL_MS: Long = 50L

        /** ID da notificação de foreground. */
        const val NOTIFICATION_ID = 0x4D53

        /** Ação de parada do streaming. */
        const val ACTION_STOP = "com.micshare.audio.STOP"

        /** Extra com o endereço IPv4 do PC. */
        const val EXTRA_HOST = "com.micshare.audio.HOST"

        /** Extra com a porta UDP de áudio. */
        const val EXTRA_AUDIO_PORT = "com.micshare.audio.PORT"

        /** Extra com a fonte de áudio (`MediaRecorder.AudioSource`). */
        const val EXTRA_AUDIO_SOURCE = "com.micshare.audio.SOURCE"

        /** Extra com o id do microfone escolhido. */
        const val EXTRA_MIC_DEVICE_ID = "com.micshare.audio.MIC_DEVICE_ID"

        /** Extra que liga o AGC (padrão: desligado). */
        const val EXTRA_AGC = "com.micshare.audio.AGC"

        /** Extra com o codec concedido pelo PC no `welcome`. */
        const val EXTRA_CODEC = "com.micshare.audio.CODEC"
    }
}
