/// Monta frames de tamanho fixo com carry de leituras parciais — sem zero-fill.
public struct FrameAssembler: Sendable {
    private let frameSamples: Int
    private var buffer: [Int16]
    private var filled = 0

    public init(frameSamples: Int) {
        self.frameSamples = frameSamples
        self.buffer = [Int16](repeating: 0, count: frameSamples)
    }

    public mutating func write(_ sample: Int16) -> [Int16]? {
        buffer[filled] = sample
        filled += 1
        guard filled == frameSamples else { return nil }
        let frame = buffer
        filled = 0
        return frame
    }
}
