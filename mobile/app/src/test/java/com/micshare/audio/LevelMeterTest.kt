package com.micshare.audio

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.sin

/**
 * Testes do medidor de nível (dBFS com piso em -60).
 *
 * Classe pura: roda na JVM, sem aparelho e sem `AudioRecord`.
 */
class LevelMeterTest {

    private val meter = LevelMeter()

    /** Compara em dBFS com uma tolerância de 0.05 dB. */
    private fun assertDb(expected: Double, actual: Float, message: String = "") {
        assertEquals(message, expected, actual.toDouble(), 0.05)
    }

    @Test
    fun silencio_le_o_piso_de_mais_60_dbfs() {
        val level = meter.measure(ShortArray(480))

        assertDb(LevelMeter.FLOOR_DB.toDouble(), level.rmsDb, "rms")
        assertDb(LevelMeter.FLOOR_DB.toDouble(), level.peakDb, "pico")
    }

    @Test
    fun buffer_vazio_le_o_piso() {
        val level = meter.measure(ShortArray(0))

        assertDb(LevelMeter.FLOOR_DB.toDouble(), level.rmsDb, "rms")
        assertDb(LevelMeter.FLOOR_DB.toDouble(), level.peakDb, "pico")
    }

    @Test
    fun sinal_em_meia_escala_cca_menos_6_dbfs() {
        // 16384 = metade da escala completa: 20*log10(0.5) = -6.02 dBFS.
        val level = meter.measure(ShortArray(480) { 16384 })

        assertDb(-6.02, level.rmsDb, "rms")
        assertDb(-6.02, level.peakDb, "pico")
    }

    @Test
    fun meia_escala_negativa_medi_o_mesmo() {
        val level = meter.measure(ShortArray(480) { -16384 })

        assertDb(-6.02, level.rmsDb, "rms")
        assertDb(-6.02, level.peakDb, "pico")
    }

    @Test
    fun pico_em_escala_completa_cca_0_dbfs() {
        val level = meter.measure(ShortArray(480) { 32767 })

        assertDb(0.0, level.peakDb, "pico")
    }

    @Test
    fun o_pico_olha_o_valor_absoluto() {
        val pcm = ShortArray(4)
        pcm[0] = -32767
        pcm[1] = 1000
        pcm[2] = 0
        pcm[3] = 0

        val level = meter.measure(pcm)

        assertDb(0.0, level.peakDb, "pico")
    }

    @Test
    fun o_rms_de_uma_senoide_fica_3db_abaixo_do_pico() {
        // Meia escala, 10 ciclos: pico -6 dBFS, RMS -6 - 3 = -9 dBFS.
        val level = meter.measure(ShortArray(480) { index ->
            (sin(2.0 * PI * index / 48.0) * 16384.0).toInt().toShort()
        })

        assertDb(-6.02, level.peakDb, "pico")
        assertEquals("rms", -9.03, level.rmsDb.toDouble(), 0.3)
    }

    @Test
    fun so_as_amostras_declaradas_sao_medidas() {
        val pcm = ShortArray(4)
        pcm[0] = 16384
        pcm[1] = 16384
        pcm[2] = 32767
        pcm[3] = 32767

        val level = meter.measure(pcm, count = 2)

        assertDb(-6.02, level.peakDb, "pico")
    }

    @Test
    fun nada_abaixo_do_piso_e_reportado() {
        // 1 amostra de valor 1 no meio do silêncio: -90 dBFS vira o piso.
        val pcm = ShortArray(480)
        pcm[100] = 1

        val level = meter.measure(pcm)

        assertTrue(level.rmsDb >= LevelMeter.FLOOR_DB)
        assertDb(LevelMeter.FLOOR_DB.toDouble(), level.rmsDb, "rms")
    }
}
