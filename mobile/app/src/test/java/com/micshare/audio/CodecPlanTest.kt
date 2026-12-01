package com.micshare.audio

import com.micshare.protocol.Protocol
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * O contrato do seletor: Opus só existe onde foi comprovado. Mesma forma de
 * `AudioSourcePlanTest`, que filtra fontes por SDK em vez de prometer o que o
 * aparelho não tem.
 */
class CodecPlanTest {

    private val provado = CodecProof.Proven("libopus 1.6.1, 50/50 pacotes")
    private val naoProvado = CodecProof.NotProven("biblioteca nativa ausente (x86)")

    @Test
    fun opus_so_aparece_quando_a_prova_esta_aprovada() {
        assertEquals(listOf(Protocol.CODEC_PCM16), CodecPlanner.availableCodecs(naoProvado))
        assertEquals(
            listOf(Protocol.CODEC_PCM16, Protocol.CODEC_OPUS),
            CodecPlanner.availableCodecs(provado),
        )
    }

    @Test
    fun plano_para_codec_desconhecido_cai_para_pcm() {
        assertEquals(Protocol.CODEC_PCM16, CodecPlanner.planFor("g722", provado))
        assertEquals(Protocol.CODEC_PCM16, CodecPlanner.planFor("", provado))
    }

    @Test
    fun pedido_opus_sem_prova_vira_pcm() {
        // O usuário pode ter escolhido Opus e o aparelho ter reprovado no probe
        // (ex.: escolha persistida antes de um OTA quebrar o .so).
        assertEquals(Protocol.CODEC_PCM16, CodecPlanner.planFor(Protocol.CODEC_OPUS, naoProvado))
        assertEquals(Protocol.CODEC_OPUS, CodecPlanner.planFor(Protocol.CODEC_OPUS, provado))
    }

    @Test
    fun hello_codecs_nunca_mentem_para_o_pc() {
        assertEquals(listOf(Protocol.CODEC_PCM16), CodecPlanner.helloCodecs(naoProvado))
        assertEquals(
            listOf(Protocol.CODEC_PCM16, Protocol.CODEC_OPUS),
            CodecPlanner.helloCodecs(provado),
        )
    }

    @Test
    fun motivo_aparece_so_quando_indisponivel() {
        assertNull(CodecPlanner.unavailableReason(provado))
        assertNotNull(CodecPlanner.unavailableReason(naoProvado))
        assertEquals("biblioteca nativa ausente (x86)", CodecPlanner.unavailableReason(naoProvado))
    }

    @Test
    fun rotulos_sao_legiveis_na_ui() {
        assertEquals("PCM s16le", CodecPlanner.label(Protocol.CODEC_PCM16))
        assertEquals("Opus 24 kbit/s", CodecPlanner.label(Protocol.CODEC_OPUS))
        assertEquals("estranho", CodecPlanner.label("estranho"))
    }
}
