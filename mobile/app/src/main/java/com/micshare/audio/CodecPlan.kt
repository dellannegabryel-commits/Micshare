package com.micshare.audio

import com.micshare.protocol.Protocol

/**
 * Plano de codec do celular — espelho de [AudioSourcePlanner]: o que o usuário
 * pode escolher é derivado do que foi **comprovado**, não do que a API diz que
 * existe.
 *
 * Puro (sem `android.*`, sem JNI) para ser testado na JVM.
 */

/** Resultado do probe de codec neste aparelho/build. */
sealed interface CodecProof {

    /** Detalhe legível (versão do libopus e contagem de pacotes). */
    data class Proven(val detail: String) : CodecProof

    /** Motivo pelo qual Opus não pode ser oferecido. */
    data class NotProven(val reason: String) : CodecProof
}

object CodecPlanner {

    /** Codecs listáveis no seletor: PCM sempre; Opus só com prova. */
    fun availableCodecs(proof: CodecProof): List<String> = when (proof) {
        is CodecProof.Proven -> listOf(Protocol.CODEC_PCM16, Protocol.CODEC_OPUS)
        is CodecProof.NotProven -> listOf(Protocol.CODEC_PCM16)
    }

    /** Lista que vai em `hello.codecs` (o PC só concede o que está aqui). */
    fun helloCodecs(proof: CodecProof): List<String> = availableCodecs(proof)

    /**
     * Converte a escolha do usuário no codec a pedir. Anything desconhecido ou
     * não comprovado vira PCM — o piso do protocolo.
     */
    fun planFor(requested: String, proof: CodecProof): String {
        val available = availableCodecs(proof)
        return if (requested in available) requested else Protocol.CODEC_PCM16
    }

    /** Rótulo para a UI. Codec desconhecido aparece cru: mentir aqui esconde bug. */
    fun label(codec: String): String = when (codec) {
        Protocol.CODEC_OPUS -> "Opus 24 kbit/s"
        Protocol.CODEC_PCM16 -> "PCM s16le"
        else -> codec
    }

    /** Rodapé do seletor: por que Opus não aparece. */
    fun unavailableReason(proof: CodecProof): String? = when (proof) {
        is CodecProof.NotProven -> proof.reason
        is CodecProof.Proven -> null
    }
}
