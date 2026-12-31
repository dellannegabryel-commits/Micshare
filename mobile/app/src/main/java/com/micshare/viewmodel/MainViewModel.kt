package com.micshare.viewmodel

import android.app.Application
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Build
import android.os.IBinder
import android.os.SystemClock
import androidx.core.content.ContextCompat
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.micshare.AppContainer
import com.micshare.MicshareApplication
import com.micshare.audio.AudioCaptureService
import com.micshare.audio.AudioLevel
import com.micshare.audio.AudioSourcePlanner
import com.micshare.audio.CodecPlanner
import com.micshare.audio.CodecProof
import com.micshare.audio.MicDevice
import com.micshare.audio.MicDevices
import com.micshare.audio.StreamingStatus
import com.micshare.network.ControlSession
import com.micshare.network.DiscoveredServer
import com.micshare.network.LatencyProbe
import com.micshare.protocol.ControlMessage
import com.micshare.protocol.Protocol
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Fase da sessão com o PC.
 */
enum class Phase {
    /** Nenhuma conexão ativa. */
    Idle,

    /** Handshake WebSocket em andamento. */
    Connecting,

    /** Conectado (`welcome` recebido), áudio ainda não iniciado. */
    Connected,

    /** Transmitindo áudio. */
    Streaming,

    /**
     * O controle WS caiu, mas o áudio UDP pode seguir de pé.
     *
     * Estado parcial explícito: o operador precisa saber o que ainda
     * funciona (o celular ainda envia frames para `:41235`).
     */
    ControlLost,
}

/**
 * Estado completo da UI.
 *
 * @property servers PCs descobertos na rede local.
 * @property scanning `true` enquanto a descoberta está ativa.
 * @property phase fase atual da sessão.
 * @property server PC selecionado.
 * @property sessionId identificador da sessão (vindo do `welcome`).
 * @property codec codec negociado.
 * @property muted `true` quando o microfone está mutado.
 * @property volume ganho enviado ao PC (`[0.0, 4.0]`).
 * @property stats métricas recebidas do PC (`stats`, 1 Hz).
 * @property audio estado do streaming de áudio.
 * @property audioSource fonte de áudio escolhida (`MediaRecorder.AudioSource.*`).
 * @property micDeviceId microfone escolhido (`NO_DEVICE` = padrão do sistema).
 * @property micDevices microfones disponíveis no aparelho.
 * @property agcEnabled ganho automático ligado.
 * @property error última mensagem de erro.
 * @property controlUp link de controle (WS `:41236`) vivo: handshake feito e
 *   sessão aberta. Independe do áudio — os dois links caem separados.
 * @property rttMs RTT medido pelo `ping` (ms); `null` até o primeiro `pong`.
 */
data class UiState(
    val servers: List<DiscoveredServer> = emptyList(),
    val scanning: Boolean = false,
    val phase: Phase = Phase.Idle,
    val server: DiscoveredServer? = null,
    val sessionId: String? = null,
    val codec: String? = null,
    val muted: Boolean = false,
    val volume: Float = 1f,
    val stats: ControlMessage.Stats? = null,
    val audio: StreamingStatus = StreamingStatus(),
    val audioSource: Int = AudioSourcePlanner.SOURCE_MIC,
    val micDeviceId: Int = MicDevices.NO_DEVICE,
    val micDevices: List<MicDevice> = emptyList(),
    val agcEnabled: Boolean = false,
    /** Link de controle (WS `:41236`) de pé. */
    val controlUp: Boolean = false,
    /** RTT medido pelo `ping` (ms) — `null` enquanto nenhum `pong` chegou. */
    val rttMs: Double? = null,
    /** Codec escolhido pelo usuário (a preferência; o efetivo está em [codec]). */
    val codecChoice: String = Protocol.CODEC_PCM16,
    /** Resultado do probe de codec neste aparelho/build (o que limita o seletor). */
    val codecProof: CodecProof = CodecProof.NotProven("probe ainda não rodou"),
    val error: String? = null,
) {
    /** Codecs listáveis: derivados da prova, nunca do que a API promete. */
    val codecOptions: List<String> get() = CodecPlanner.availableCodecs(codecProof)

    /** Motivo de Opus não aparecer (`null` quando ele está disponível). */
    val codecUnavailableReason: String? get() = CodecPlanner.unavailableReason(codecProof)
}

/**
 * ViewModel principal: descoberta, sessão de controle e streaming de áudio.
 */
class MainViewModel(application: Application) : AndroidViewModel(application) {

    private val container: AppContainer = (application as MicshareApplication).container

    private val _state = MutableStateFlow(UiState())
    val state: StateFlow<UiState> = _state.asStateFlow()

    /**
     * Nível do áudio capturado (pico/RMS em dBFS), publicado a 20 Hz.
     *
     * Fica fora do [UiState] de propósito: o medidor do console é a única
     * coisa que precisa reagir a 20 Hz — o resto da tela não pode ser
     * recomposto a cada frame de 10 ms.
     */
    private val _level = MutableStateFlow(AudioLevel.SILENCE)
    val level: StateFlow<AudioLevel> = _level.asStateFlow()

    private var discoveryJob: Job? = null
    private var controlJob: Job? = null
    private var audioJob: Job? = null
    private var levelJob: Job? = null
    private var pingJob: Job? = null
    private var controlSession: ControlSession? = null
    private var audioBinder: AudioCaptureService.LocalBinder? = null
    private var serviceConnection: ServiceConnection? = null

    /** Porta UDP informada pelo `welcome` (usada para reiniciar o streaming). */
    private var audioPort: Int = Protocol.AUDIO_PORT

    /**
     * Sonda de latência (o PC é quem mede: precisa do offset entre os
     * relógios, publicado aqui no `ping` seguinte).
     */
    private val latencyProbe = LatencyProbe { phoneClockMs() }

    init {
        viewModelScope.launch {
            container.settings.settings.collect { settings ->
                _state.update {
                    it.copy(
                        audioSource = settings.audioSource,
                        micDeviceId = settings.micDeviceId,
                        agcEnabled = settings.agcEnabled,
                        codecChoice = settings.codec,
                    )
                }
            }
        }
        refreshMicDevices()
        probeCodec()
        startDiscovery()
    }

    // ---------------------------------------------------------------- discovery

    /** Inicia a escuta do beacon de descoberta. */
    fun startDiscovery() {
        if (discoveryJob?.isActive == true) return

        discoveryJob = viewModelScope.launch {
            _state.update { it.copy(scanning = true) }
            container.beaconListener.servers()
                .catch { error ->
                    _state.update {
                        it.copy(scanning = false, error = "falha na descoberta: ${error.message}")
                    }
                }
                .collect(::onServerFound)
        }
    }

    /** Para a escuta do beacon. */
    fun stopDiscovery() {
        discoveryJob?.cancel()
        discoveryJob = null
        _state.update { it.copy(scanning = false) }
    }

    /**
     * Reinicia a varredura do beacon (refresh manual do operador).
     *
     * Diferente de [startDiscovery], que é no-op se já está varrendo: aqui a
     * varredura recomeça de verdade.
     */
    fun refreshDiscovery() {
        stopDiscovery()
        startDiscovery()
    }

    /** Atualiza a lista de servidores com o beacon recebido. */
    private fun onServerFound(server: DiscoveredServer) {
        _state.update { current ->
            val now = System.currentTimeMillis()
            val updated = current.servers
                .filterNot { it.host == server.host }
                .plus(server)
                .filter { now - it.lastSeenMillis <= SERVER_TTL_MS }
                .sortedBy { it.name.lowercase() }

            current.copy(servers = updated)
        }
    }

    // ---------------------------------------------------------------- controle

    /** Conecta ao PC e inicia o handshake (`hello` → `welcome`). */
    fun connect(server: DiscoveredServer) {
        val phase = _state.value.phase
        // `ControlLost` reconecta: o controle caiu, mas o áudio pode seguir.
        if (phase != Phase.Idle && phase != Phase.ControlLost) return

        viewModelScope.launch {
            // Reconexão: o áudio antigo precisa sair antes do novo subir
            // (`ACTION_STOP` é assíncrono — parar e subir na hora mata o
            // stream novo).
            if (phase == Phase.ControlLost) {
                stopAudioService()
                delay(150)
            }

            _state.update {
                it.copy(phase = Phase.Connecting, server = server, error = null, stats = null)
            }

            val session = runCatching {
                container.controlClient.connect(server.host, server.ctrlPort).also {
                    it.send(
                        ControlMessage.Hello(
                            v = Protocol.VERSION,
                            token = server.code,
                            sampleRate = Protocol.SAMPLE_RATE,
                            channels = Protocol.CHANNELS,
                            // Preferência filtrada pela prova do probe: pedir Opus
                            // sem prova é mentir para o servidor.
                            codec = CodecPlanner.planFor(
                                _state.value.codecChoice,
                                _state.value.codecProof,
                            ),
                            frameMs = Protocol.FRAME_MS,
                            codecs = CodecPlanner.helloCodecs(_state.value.codecProof),
                        )
                    )
                }
            }.getOrElse { error ->
                _state.update {
                    it.copy(
                        phase = Phase.Idle,
                        error = "falha ao conectar em ${server.host}: ${error.message}",
                    )
                }
                return@launch
            }

            controlSession = session
            controlJob = viewModelScope.launch { consumeControlMessages(session) }
        }
    }

    /** Encerra a sessão de controle e o streaming. */
    fun disconnect() {
        viewModelScope.launch {
            runCatching { controlSession?.send(ControlMessage.Bye) }
            runCatching { controlSession?.close() }
            controlSession = null
            controlJob?.cancel()
            controlJob = null
            pingJob?.cancel()
            pingJob = null

            stopAudioService()

            // Sem sessão, a descoberta volta a valer.
            startDiscovery()
            // Um fone pode ter sido conectado durante a sessão.
            refreshMicDevices()

            _state.update {
                it.copy(
                    phase = Phase.Idle,
                    controlUp = false,
                    server = null,
                    sessionId = null,
                    codec = null,
                    stats = null,
                    audio = StreamingStatus(),
                    rttMs = null,
                    error = null,
                )
            }
        }
    }

    /** Processa as mensagens recebidas do PC. */
    private suspend fun consumeControlMessages(session: ControlSession) {
        session.messages.collect { message ->
            when (message) {
                is ControlMessage.Welcome -> {
                    _state.update {
                        it.copy(
                            phase = Phase.Connected,
                            controlUp = true,
                            sessionId = message.sessionId,
                            codec = message.codec,
                            // O PC é o mixer: mute e ganho em vigor lá valem
                            // aqui — o slider ressincroniza após reconectar.
                            muted = message.muted,
                            volume = message.volume,
                            error = null,
                        )
                    }
                    // Conectado: a descoberta não tem mais para que serve.
                    // O beacon do PC continua chegando (1 Hz) e ia repovoando
                    // a lista de servidores sem parar, gastando bateria e
                    // PROCESSANDO frame a frame o que não interessa mais.
                    stopDiscovery()
                    startPingLoop()
                    audioPort = message.audioPort
                    // O `welcome.codec` é vinculante: o app codifica o que o PC
                    // concedeu, não o que o usuário pediu. É isso que impede o
                    // buraco negro com um PC que não tem decoder Opus.
                    startAudioService(message.audioPort, message.codec)
                }

                is ControlMessage.Stats -> _state.update { it.copy(stats = message) }

                // Re-negociação em quente: o PC trocou o codec (ou aceitou o
                // nosso downgrade para PCM). Reinicia o serviço com o novo.
                is ControlMessage.Codec -> {
                    _state.update { it.copy(codec = message.codec) }
                    restartStreamingWith(message.codec)
                }

                is ControlMessage.Pong -> {
                    latencyProbe.onPong(message.t0Ms, message.t1Ms)
                    _state.update { it.copy(rttMs = latencyProbe.rttMs) }
                }

                is ControlMessage.Error -> _state.update {
                    it.copy(error = "${message.code}: ${message.message}")
                }

                else -> Unit
            }
        }

        // O fluxo terminou: o controle WS caiu (o PC encerrou a sessão ou a
        // rede foi embora).
        //
        // O áudio UDP **não** é derrubado aqui: os dois links são
        // independentes e o operador precisa saber o que ainda funciona. O
        // celular segue emitindo frames para `:41235`; o PC é quem decide se
        // ainda aceita (a allowlist dele cai quando a sessão de controle
        // fecha — por isso o estado é "enviando sem confirmação", nunca
        // "recebendo").
        controlSession = null
        pingJob?.cancel()
        pingJob = null

        // Volta a procurar PCs (o beacon do PC é retomado quando a sessão
        // termina) — é o caminho da reconexão.
        startDiscovery()
        refreshMicDevices()
        _state.update {
            it.copy(
                controlUp = false,
                phase = if (it.audio.active) Phase.ControlLost else Phase.Idle,
                error = "controle WS caiu",
            )
        }
    }

    /**
     * Inicia o loop de `ping` (medição de latência).
     *
     * O offset medido no `pong` volta no `ping` seguinte — o PC usa para
     * traduzir o `capture_ts` (relógio do celular) para o relógio dele.
     */
    private fun startPingLoop() {
        if (pingJob?.isActive == true) return

        pingJob = viewModelScope.launch {
            var id = 0
            while (isActive) {
                id += 1
                runCatching { controlSession?.send(latencyProbe.ping(id)) }
                delay(PING_INTERVAL_MS)
            }
        }
    }

    /** Liga/desliga o mute (no PC e nos frames enviados). */
    fun toggleMute() {
        val muted = !_state.value.muted
        _state.update { it.copy(muted = muted) }
        audioBinder?.setMuted(muted)
        viewModelScope.launch {
            runCatching { controlSession?.send(ControlMessage.Mute(muted)) }
        }
    }

    /** Define o ganho de volume enviado ao PC (`[0.0, 4.0]`). */
    fun setVolume(volume: Float) {
        val clamped = volume.coerceIn(0f, 4f)
        _state.update { it.copy(volume = clamped) }
        viewModelScope.launch {
            runCatching { controlSession?.send(ControlMessage.Volume(clamped)) }
        }
    }

    // --------------------------------------------------------- entrada de áudio

    /** Escolhe a fonte de áudio (`MediaRecorder.AudioSource.*`). */
    fun setAudioSource(source: Int) {
        _state.update { it.copy(audioSource = source) }
        persistAudioInput()
    }

    /** Escolhe o microfone (`NO_DEVICE` = padrão do sistema). */
    fun setMicDevice(deviceId: Int) {
        _state.update { it.copy(micDeviceId = deviceId) }
        persistAudioInput()
    }

    /** Liga/desliga o ganho automático (AGC). */
    fun setAgcEnabled(enabled: Boolean) {
        _state.update { it.copy(agcEnabled = enabled) }
        persistAudioInput()
    }

    /**
     * Escolhe o codec. A escolha só vira pedido se o probe tiver comprovado
     * Opus neste aparelho/build — `planFor` cuida disso, e o PC confirma no
     * `welcome`.
     */
    fun setCodec(codec: String) {
        val plano = CodecPlanner.planFor(codec, _state.value.codecProof)
        _state.update { it.copy(codecChoice = plano) }
        persistAudioInput()
    }

    /**
     * Roda o probe de codec (cacheado por `(SDK, versionName)`).
     *
     * O cache não é cego: o serviço revalida **cada** pacote com
     * `OpusPacket.isTenMsMono` durante a stream, e o primeiro pacote fora do
     * contrato derruba a sessão para PCM. Um cache velho que virou mentira
     * depois de um OTA custa meio segundo de áudio, não uma sessão muda.
     */
    private fun probeCodec() {
        viewModelScope.launch {
            val context = getApplication<Application>()
            val versionName = runCatching {
                context.packageManager.getPackageInfo(context.packageName, 0).versionName
            }.getOrNull().orEmpty()
            val cacheKey = "${Build.VERSION.SDK_INT}-$versionName"

            val cached = container.settings.codecProbe(cacheKey)
            if (cached != null) {
                _state.update { it.copy(codecProof = CodecProof.Proven("cache: $cached")) }
                return@launch
            }

            val proof = withContext(Dispatchers.Default) {
                container.codecProbe.run(Build.VERSION.SDK_INT)
            }
            val detail = when (proof) {
                is CodecProof.Proven -> proof.detail
                is CodecProof.NotProven -> proof.reason
            }
            container.settings.setCodecProbe(cacheKey, proof is CodecProof.Proven, detail)
            _state.update { it.copy(codecProof = proof) }
        }
    }

    /** Reinicia o streaming com outro codec, sem derrubar a sessão de controle. */
    private fun restartStreamingWith(codec: String) {
        if (audioBinder == null) return
        viewModelScope.launch {
            val context = getApplication<Application>()
            // O encoder carrega estado preditivo da sessão: trocar codec exige
            // recriá-lo, não só mudar um flag.
            context.stopService(Intent(context, AudioCaptureService::class.java))
            delay(150)
            startAudioService(audioPort, codec)
        }
    }

    /** Relê a lista de microfones (um fone pode ter sido conectado). */
    fun refreshMicDevices() {
        val devices = MicDevices.options(getApplication())
        _state.update { it.copy(micDevices = devices) }
    }

    /** Grava a entrada de áudio escolhida. */
    private fun persistAudioInput() {
        val current = _state.value
        viewModelScope.launch {
            container.settings.setAudioInput(
                source = current.audioSource,
                deviceId = current.micDeviceId,
                agc = current.agcEnabled,
                codec = current.codecChoice,
            )
        }
    }

    /** Limpa a mensagem de erro exibida. */
    fun clearError() {
        _state.update { it.copy(error = null) }
    }

    // ------------------------------------------------------------------ áudio

    /** Sobe o serviço de foreground e liga o streaming de áudio. */
    private fun startAudioService(audioPort: Int, codec: String) {
        val context = getApplication<Application>()
        val server = _state.value.server ?: return

        val intent = Intent(context, AudioCaptureService::class.java).apply {
            putExtra(AudioCaptureService.EXTRA_HOST, server.host)
            putExtra(AudioCaptureService.EXTRA_AUDIO_PORT, audioPort)
            putExtra(AudioCaptureService.EXTRA_AUDIO_SOURCE, _state.value.audioSource)
            putExtra(AudioCaptureService.EXTRA_MIC_DEVICE_ID, _state.value.micDeviceId)
            putExtra(AudioCaptureService.EXTRA_AGC, _state.value.agcEnabled)
            putExtra(AudioCaptureService.EXTRA_CODEC, codec)
        }

        ContextCompat.startForegroundService(context, intent)

        val connection = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
                val binder = service as? AudioCaptureService.LocalBinder ?: return
                audioBinder = binder
                binder.setMuted(_state.value.muted)
                // Encoder caiu no meio da stream: o PC precisa saber, senão ele
                // fica esperando Opus e descarta o PCM que chega.
                binder.onCodecFallback = { fallback ->
                    viewModelScope.launch {
                        _state.update { it.copy(codec = fallback) }
                        runCatching { controlSession?.send(ControlMessage.Codec(fallback)) }
                    }
                }

                audioJob = viewModelScope.launch {
                    binder.status.collect { status ->
                        _state.update { current ->
                            current.copy(
                                audio = status,
                                // A fase segue os DOIS links: com o controle
                                // de pé o áudio é `Streaming`; sem controle é
                                // `ControlLost` (estado parcial explícito).
                                phase = when {
                                    !status.active -> current.phase
                                    current.controlUp -> Phase.Streaming
                                    else -> Phase.ControlLost
                                },
                            )
                        }
                    }
                }

                // O nível vem em 20 Hz: sai do `UiState` para não recompor a
                // tela inteira a cada frame de 10 ms.
                levelJob = viewModelScope.launch {
                    binder.level.collect { _level.value = it }
                }
            }

            override fun onServiceDisconnected(name: ComponentName?) {
                audioBinder = null
                audioJob?.cancel()
                audioJob = null
                levelJob?.cancel()
                levelJob = null
            }
        }

        serviceConnection = connection
        context.bindService(intent, connection, Context.BIND_AUTO_CREATE)
    }

    /** Desliga o serviço de foreground e o streaming de áudio. */
    private fun stopAudioService() {
        val context = getApplication<Application>()

        audioJob?.cancel()
        audioJob = null
        levelJob?.cancel()
        levelJob = null
        audioBinder = null
        _level.value = AudioLevel.SILENCE

        serviceConnection?.let { connection ->
            runCatching { context.unbindService(connection) }
        }
        serviceConnection = null

        val intent = Intent(context, AudioCaptureService::class.java)
            .setAction(AudioCaptureService.ACTION_STOP)
        runCatching { context.startService(intent) }
    }

    override fun onCleared() {
        stopDiscovery()
        controlJob?.cancel()
        pingJob?.cancel()
        runCatching { container.controlClient.close() }
        super.onCleared()
    }

    private companion object {
        /** Tempo de vida de um servidor sem beacon (ms). */
        const val SERVER_TTL_MS = 5_000L

        /** Intervalo entre as sondagens de latência (ms). */
        const val PING_INTERVAL_MS = 2_000L
    }
}

/**
 * Relógio do celular em ms, no domínio do `capture_ts` (u32).
 *
 * O `capture_ts` do frame é `elapsedRealtime()` truncado em 32 bits — o ping
 * precisa estar no mesmo domínio, senão o offset do PC fica errado.
 */
private fun phoneClockMs(): Double =
    (SystemClock.elapsedRealtime() and 0xFFFFFFFFL).toDouble()
