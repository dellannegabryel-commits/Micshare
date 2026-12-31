package com.micshare.audio

import kotlin.math.log10
import kotlin.math.sqrt

/**
 * Nível do áudio capturado, em dBFS.
 *
 * @property peakDb pico do último bloco medido (dBFS, piso -60).
 * @property rmsDb RMS do último bloco medido (dBFS, piso -60).
 */
data class AudioLevel(
    val peakDb: Float,
    val rmsDb: Float,
) {
    companion object {
        /** Silêncio — o piso do medidor. */
        val SILENCE = AudioLevel(LevelMeter.FLOOR_DB, LevelMeter.FLOOR_DB)
    }
}

/**
 * Medidor de nível do áudio capturado (pico e RMS em dBFS).
 *
 * Classe pura, sem API do Android: o cálculo roda na thread dedicada do
 * `AudioRecord` (que já existe) e o resultado é publicado pelo serviço de
 * captura. Nada aqui entra no caminho de tempo real do áudio — o medidor só
 * *lê* o buffer depois que ele foi montado.
 *
 * Semântica: dBFS de verdade, com **piso em -60 dBFS** (abaixo disso o
 * medidor lê silêncio, não "menos infinito"). 0 dBFS é clip.
 */
class LevelMeter {

    /**
     * Mede o pico e o RMS de um bloco PCM s16le.
     *
     * @param pcm amostras do bloco (s16le, mono).
     * @param count amostras válidas em [pcm] (o resto é ignorado).
     */
    fun measure(pcm: ShortArray, count: Int = pcm.size): AudioLevel {
        val samples = count.coerceIn(0, pcm.size)
        if (samples == 0) return AudioLevel(FLOOR_DB, FLOOR_DB)

        var peak = 0
        var sumSquares = 0.0
        for (index in 0 until samples) {
            val value = pcm[index].toInt()
            val magnitude = if (value < 0) -value else value
            if (magnitude > peak) peak = magnitude
            val normalized = magnitude.toDouble() / FULL_SCALE
            sumSquares += normalized * normalized
        }

        val rms = sqrt(sumSquares / samples)
        return AudioLevel(
            peakDb = toDb(peak.toDouble() / FULL_SCALE),
            rmsDb = toDb(rms),
        )
    }

    companion object {
        /** Piso do medidor (dBFS): silêncio. */
        const val FLOOR_DB: Float = -60f

        /** Teto do medidor (dBFS): clip. */
        const val CEILING_DB: Float = 0f

        /** Escala completa do PCM s16le (2^15). */
        const val FULL_SCALE: Int = 32768

        /**
         * Converte amplitude normalizada (0..1) em dBFS.
         *
         * O piso corta o silêncio: nada abaixo de [FLOOR_DB] é reportado.
         */
        fun toDb(normalized: Double): Float {
            if (normalized <= 0.0) return FLOOR_DB
            val db = (20.0 * log10(normalized)).toFloat()
            return if (db < FLOOR_DB) FLOOR_DB else db
        }
    }
}
