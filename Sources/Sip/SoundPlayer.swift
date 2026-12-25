import AppKit
import Foundation

enum SoundChoice: String, CaseIterable, Identifiable {
    case gulp, drip, pour, bottle, submarine, glass, pop, custom
    var id: String { rawValue }
    var label: String {
        switch self {
        case .gulp: "Gulps (synthesized)"
        case .drip: "Water drip (synthesized)"
        case .pour: "Bubbly pour (synthesized)"
        case .bottle: "Bottle (macOS)"
        case .submarine: "Submarine (macOS)"
        case .glass: "Glass (macOS)"
        case .pop: "Pop (macOS)"
        case .custom: "Custom file…"
        }
    }
}

/// Plays the reminder sound. Water sounds are synthesized as "bubble" chirps:
/// a short sine whose pitch sweeps upward under a fast exponential decay,
/// which is what a bursting air bubble in water sounds like.
@MainActor
final class SoundPlayer {
    private var current: NSSound?
    private var cache: [SoundChoice: Data] = [:]

    func play(_ config: Config) {
        current?.stop()
        let choice = SoundChoice(rawValue: config.sound) ?? .gulp
        let sound: NSSound?
        switch choice {
        case .gulp, .drip, .pour:
            let data = cache[choice] ?? Self.synthesize(choice)
            cache[choice] = data
            sound = NSSound(data: data)
        case .bottle: sound = NSSound(named: "Bottle")
        case .submarine: sound = NSSound(named: "Submarine")
        case .glass: sound = NSSound(named: "Glass")
        case .pop: sound = NSSound(named: "Pop")
        case .custom:
            if let path = config.customSoundPath {
                sound = NSSound(contentsOf: URL(fileURLWithPath: path), byReference: true)
            } else {
                sound = NSSound(named: "Bottle")
            }
        }
        sound?.volume = Float(config.volume)
        sound?.play()
        current = sound
    }

    // MARK: - Synthesis

    private struct Bubble {
        var at: Double        // start time (s)
        var freq: Double      // starting pitch (Hz)
        var sweep: Double     // pitch rise factor over the bubble's life
        var decay: Double     // amplitude time constant (s)
        var amp: Double
    }

    private static let sampleRate = 44_100.0

    private static func synthesize(_ choice: SoundChoice) -> Data {
        var bubbles: [Bubble] = []
        var duration = 1.0
        switch choice {
        case .drip:
            bubbles = [
                Bubble(at: 0.00, freq: 850, sweep: 2.2, decay: 0.045, amp: 0.9),
                Bubble(at: 0.42, freq: 1000, sweep: 2.0, decay: 0.035, amp: 0.55),
            ]
            duration = 0.8
        case .pour:
            var rng = SeededRandom(seed: 7)
            for i in 0..<26 {
                let t = Double(i) * 0.045 + rng.next() * 0.03
                bubbles.append(Bubble(at: t, freq: 500 + rng.next() * 900, sweep: 1.5 + rng.next(),
                                      decay: 0.015 + rng.next() * 0.02, amp: 0.25 + rng.next() * 0.35))
            }
            duration = 1.5
        default: // gulp: three swallows, each a low "glug" plus a bubble
            for (i, t) in [0.0, 0.38, 0.76].enumerated() {
                let shift = Double(i) * 25
                bubbles.append(Bubble(at: t, freq: 170 + shift, sweep: 1.6, decay: 0.07, amp: 0.8))
                bubbles.append(Bubble(at: t + 0.05, freq: 520 + shift * 2, sweep: 1.9, decay: 0.03, amp: 0.4))
            }
            duration = 1.3
        }

        let count = Int(duration * sampleRate)
        var samples = [Double](repeating: 0, count: count)
        for b in bubbles {
            let start = Int(b.at * sampleRate)
            let length = min(Int(b.decay * 8 * sampleRate), count - start)
            guard length > 0 else { continue }
            var phase = 0.0
            for n in 0..<length {
                let t = Double(n) / sampleRate
                let life = t / (b.decay * 8)
                let f = b.freq * (1 + (b.sweep - 1) * life)
                phase += 2 * .pi * f / sampleRate
                let attack = min(1, t / 0.003) // avoid clicks
                samples[start + n] += sin(phase) * exp(-t / b.decay) * attack * b.amp
            }
        }
        let peak = samples.map(abs).max() ?? 1
        let pcm = samples.map { Int16(max(-1, min(1, $0 / max(peak, 0.0001) * 0.9)) * Double(Int16.max)) }
        return wav(pcm)
    }

    private static func wav(_ pcm: [Int16]) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let rate = UInt32(sampleRate)
        let dataSize = UInt32(pcm.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + dataSize)
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1)
        u32(rate); u32(rate * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(dataSize)
        pcm.withUnsafeBytes { raw in
            for s in raw.bindMemory(to: Int16.self) { u16(UInt16(bitPattern: s)) }
        }
        return d
    }
}

/// Deterministic RNG so the synthesized pour sounds the same every time.
private struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
}
