package com.micshare.audio

import android.util.Log
import com.micshare.protocol.Protocol

/**
 * Julgamento puro do probe de codec.
 *
 * Separado do código que fala com o JNI para ser testável na JVM: é esta regra
 * que decide se Opus aparece no seletor, e errá-la é entregar um codec que
 * produz silêncio.
 */
object CodecProbeJudge {

    /** Frames sintéticos a codificar (50 = 0,5 s de áudio, budget de ~1,5 s). */
    const val FRAMES = 50

    /** Faixa de tamanho médio de pacote que confirma o bitrate de 24 kbit/s. */
    private const val TAMANHO_MEDIO_MIN = 8
    private const val TAMANHO_MEDIO_MAX = 120

    /**
     * Avalia os pacotes produzidos pelo encoder.
     *
     * Cada pacote precisa ser mono e durar exatamente 10 ms (480 amostras), o
     * contrário do que um build quebrado, uma ABI errada ou um encoder de
     * outra configuração entregaria.
     */
    fun judge(
        packets: List<ByteArray>,
        sampleRate: Int = Protocol.SAMPLE_RATE,
        framesExpected: Int = FRAMES,
        dentroDoBudget: Boolean = true,
    ): CodecProof {
        if (!dentroDoBudget) {
            return CodecProof.NotProven("probe estourou o budget de tempo")
        }
        if (packets.size < framesExpected) {
            return CodecProof.NotProven(
                "encoder produziu ${packets.size}/${framesExpected} pacotes",
            )
        }
        for ((index, packet) in packets.withIndex()) {
            if (packet.isEmpty() || packet.size > Protocol.OPUS_MAX_PACKET) {
                return CodecProof.NotProven("pacote $index com tamanho impossível: ${packet.size}")
            }
            if (!OpusPacket.isTenMsMono(packet, sampleRate = sampleRate)) {
                return CodecProof.NotProven(
                    "pacote $index não é 10 ms mono (TOC 0x%02X)".format(packet[0]),
                )
            }
        }
        val media = packets.sumOf { it.size } / packets.size
        if (media !in TAMANHO_MEDIO_MIN..TAMANHO_MEDIO_MAX) {
            return CodecProof.NotProven("tamanho médio fora do bitrate alvo: $media B")
        }
        return CodecProof.Proven("libopus, ${packets.size}/$framesExpected pacotes, média ${media}B")
    }
}

/**
 * Probe de codec do aparelho.
 *
 * Roda fora da main thread na abertura do app, **sem** abrir `AudioRecord`, sem
 * permissão de microfone e sem audio focus: ele codifica um senoide sintética.
 * A razão é o gate — se o probe dependesse do microfone, um app sem permissão
 * negaria o codec para sempre.
 */
class CodecProbe {

    /**
     * @param sdkInt `Build.VERSION.SDK_INT`, usado só na mensagem de diagnóstico.
     */
    fun run(sdkInt: Int): CodecProof {
        if (!OpusEncoder.ensureLoaded()) {
            return CodecProof.NotProven("libmicshare_opus.so indisponível (API $sdkInt)")
        }
        val encoder = OpusEncoder()
        if (!encoder.open()) {
            encoder.close()
            return CodecProof.NotProven("opus_encoder_create falhou (API $sdkInt)")
        }

        val version = encoder.version() ?: "desconhecida"
        val pcm = ShortArray(Protocol.FRAME_SAMPLES)
        val packets = ArrayList<ByteArray>(CodecProbeJudge.FRAMES)
        val startedAt = System.nanoTime()
        var falhou = false

        for (frame in 0 until CodecProbeJudge.FRAMES) {
            for (i in pcm.indices) {
                val t = (frame * Protocol.FRAME_SAMPLES + i).toDouble() / Protocol.SAMPLE_RATE
                // 1 kHz em amplitude média: o suficiente para o VBR gastar bits.
                pcm[i] = (12_000.0 * Math.sin(2.0 * Math.PI * 1_000.0 * t)).toInt().toShort()
            }
            val packet = encoder.encode(pcm)
            if (packet == null) {
                falhou = true
                break
            }
            packets += packet
            if (System.nanoTime() - startedAt > BUDGET_NS) break
        }
        encoder.close()

        if (falhou) {
            return CodecProof.NotProven("opus_encode falhou no frame ${packets.size} (API $sdkInt)")
        }
        val budgetOk = System.nanoTime() - startedAt <= BUDGET_NS
        val proof = CodecProbeJudge.judge(
            packets,
            framesExpected = CodecProbeJudge.FRAMES,
            dentroDoBudget = budgetOk,
        )
        // A versão do libopus vai no detalhe: é ela que distingue "este build tem
        // a biblioteca X" de "o aparelho é ruim". O `judge` já prefixa "libopus",
        // então injetamos a versão ali em vez de concatenar e duplicar a palavra.
        // `opus_get_version_string()` já devolve "libopus 1.6.1" — o `judge`
        // prefixa a palavra, então aqui só injetamos a versão dela.
        val final = when (proof) {
            is CodecProof.Proven -> CodecProof.Proven(proof.detail.replaceFirst("libopus", version))
            is CodecProof.NotProven -> CodecProof.NotProven("${proof.reason} ($version)")
        }
        // O gate do roadmap é "a linha de log do probe aparece, e o seletor bate
        // com ela" — sem log não há como auditar um aparelho remoto.
        when (final) {
            is CodecProof.Proven -> Log.i(TAG, "opus provado: ${final.detail}")
            is CodecProof.NotProven -> Log.i(TAG, "opus indisponível: ${final.reason}")
        }
        return final
    }

    private companion object {
        /** 1,5 s em nanossegundos. */
        const val BUDGET_NS = 1_500_000_000L

        /** Marca do logcat usada no checklist de hardware. */
        const val TAG = "MicshareCodec"
    }
}
