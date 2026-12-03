import Foundation

/// A small, deterministic physical-model synth for mechanical keyboard hits.
///
/// Each sample is built from four layers:
///
/// 1. A low, pitch-dropping body (`thock`) whose decay defines the switch.
/// 2. A short mid resonance that gives the keycap its "clack".
/// 3. Band-passed noise for the plastic/switch texture.
/// 4. A very short high-frequency click, plus a metallic ping for clicky and
///    buckling-spring switches.
///
/// Rendering is pure and deterministic for a given seed, which lets the audio
/// engine preload a handful of pitch variants and play them with zero DSP at
/// keystroke time.
public enum Synthesizer {
    public static let sampleRate: Double = 48_000

    /// Three slightly detuned variants are rendered per hit. Picking one at
    /// random makes fast typing feel less repetitive without any pitch-shift
    /// unit on the audio thread.
    public static func pitchScales(variation: Bool) -> [Double] {
        variation ? [0.965, 1.0, 1.038] : [1.0]
    }

    /// A stable seed derived from the pack identifier, so the same switch
    /// always has the same base character across launches.
    public static func seed(for id: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in id.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x0000_0100_0000_01b3
        }
        return hash
    }

    public static func render(
        profile: SwitchProfile,
        keyUp: Bool = false,
        pitchScale: Double = 1.0,
        seed: UInt64 = 1
    ) -> [Float] {
        let sr = sampleRate
        let decay = profile.bodyDecay * (keyUp ? 0.55 : 1.0)
        let duration = min(0.45, max(keyUp ? 0.09 : 0.16, decay * 5.2))
        let frameCount = max(1, Int(duration * sr))

        let bodyFrequency = profile.bodyFrequency * pitchScale * (keyUp ? 1.18 : 1.0)
        let brightness = profile.brightness * (keyUp ? 1.22 : 1.0)
        let clickGain = profile.clickAmount * (keyUp ? 0.45 : 1.0)
        let noiseGain = profile.noiseAmount * (keyUp ? 0.5 : 1.0)

        var random = SplitMix64(seed: seed ^ 0xa5a5_a5a5_a5a5_a5a5)

        let noiseFrequency = min(sr * 0.45, 1_800.0 * brightness)
        var noise = BandPass(frequency: noiseFrequency, q: 1.1, sampleRate: sr)

        let clickFrequency = min(sr * 0.45, 4_200.0 * min(1.35, brightness))
        var click = BandPass(frequency: clickFrequency, q: 0.9, sampleRate: sr)

        let ping: (gain: Double, first: Double, second: Double)
        switch profile.family {
        case .buckling:
            ping = (0.16, 3_150, 4_680)
        case .clicky:
            ping = (0.05, 2_800, 4_100)
        default:
            ping = (0, 0, 0)
        }

        var samples = [Float](repeating: 0, count: frameCount)

        var bodyPhase = 0.0
        var harmonicPhase = 0.0
        var midPhase = 0.0
        let twoPi = 2.0 * Double.pi

        for index in 0..<frameCount {
            let t = Double(index) / sr
            let attack = 1.0 - exp(-t / 0.0007)

            // Layer 1: low body with a fast downward pitch bend.
            let instantaneous = bodyFrequency * (1.0 + 0.10 * exp(-t / 0.010))
            bodyPhase += twoPi * instantaneous / sr
            let body = sin(bodyPhase) * attack * exp(-t / decay) * 0.62

            // Layer 2: keycap "clack" — a harmonic and a short mid resonance.
            harmonicPhase += twoPi * (bodyFrequency * 2.35) / sr
            midPhase += twoPi * (bodyFrequency * 4.1) / sr
            let harmonic = sin(harmonicPhase) * exp(-t / (decay * 0.55)) * 0.20
            let mid = sin(midPhase) * exp(-t / 0.012) * 0.09 * profile.brightness

            // Layer 3: switch texture.
            let noiseSample = noise.process(random.nextSigned())
            let noiseEnvelope = (1.0 - exp(-t / 0.0004)) * exp(-t / 0.020)
            let texture = noiseSample * noiseGain * noiseEnvelope * 0.9

            // Layer 4: click transient and optional metallic ping.
            let clickSample = click.process(random.nextSigned())
            let clickEnvelope = exp(-t / 0.0022)
            var transient = clickSample * clickGain * clickEnvelope * 1.4

            if ping.gain > 0 {
                let pingEnvelope = exp(-t / 0.060)
                let firstPing = sin(twoPi * ping.first * t) * 0.6
                let secondPing = sin(twoPi * ping.second * t) * 0.4
                transient += (firstPing + secondPing) * ping.gain * pingEnvelope
            }

            let sample = body + harmonic + mid + texture + transient
            samples[index] = Float(sample)
        }

        normalize(&samples, target: keyUp ? 0.38 : 0.88)
        applyFades(&samples, sampleRate: sr)
        return samples
    }

    // MARK: - Helpers

    private static func normalize(_ samples: inout [Float], target: Float) {
        var peak: Float = 0
        for sample in samples {
            peak = max(peak, abs(sample))
        }
        guard peak > 0 else { return }
        let scale = target / peak
        for index in samples.indices {
            samples[index] *= scale
        }
    }

    private static func applyFades(_ samples: inout [Float], sampleRate: Double) {
        let fadeIn = min(samples.count, Int(0.0005 * sampleRate))
        let fadeOut = min(samples.count, Int(0.004 * sampleRate))

        if fadeIn > 1 {
            for index in 0..<fadeIn {
                samples[index] *= Float(index) / Float(fadeIn)
            }
        }
        if fadeOut > 1 {
            for index in 0..<fadeOut {
                samples[samples.count - 1 - index] *= Float(index) / Float(fadeOut)
            }
        }
    }
}

// MARK: - DSP primitives

/// Direct-form I biquad band-pass (RBJ cookbook). Cheap enough to run while
/// rendering and completely deterministic.
private struct BandPass {
    private let b0: Double
    private let b2: Double
    private let a1: Double
    private let a2: Double
    private var x1 = 0.0
    private var x2 = 0.0
    private var y1 = 0.0
    private var y2 = 0.0

    init(frequency: Double, q: Double, sampleRate: Double) {
        let w0 = 2.0 * Double.pi * frequency / sampleRate
        let alpha = sin(w0) / (2.0 * q)
        let a0 = 1.0 + alpha
        b0 = alpha / a0
        b2 = -alpha / a0
        a1 = (-2.0 * cos(w0)) / a0
        a2 = (1.0 - alpha) / a0
    }

    mutating func process(_ input: Double) -> Double {
        let output = b0 * input + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1
        x1 = input
        y2 = y1
        y1 = output
        return output
    }
}

/// Deterministic PRNG so each generated variant is reproducible.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9e37_79b9_7f4a_7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        return z ^ (z >> 31)
    }

    mutating func nextSigned() -> Double {
        Double(next() >> 11) * (1.0 / 9_007_199_254_740_992.0) * 2.0 - 1.0
    }
}
