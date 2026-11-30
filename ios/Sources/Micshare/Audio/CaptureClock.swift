import Foundation

/// Relógio monotônico ancorado na grade de frames (mesmo modelo do Android).
/// `mach_absolute_time` não anda para trás com NTP; `capture_ts` é o u32 low bits.
struct CaptureClock {
    private let frameMs: Int64
    private let base: Int64
    private var index: Int64 = 0

    init(frameMs: Int64) {
        self.frameMs = frameMs
        self.base = Int64(DispatchTime.now().uptimeNanoseconds / 1_000_000)
    }

    mutating func captureTs() -> UInt32 {
        let now = Int64(DispatchTime.now().uptimeNanoseconds / 1_000_000)
        let ideal = base + index * frameMs
        index += 1
        let raw = ideal + frameMs < now ? now : ideal
        return UInt32(truncatingIfNeeded: raw)
    }
}
