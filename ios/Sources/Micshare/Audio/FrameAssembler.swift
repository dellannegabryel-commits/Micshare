/// Monta frames de tamanho fixo com carry de leituras parciais — sem zero-fill.
struct FrameAssembler {
    private let frameSamples: Int
    private var buffer: [Int16]
    private var filled = 0

    init(frameSamples: Int) {
        self.frameSamples = frameSamples
        self.buffer = [Int16](repeating: 0, count: frameSamples)
    }

    mutating func write(_ sample: Int16) -> [Int16]? {
        buffer[filled] = sample
        filled += 1
        guard filled == frameSamples else { return nil }
        let frame = buffer
        filled = 0
        return frame
    }
}
