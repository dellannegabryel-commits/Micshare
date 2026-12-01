package com.micshare.audio

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Testes do parser de TOC (RFC 6716 §3.1) com bytes escritos à mão — sem
 * Robolectric, sem JNI, roda na JVM como o resto da suíte.
 *
 * O gate do codec inteiro depende daqui: se a duração lida do TOC não for 480
 * amostras mono, o pacote não pode entrar no pipeline do PC.
 */
class OpusPacketTest {

    /** TOC: config (5 bits high), estéreo (1 bit), code de frames (2 bits). */
    private fun toc(config: Int, stereo: Boolean = false, code: Int = 0): ByteArray =
        byteArrayOf(((config shl 3) or (if (stereo) 4 else 0) or (code and 3)).toByte())

    @Test
    fun toc_de_10ms_mono_retorna_480_amostras() {
        // configs com 10 ms como primeiro tamanho: 0 (NB), 8 (WB), 14 (fullband).
        for (config in listOf(0, 8, 12, 14)) {
            assertEquals(
                "config $config deveria durar 10 ms",
                480,
                OpusPacket.samples(toc(config)) ?: -1,
            )
            assertTrue(OpusPacket.isTenMsMono(toc(config)))
        }
    }

    @Test
    fun toc_de_20ms_nao_passa_no_gate_de_10ms() {
        // config 1/9/15: segunda duração da tabela = 20 ms → 960 amostras.
        for (config in listOf(1, 9, 15)) {
            assertEquals(960, OpusPacket.samples(toc(config)) ?: -1)
            assertFalse("20 ms não é o que o PC aceita", OpusPacket.isTenMsMono(toc(config)))
        }
    }

    @Test
    fun celts_de_2_5_e_5_ms_tem_as_amostras_certas() {
        assertEquals(120, OpusPacket.samples(toc(16)) ?: -1) // CELT 2.5 ms
        assertEquals(240, OpusPacket.samples(toc(17)) ?: -1) // CELT 5 ms
        assertEquals(480, OpusPacket.samples(toc(18)) ?: -1) // CELT 10 ms
    }

    @Test
    fun toc_reservado_e_rejeitado() {
        for (config in 28..31) {
            assertNull("config $config é reservado", OpusPacket.samples(toc(config)))
            assertFalse(OpusPacket.isTenMsMono(toc(config)))
        }
        // 0xFF: config 31 + estéreo + code 3 — nada aproveitável.
        assertNull(OpusPacket.samples(byteArrayOf(0xFF.toByte())))
    }

    @Test
    fun pacote_estereo_nao_passa_no_gate() {
        val stereo = toc(8, stereo = true)
        assertFalse(OpusPacket.isMono(stereo))
        assertFalse(OpusPacket.isTenMsMono(stereo))
        // A duração continua 10 ms; é o canal que está errado para o protocolo.
        assertEquals(480, OpusPacket.samples(stereo) ?: -1)
    }

    @Test
    fun code_de_dois_frames_nao_e_um_frame_de_10ms() {
        // code 1: dois frames iguais → 20 ms de áudio no pacote.
        val agregado = toc(8, code = 1)
        assertEquals(2, OpusPacket.frameCount(agregado))
        assertEquals(960, OpusPacket.samples(agregado) ?: -1)
        assertFalse(OpusPacket.isTenMsMono(agregado))
    }

    @Test
    fun code_tres_exige_octeto_extra_e_e_recusado() {
        // code 3 traz a contagem no byte seguinte; o gate não tenta parsear.
        assertNull(OpusPacket.frameCount(toc(8, code = 3)))
        assertNull(OpusPacket.samples(toc(8, code = 3)))
    }

    @Test
    fun offset_e_respeitado() {
        val buffer = byteArrayOf(0xE0.toByte(), 0, 0x40) // 0x40 = config 8, mono, code 0
        assertEquals(480, OpusPacket.samples(buffer, offset = 2) ?: -1)
        assertTrue(OpusPacket.isTenMsMono(buffer, offset = 2))
        // Lendo do início cairia num config reservado (28) → sem duração.
        assertNull(OpusPacket.samples(buffer))
        assertFalse(OpusPacket.isTenMsMono(buffer))
    }

    @Test
    fun entrada_invalida_devolve_null_sem_explodir() {
        assertNull(OpusPacket.samples(byteArrayOf()))
        assertNull(OpusPacket.samples(toc(8), offset = 4))
        assertNull(OpusPacket.frameCount(toc(8), offset = -1))
        assertFalse(OpusPacket.isMono(byteArrayOf()))
    }
}
