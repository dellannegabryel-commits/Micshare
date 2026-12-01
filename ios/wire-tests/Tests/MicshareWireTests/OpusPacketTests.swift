import Foundation
import Testing
@testable import MicshareWire

/// Contrato do gate de codec no iOS: o parser de TOC e o plano derivado da
/// prova. Espelho dos testes JVM (`OpusPacketTest`, `CodecPlanTest`) — as três
/// plataformas têm de concordar sobre o que é "pacote de 10 ms mono".
@Suite struct OpusPacketTests {

    @Test func tocDe10MsMonoRetorna480Amostras() {
        for config in [0, 8, 12, 14] {
            let packet = Data([OpusPacket.toc(config: config)])
            #expect(
                OpusPacket.samples(packet) == 480,
                "config \(config) deveria durar 10 ms"
            )
            #expect(OpusPacket.isTenMsMono(packet))
        }
    }

    @Test func tocDe20MsNaoPassaNoGate() {
        for config in [1, 9, 15] {
            let packet = Data([OpusPacket.toc(config: config)])
            #expect(OpusPacket.samples(packet) == 960)
            #expect(!OpusPacket.isTenMsMono(packet))
        }
    }

    @Test func celtsTemAsAmostrasCertas() {
        #expect(OpusPacket.samples(Data([OpusPacket.toc(config: 16)])) == 120)
        #expect(OpusPacket.samples(Data([OpusPacket.toc(config: 17)])) == 240)
        #expect(OpusPacket.samples(Data([OpusPacket.toc(config: 18)])) == 480)
    }

    @Test func tocReservadoECodeAgregadoSaoRecusados() {
        for config in 28...31 {
            let packet = Data([OpusPacket.toc(config: config)])
            #expect(OpusPacket.samples(packet) == nil)
            #expect(!OpusPacket.isTenMsMono(packet))
        }
        // code 3 precisa do octeto extra de contagem: o gate não tenta parsear.
        let agregado = Data([OpusPacket.toc(config: 8, code: 3)])
        #expect(OpusPacket.frameCount(agregado) == nil)
    }

    @Test func pacoteEstereoNaoPassaNoGate() {
        let stereo = Data([OpusPacket.toc(config: 8, stereo: true)])
        #expect(!OpusPacket.isMono(stereo))
        #expect(!OpusPacket.isTenMsMono(stereo))
        // A duração continua 10 ms; o que está errado é o canal.
        #expect(OpusPacket.samples(stereo) == 480)
    }

    @Test func entradaInvalidaNaoExplode() {
        #expect(OpusPacket.samples(Data()) == nil)
        #expect(OpusPacket.frameCount(Data([0x40]), offset: 4) == nil)
        #expect(!OpusPacket.isMono(Data()))
    }
}

@Suite struct CodecPlanTests {

    @Test func opusSoApareceQuandoProvaPassa() {
        let provado = CodecProof.proven(detail: "libopus 1.6.1")
        let falho = CodecProof.notProven(reason: "encoder indisponível")
        #expect(CodecPlanner.availableCodecs(falho) == ["pcm16"])
        #expect(CodecPlanner.availableCodecs(provado) == ["pcm16", "opus"])
    }

    @Test func pedidoSemProvaViraPcm() {
        let falho = CodecProof.notProven(reason: "x")
        #expect(CodecPlanner.planFor(requested: "opus", proof: falho) == "pcm16")
        #expect(CodecPlanner.planFor(requested: "g722", proof: .proven(detail: "y")) == "pcm16")
        #expect(CodecPlanner.planFor(requested: "opus", proof: .proven(detail: "y")) == "opus")
    }

    @Test func judgeExigePacotesDe10ms() {
        let bons = (0..<50).map { _ in
            Data([OpusPacket.toc(config: 14)] + [UInt8](repeating: 3, count: 28))
        }
        if case .notProven(let motivo) = CodecPlanner.judge(bons) {
            #expect(Bool(false), "50 pacotes mono de 10 ms deveriam provar: \(motivo)")
        }

        var ruins = bons
        ruins[7] = Data([OpusPacket.toc(config: 15)]) // 20 ms
        if case .notProven(let motivo) = CodecPlanner.judge(ruins) {
            #expect(motivo.contains("pacote 7"))
        } else {
            #expect(Bool(false), "um pacote de 20 ms não pode provar o codec")
        }

        if case .proven = CodecPlanner.judge(Array(bons.dropLast())) {
            #expect(Bool(false), "49 pacotes não deveriam bastar")
        }
    }
}

@Suite struct AudioFrameOpusTests {

    @Test func payloadOpusEscreveCodec1() {
        let pacote = Data([OpusPacket.toc(config: 14)] + [UInt8](repeating: 5, count: 28))
        let datagrama = AudioFrame.encodePayload(
            seq: 7, captureTsMs: 1234, codec: AudioFrame.codecOpus, payload: pacote
        )
        #expect(datagrama.count == 16 + 29)
        #expect(datagrama[15] == 1)
        #expect(datagrama[14] == MicshareProtocol.channels)

        let decoded = AudioFrame.decode(datagrama)
        #expect(decoded?.codec == AudioFrame.codecOpus)
        #expect(decoded?.seq == 7)
        #expect(decoded?.captureTsMs == 1234)
        #expect(decoded?.payload == pacote)
    }

    @Test func pcmContinuaNoFormatoDeSempre() {
        let datagrama = AudioFrame.encode(seq: 0, captureTsMs: 0, flags: 0, pcm: [1, 2, 3])
        #expect(datagrama.count == 16 + 6)
        #expect(datagrama[15] == 0)
        // payload little-endian: amostra 1 -> 01 00
        #expect(Array(datagrama[16..<18]) == [0x01, 0x00])
    }

    @Test func decodeRejeitaCodecCanalETamanhoForaDoContrato() {
        let base = AudioFrame.encodePayload(
            seq: 0, captureTsMs: 0, codec: AudioFrame.codecOpus, payload: Data(repeating: 1, count: 20)
        )
        var codecInvalido = base
        codecInvalido[15] = 2
        #expect(AudioFrame.decode(codecInvalido) == nil)

        var canaisInvalidos = base
        canaisInvalidos[14] = 2
        #expect(AudioFrame.decode(canaisInvalidos) == nil)

        var truncado = base
        truncado.removeLast()
        #expect(AudioFrame.decode(truncado) == nil)
    }
}
