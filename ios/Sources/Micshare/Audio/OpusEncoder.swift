import AVFoundation
import Foundation
import MicshareWire

/// Encoder Opus do iOS usando o codec nativo da Apple (`kAudioFormatOpus`),
/// sem vendorizar libopus: o AudioToolbox expõe um encoder Opus desde iOS 17, e
/// o pacote que ele produz é o elementary stream da RFC 6716 que o PC decodifica.
///
/// A duração de 10 ms é **configurada e verificada**, não assumida: a Apple não
/// documenta que 480 amostras por pacote é aceito, então [encode] recusa qualquer
/// pacote cujo TOC não declare 10 ms mono, e o probe reprova o codec inteiro se
/// isso acontecer — o pior caso vira "Opus não aparece no seletor", nunca
/// áudio mudo.
final class OpusEncoder {

    enum Error: LocalizedError {
        case converterUnavailable
        case badPacket(String)

        var errorDescription: String? {
            switch self {
            case .converterUnavailable: return "AVAudioConverter opus indisponível"
            case let .badPacket(reason): return "pacote opus inválido: \(reason)"
            }
        }
    }

    private let converter: AVAudioConverter
    private let outputFormat: AVAudioFormat
    private let framesPerPacket: AVAudioFrameCount
    private let packetBuffer: AVAudioCompressedBuffer

    /// - Parameter bitrate: alvo em bits/s (24_000 no protocolo).
    init(sampleRate: Double = 48_000, channels: Int = 1, bitrate: Int = 24_000) throws {
        self.framesPerPacket = AVAudioFrameCount(sampleRate / 100.0) // 10 ms

        var description = AudioStreamBasicDescription(
            mSampleRate: sampleRate,
            mFormatID: kAudioFormatOpus,
            mFormatFlags: 0,
            mBytesPerPacket: 0,
            mFramesPerPacket: UInt32(framesPerPacket),
            mBytesPerFrame: 0,
            mChannelsPerFrame: UInt32(channels),
            mBitsPerChannel: 0,
            mReserved: 0
        )
        guard let opus = AVAudioFormat(streamDescription: &description) else {
            throw Error.converterUnavailable
        }
        self.outputFormat = opus

        guard let pcm = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: sampleRate,
            channels: AVAudioChannelCount(channels),
            interleaved: true
        ) else {
            throw Error.converterUnavailable
        }
        guard let converter = AVAudioConverter(from: pcm, to: opus) else {
            throw Error.converterUnavailable
        }
        // A Apple só aceita certos bitrate; o mais próximo do alvo é o que vale.
        if let rates = converter.applicableEncodeBitRates?.map(\.intValue), !rates.isEmpty {
            converter.bitRate = rates.min { abs($0 - bitrate) < abs($1 - bitrate) } ?? bitrate
        } else {
            converter.bitRate = bitrate
        }
        self.converter = converter
        self.packetBuffer = AVAudioCompressedBuffer(
            format: opus,
            packetCapacity: 1,
            maximumPacketSize: 1276
        )
    }

    /// Codifica exatamente um frame de 10 ms mono.
    ///
    /// - Throws: [Error.badPacket] se o pacote não for 10 ms mono — o chamador
    ///   cai para PCM nesse caso.
    func encode(_ pcm: [Int16]) throws -> Data {
        guard pcm.count == Int(framesPerPacket) else {
            throw Error.badPacket("esperava \(framesPerPacket) amostras, veio \(pcm.count)")
        }

        guard let input = AVAudioPCMBuffer(
            pcmFormat: converter.inputFormat,
            frameCapacity: framesPerPacket
        ) else {
            throw Error.converterUnavailable
        }
        input.frameLength = framesPerPacket
        memcpy(input.int16ChannelData![0], pcm, pcm.count * MemoryLayout<Int16>.size)

        packetBuffer.byteLength = 0
        packetBuffer.packetCount = 0

        var error: NSError?
        var fornecido = false
        let status = converter.convert(to: packetBuffer, error: &error) { _, outStatus in
            // Uma única chamada de entrada: o conversor pede um pacote por vez.
            if fornecido {
                outStatus.pointee = .noDataNow
                return nil
            }
            fornecido = true
            outStatus.pointee = .haveData
            return input
        }
        if let error { throw Error.badPacket(error.localizedDescription) }
        guard status != .error else {
            throw Error.badPacket("AVAudioConverter devolveu .error")
        }
        guard packetBuffer.packetCount == 1, packetBuffer.byteLength > 0 else {
            throw Error.badPacket(
                "packetCount=\(packetBuffer.packetCount) byteLength=\(packetBuffer.byteLength)"
            )
        }

        let data = Data(
            bytes: packetBuffer.data,
            count: Int(packetBuffer.byteLength)
        )
        guard OpusPacket.isTenMsMono(data) else {
            throw Error.badPacket("TOC não declara 10 ms mono")
        }
        return data
    }
}
