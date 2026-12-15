import Foundation

public struct PitchEstimate: Sendable {
    public let frequency: Double
    /// 0...1, higher is a cleaner periodic signal.
    public let clarity: Double
}

/// YIN fundamental-frequency estimator, sized for the cello's range (open C is 65.4 Hz).
public struct YIN: Sendable {
    public var sampleRate: Double
    public var minFrequency: Double
    public var maxFrequency: Double
    public var threshold: Float
    public var silenceRMS: Float

    public init(sampleRate: Double, minFrequency: Double = 55, maxFrequency: Double = 1200,
                threshold: Float = 0.15, silenceRMS: Float = 0.002) {
        self.sampleRate = sampleRate
        self.minFrequency = minFrequency
        self.maxFrequency = maxFrequency
        self.threshold = threshold
        self.silenceRMS = silenceRMS
    }

    public static func rms(_ x: [Float]) -> Float {
        guard !x.isEmpty else { return 0 }
        var sum: Float = 0
        for v in x { sum += v * v }
        return (sum / Float(x.count)).squareRoot()
    }

    public func estimate(_ x: [Float]) -> PitchEstimate? {
        let n = x.count
        let tauMax = min(Int(sampleRate / minFrequency), n / 2)
        let tauMin = max(2, Int(sampleRate / maxFrequency))
        guard tauMax > tauMin + 2 else { return nil }
        guard YIN.rms(x) >= silenceRMS else { return nil }
        let window = n - tauMax

        var difference = [Float](repeating: 0, count: tauMax + 1)
        x.withUnsafeBufferPointer { p in
            for tau in 1...tauMax {
                var sum: Float = 0
                for j in 0..<window {
                    let d = p[j] - p[j + tau]
                    sum += d * d
                }
                difference[tau] = sum
            }
        }

        var normalized = [Float](repeating: 1, count: tauMax + 1)
        var running: Float = 0
        for tau in 1...tauMax {
            running += difference[tau]
            normalized[tau] = running > 0 ? difference[tau] * Float(tau) / running : 1
        }

        var found = -1
        var tau = tauMin
        while tau < tauMax {
            if normalized[tau] < threshold {
                while tau + 1 < tauMax && normalized[tau + 1] < normalized[tau] { tau += 1 }
                found = tau
                break
            }
            tau += 1
        }
        if found < 0 {
            var best = tauMin
            for t in tauMin..<tauMax where normalized[t] < normalized[best] { best = t }
            if normalized[best] > 0.4 { return nil }
            found = best
        }

        var refined = Double(found)
        if found > 1 && found < tauMax {
            let a = Double(normalized[found - 1])
            let b = Double(normalized[found])
            let c = Double(normalized[found + 1])
            let denominator = a - 2 * b + c
            if abs(denominator) > 1e-12 { refined += 0.5 * (a - c) / denominator }
        }
        guard refined > 0 else { return nil }
        return PitchEstimate(frequency: sampleRate / refined, clarity: Double(max(0, 1 - normalized[found])))
    }
}

public enum PitchMath {
    private static let names = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "G#", "A", "Bb", "B"]

    public static func midi(frequency: Double, a4: Double = 440) -> Double {
        69 + 12 * log2(frequency / a4)
    }

    public static func frequency(midi: Double, a4: Double = 440) -> Double {
        a4 * pow(2, (midi - 69) / 12)
    }

    /// Scientific pitch name, e.g. 36 -> "C2".
    public static func name(midi: Int) -> String {
        let pitchClass = ((midi % 12) + 12) % 12
        return "\(names[pitchClass])\(midi / 12 - 1)"
    }

    /// Nearest equal-tempered note and the signed distance from it in cents.
    public static func nearest(frequency: Double, a4: Double = 440) -> (midi: Int, name: String, cents: Double) {
        let exact = midi(frequency: frequency, a4: a4)
        let rounded = Int(exact.rounded())
        return (rounded, name(midi: rounded), (exact - Double(rounded)) * 100)
    }
}
