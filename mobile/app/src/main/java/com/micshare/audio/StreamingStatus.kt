package com.micshare.audio

import com.micshare.protocol.Protocol

/**
 * Estado do streaming de áudio, publicado pelo [AudioCaptureService].
 *
 * @property active `true` enquanto o serviço transmite.
 * @property framesSent frames enviados desde o início do streaming.
 * @property bytesSent bytes enviados desde o início do streaming.
 * @property muted `true` quando o microfone está mutado.
 * @property error última falha ocorrência (ou `null`).
 */
data class StreamingStatus(
    val active: Boolean = false,
    val framesSent: Long = 0,
    val bytesSent: Long = 0,
    val sampleRate: Int = Protocol.SAMPLE_RATE,
    val muted: Boolean = false,
    val error: String? = null,
    /** Frames enviados no último segundo (FPS rolante). */
    val framesPerSecond: Int = 0,
    /** Codec realmente em uso no ar (`pcm16`/`opus`) — não a preferência pedida. */
    val codec: String = Protocol.CODEC_PCM16,
    /** `true` se o app pediu Opus e teve de cair para PCM durante a stream. */
    val codecFallback: Boolean = false,
    /** Pico do último bloco medido (dBFS, piso -60). */
    val peakDb: Float = LevelMeter.FLOOR_DB,
    /** RMS do último bloco medido (dBFS, piso -60). */
    val rmsDb: Float = LevelMeter.FLOOR_DB,
) {
    /** Alias para compatibilidade com nomenclatura curta. */
    val fps: Int get() = framesPerSecond
}
