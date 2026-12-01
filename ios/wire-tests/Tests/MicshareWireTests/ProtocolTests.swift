import Foundation
import Testing
@testable import MicshareWire

/// Contrato do wire format (header de 16 bytes BE + PCM little-endian) e do JSON de controle.
@Suite struct ProtocolTests {
    @Test func audioHeaderMatchesRustLayout() throws {
        let datagram = AudioFrame.encode(seq: 7, captureTsMs: 0x0102_0304, flags: AudioFrame.flagMuted,
                                         pcm: [0x0102, Int16(bitPattern: 0xFEFF)])
        let bytes = [UInt8](datagram)
        #expect(bytes.count == 20)
        #expect(Array(bytes[0..<2]) == [0x4D, 0x53])  // magic "MS"
        #expect(bytes[2] == 1)                         // version
        #expect(bytes[3] == 0x02)                      // MUTED
        #expect(Array(bytes[4..<8]) == [0, 0, 0, 7])   // seq BE
        #expect(Array(bytes[8..<12]) == [1, 2, 3, 4])  // capture_ts BE
        #expect(Array(bytes[12..<14]) == [0, 4])       // payload_len
        #expect(bytes[14] == 1)                        // channels
        #expect(bytes[15] == 0)                        // pcm16
        #expect(Array(bytes[16..<18]) == [0x02, 0x01]) // 0x0102 LE
        #expect(Array(bytes[18..<20]) == [0xFF, 0xFE]) // -257 LE
    }

    @Test func frameAssemblerCarriesPartialReads() {
        var assembler = FrameAssembler(frameSamples: 4)
        #expect(assembler.write(1) == nil)
        #expect(assembler.write(2) == nil)
        #expect(assembler.write(3) == nil)
        #expect(assembler.write(4) == [1, 2, 3, 4])
        #expect(assembler.write(5) == nil)
    }

    @Test func helloJSONUsesServerFieldNames() throws {
        let json = ControlMessage.hello(version: 1, token: "", sampleRate: 48_000, channels: 1,
                                        codec: "pcm16", frameMs: 10, codecs: ["pcm16"]).json()
        let object = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        #expect(object["t"] as? String == "hello")
        #expect(object["sampleRate"] as? Int == 48_000)
        #expect(object["frameMs"] as? Int == 10)
        #expect(object["codecs"] as? [String] == ["pcm16"])
    }

    @Test func helloDeclaraCodecsProvados() throws {
        // A lista vazia é o caminho do cliente antigo: sem prova, sem Opus.
        let json = ControlMessage.hello(version: 1, token: "", sampleRate: 48_000, channels: 1,
                                        codec: "opus", frameMs: 10, codecs: ["pcm16", "opus"]).json()
        let object = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        #expect(object["codecs"] as? [String] == ["pcm16", "opus"])
    }

    @Test func codecMessageRoundtrip() throws {
        let parsed = ControlMessage.parse(#"{"t":"codec","codec":"pcm16"}"#)
        if case let .codec(codec)? = parsed {
            #expect(codec == "pcm16")
        } else {
            #expect(Bool(false), "esperava .codec, veio \(String(describing: parsed))")
        }
        #expect(ControlMessage.codec("pcm16").json().contains("\"t\":\"codec\""))
    }

    @Test func welcomeRoundtrip() throws {
        let text = #"{"t":"welcome","sessionId":"c1f0","audioPort":41235,"targetBufferMs":30,"codec":"pcm16","muted":true,"volume":1.25}"#
        guard case let .welcome(sessionId, audioPort, buffer, codec, muted, volume) = ControlMessage.parse(text) else {
            throw Issue("welcome não decodificado")
        }
        #expect(sessionId == "c1f0")
        #expect(audioPort == 41235)
        #expect(buffer == 30)
        #expect(codec == "pcm16")
        #expect(muted == true)
        #expect(volume == 1.25)
    }

    @Test func firstPingOmitsOffset() throws {
        let json = ControlMessage.ping(id: 1, t0Ms: 10, offsetMs: nil).json()
        let object = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        #expect(object["offsetMs"] == nil)
        #expect(object["t0Ms"] as? Double == 10)
    }
}

private struct Issue: Error, CustomStringConvertible {
    let description: String
    init(_ text: String) { description = text }
}
