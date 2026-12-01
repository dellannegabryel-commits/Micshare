package com.micshare.audio

import com.micshare.protocol.Protocol

/**
 * Encoder Opus do celular: wrapper do libopus vendorizado
 * (`mobile/third_party/opus`) via `mobile/app/src/main/cpp/opus_jni.c`.
 *
 * Contrato com o C:
 * - o handle é um `Long` opaco, e **o Kotlin é o dono da idempotência**:
 *   [close] zera o handle antes de chamar `nativeClose`, porque liberar o mesmo
 *   ponteiro duas vezes no C é double-free (derruba o processo e o serviço de
 *   foreground junto — verificado empíricamente, não hipótese);
 * - `opus_encode` devolve `< 0` em erro; nada aqui decide o que fazer com o
 *   erro além de lançá-lo, para o chamador cair em PCM;
 * - toda entrada native é envolvida em `catch (Throwable)`: um
 *   `UnsatisfiedLinkError` é `Error`, não `Exception`, e deixar ele vazar mata
 *   o app em vez de degradar para PCM.
 *
 * Uma instância codifica uma stream; não é reutilizável entre sessões (o estado
 * preditivo do codec pertence à sessão).
 */
class OpusEncoder(
    private val sampleRate: Int = Protocol.SAMPLE_RATE,
    private val channels: Int = Protocol.CHANNELS,
    private val bitrate: Int = Protocol.OPUS_BITRATE,
    private val complexity: Int = Protocol.OPUS_COMPLEXITY,
) {

    private var handle: Long = 0L

    /** Buffer de saída reutilizado: 100 codificações por segundo sem alocação. */
    private val packet = ByteArray(Protocol.OPUS_MAX_PACKET)

    /** `true` se o encoder está ativo (handle válido). */
    val isOpen: Boolean get() = handle != 0L

    /** Amostras por frame de 10 ms na taxa configurada (480 a 48 kHz). */
    private val amostrasPorFrame = sampleRate * Protocol.FRAME_MS / 1000

    fun open(): Boolean {
        if (isOpen) return true
        return try {
            handle = nativeCreate(sampleRate, channels, OPUS_APP_VOIP, bitrate, complexity)
            handle != 0L
        } catch (t: Throwable) {
            handle = 0L
            false
        }
    }

    /**
     * Codifica um frame de [Protocol.FRAME_SAMPLES] amostras mono.
     *
     * Retorna o pacote Opus (comprimento validado pelo chamador via
     * [OpusPacket.isTenMsMono]) ou `null` em qualquer falha — o chamador decide
     * o fallback, que é PCM.
     */
    fun encode(pcm: ShortArray): ByteArray? {
        if (!isOpen || pcm.size != amostrasPorFrame) return null
        return try {
            val written = nativeEncode(handle, pcm, packet)
            if (written <= 0 || written > packet.size) {
                null
            } else {
                packet.copyOf(written)
            }
        } catch (t: Throwable) {
            null
        }
    }

    /** Libera o codec. Idempotente por construção. */
    fun close() {
        val owned = handle
        handle = 0L
        if (owned == 0L) return
        try {
            nativeClose(owned)
        } catch (t: Throwable) {
            // Sem ação: o native já foi liberado junto com o processo.
        }
    }

    /** Versão do libopus embutido (aparece no log do probe e na UI de diagnóstico). */
    fun version(): String? = try {
        nativeVersion()
    } catch (t: Throwable) {
        null
    }

    private external fun nativeCreate(
        sampleRate: Int,
        channels: Int,
        application: Int,
        bitrate: Int,
        complexity: Int,
    ): Long

    private external fun nativeEncode(handle: Long, pcm: ShortArray, out: ByteArray): Int

    private external fun nativeClose(handle: Long)

    private external fun nativeVersion(): String

    companion object {
        private const val OPUS_APP_VOIP = Protocol.OPUS_APPLICATION_VOIP

        @Volatile
        private var loaded = false

        /**
         * Carrega `libmicshare_opus.so`. `false` em aparelho sem a ABI (ou build
         * sem NDK): o probe vê isso e Opus nunca aparece no seletor — o caminho
         * de stream não toca código nativo.
         */
        fun ensureLoaded(): Boolean = try {
            if (!loaded) {
                System.loadLibrary("micshare_opus")
                loaded = true
            }
            true
        } catch (t: Throwable) {
            false
        }
    }
}
