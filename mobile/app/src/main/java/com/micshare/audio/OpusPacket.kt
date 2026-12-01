package com.micshare.audio

/**
 * Leitura do cabeçalho (TOC) de um pacote Opus, sem tocar em código nativo.
 *
 * RFC 6716 §3.1: o primeiro byte do pacote (TOC) carrega `config` (5 bits),
 * `estéreo` (1 bit) e `code` (2 bits, número de frames). É o único jeito de
 * conferir a duração de um pacote antes de decodificar, e o gate do codec
 * depende exatamente disso: um pacote que não dura 10 ms não pode entrar no
 * pipeline do PC, que conta 480 amostras por frame.
 *
 * Classe pura (sem `android.*`, sem JNI) para ser testada na JVM, no mesmo
 * espírito de [FrameAssembler].
 */
object OpusPacket {

    /** Duração de cada config em unidades de 1/8 ms (2.5 ms = 20). */
    private val FRAME_EIGHTHS = intArrayOf(
        // 0-3: narrowband
        80, 160, 320, 480,
        // 4-7: mediumband
        80, 160, 320, 480,
        // 8-11: wideband
        80, 160, 320, 480,
        // 12-13: super-wideband
        80, 160,
        // 14-15: fullband (hybrid)
        80, 160,
        // 16-19: CELT narrowband
        20, 40, 80, 160,
        // 20-23: CELT wideband
        20, 40, 80, 160,
        // 24-27: CELT super-wideband
        20, 40, 80, 160,
        // 28-31: reservados
        -1, -1, -1, -1,
    )

    /** Número de frames do pacote, ou `null` se o pacote não é verificável. */
    fun frameCount(packet: ByteArray, offset: Int = 0): Int? {
        if (offset < 0 || offset >= packet.size) return null
        return when (val code = packet[offset].toInt() and 0x03) {
            0 -> 1
            1, 2 -> 2
            // code 3 traz a contagem num octeto extra; o gate não precisa dele
            // (um pacote agregado nunca é o que um encode de 10 ms produz), e
            // aceitá-lo abriria a porta para durações que não podemos conferir.
            else -> null
        }
    }

    /** `true` se o bit de estéreo está desligado. */
    fun isMono(packet: ByteArray, offset: Int = 0): Boolean {
        if (offset < 0 || offset >= packet.size) return false
        return (packet[offset].toInt() shr 2) and 0x01 == 0
    }

    /**
     * Amostras por canal que o pacote representa em [sampleRate], ou `null` se
     * o TOC é inválido/reservado.
     */
    fun samples(packet: ByteArray, offset: Int = 0, sampleRate: Int = 48_000): Int? {
        if (offset < 0 || offset >= packet.size) return null
        val toc = packet[offset].toInt() and 0xFF
        val config = toc shr 3
        val eighths = FRAME_EIGHTHS[config]
        if (eighths < 0) return null
        val frames = frameCount(packet, offset) ?: return null
        // Duração em oitavos de ms -> amostras: eighths/8 ms * rate/1000,
        // tudo em Inteiro: (frames * eighths * rate) / 8000.
        val amostras = frames.toLong() * eighths * sampleRate / 8_000L
        return if (amostras > Int.MAX_VALUE) null else amostras.toInt()
    }

    /**
     * `true` se o pacote é exatamente um frame mono de 10 ms — o que o pipeline
     * do PC aceita.
     */
    fun isTenMsMono(packet: ByteArray, offset: Int = 0, sampleRate: Int = 48_000): Boolean =
        isMono(packet, offset) && samples(packet, offset, sampleRate) == 480
}
