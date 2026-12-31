import Foundation

/// Mensagens do canal de controle (WebSocket JSON, discriminador `t`).
/// Espelho de `pc/src-tauri/src/protocol/ctrl.rs`.
public enum ControlMessage: Sendable {
    case hello(version: UInt8, token: String, sampleRate: Int, channels: UInt8, codec: String, frameMs: UInt16, codecs: [String])
    case welcome(sessionId: String, audioPort: UInt16, targetBufferMs: UInt16, codec: String, muted: Bool, volume: Float)
    case mute(Bool)
    case volume(Float)
    case bye
    case ping(id: UInt32, t0Ms: Double, offsetMs: Double?)
    case pong(id: UInt32, t0Ms: Double, t1Ms: Double)
    case stats(lossPct: Float, bufferMs: UInt32, seqGaps: UInt32, reconnects: UInt32, latencyMs: Double, latencyP95Ms: Double)
    case error(code: String, message: String)
    /// Re-negociação de codec vinda do PC (só chega a pares que declararam
    /// `codecs` no hello).
    case codec(String)

    /// Serializa para o formato esperado pelo PC (camelCase, `t` discriminador).
    public func json() -> String {
        let object: [String: Any]
        switch self {
        case let .hello(version, token, sampleRate, channels, codec, frameMs, codecs):
            object = ["t": "hello", "v": version, "token": token, "sampleRate": sampleRate,
                      "channels": channels, "codec": codec, "frameMs": frameMs, "codecs": codecs]
        case let .welcome(sessionId, audioPort, targetBufferMs, codec, muted, volume):
            object = ["t": "welcome", "sessionId": sessionId, "audioPort": audioPort,
                      "targetBufferMs": targetBufferMs, "codec": codec, "muted": muted, "volume": volume]
        case let .mute(value):
            object = ["t": "mute", "value": value]
        case let .volume(value):
            object = ["t": "volume", "value": value]
        case .bye:
            object = ["t": "bye"]
        case let .ping(id, t0Ms, offsetMs):
            var payload: [String: Any] = ["t": "ping", "id": id, "t0Ms": t0Ms]
            if let offsetMs { payload["offsetMs"] = offsetMs }
            object = payload
        case let .pong(id, t0Ms, t1Ms):
            object = ["t": "pong", "id": id, "t0Ms": t0Ms, "t1Ms": t1Ms]
        case let .stats(lossPct, bufferMs, seqGaps, reconnects, latencyMs, latencyP95Ms):
            object = ["t": "stats", "lossPct": lossPct, "bufferMs": bufferMs, "seqGaps": seqGaps,
                      "reconnects": reconnects, "latencyMs": latencyMs, "latencyP95Ms": latencyP95Ms]
        case let .error(code, message):
            object = ["t": "error", "code": code, "message": message]
        case let .codec(codec):
            object = ["t": "codec", "codec": codec]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Decodifica uma mensagem do PC. Campos desconhecidos são ignorados (evolução do wire).
    public static func parse(_ text: String) -> ControlMessage? {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = object["t"] as? String else { return nil }
        switch type {
        case "welcome":
            guard let sessionId = object["sessionId"] as? String,
                  let audioPort = object["audioPort"] as? Int,
                  let targetBufferMs = object["targetBufferMs"] as? Int,
                  let codec = object["codec"] as? String else { return nil }
            return .welcome(sessionId: sessionId, audioPort: UInt16(audioPort),
                            targetBufferMs: UInt16(targetBufferMs), codec: codec,
                            muted: object["muted"] as? Bool ?? false,
                            volume: object["volume"] as? Float ?? 1)
        case "stats":
            // Expressões separadas: um único return com seis casts aninhados
            // estoura o type-checker do Swift 6.0 (o CI falha, o 6.4 passa).
            let lossPct = object["lossPct"] as? Float ?? 0
            let bufferMs = UInt32(object["bufferMs"] as? Int ?? 0)
            let seqGaps = UInt32(object["seqGaps"] as? Int ?? 0)
            let reconnects = UInt32(object["reconnects"] as? Int ?? 0)
            let latencyMs = object["latencyMs"] as? Double ?? 0
            let latencyP95Ms = object["latencyP95Ms"] as? Double ?? 0
            return .stats(lossPct: lossPct, bufferMs: bufferMs, seqGaps: seqGaps,
                          reconnects: reconnects, latencyMs: latencyMs,
                          latencyP95Ms: latencyP95Ms)
        case "pong":
            guard let id = object["id"] as? Int, let t0 = object["t0Ms"] as? Double,
                  let t1 = object["t1Ms"] as? Double else { return nil }
            return .pong(id: UInt32(id), t0Ms: t0, t1Ms: t1)
        case "error":
            return .error(code: object["code"] as? String ?? "", message: object["message"] as? String ?? "")
        case "bye":
            return .bye
        case "codec":
            guard let codec = object["codec"] as? String else { return nil }
            return .codec(codec)
        default:
            return nil
        }
    }
}
