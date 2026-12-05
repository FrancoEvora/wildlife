import Foundation

struct SpectralFrame: Sendable {
    let decibels: [Double]
    let peakFrequency: Double?
    let rmsDBFS: Double
}

enum WildlifeSpectrum {
    /// Radix-2 FFT with a Hann window. Amplitude is relative to full scale, not SPL.
    static func frame(_ samples: [Double], sampleRate: Double) -> SpectralFrame? {
        let count = samples.count
        guard count >= 32, count <= 8192, count & (count - 1) == 0,
              sampleRate.isFinite, sampleRate >= 1000, sampleRate <= 384000,
              samples.allSatisfy(\.isFinite) else { return nil }
        let mean = samples.reduce(0, +) / Double(count)
        let squareMean = samples.reduce(0) { $0 + $1 * $1 } / Double(count)
        var real = [Double](repeating: 0, count: count)
        var imaginary = real
        var windowSum = 0.0
        for i in 0..<count {
            let window = 0.5 - 0.5 * cos(2 * .pi * Double(i) / Double(count - 1))
            real[i] = (samples[i] - mean) * window
            windowSum += window
        }
        var j = 0
        for i in 1..<count {
            var bit = count >> 1
            while j & bit != 0 { j ^= bit; bit >>= 1 }
            j ^= bit
            if i < j { real.swapAt(i, j) }
        }
        var length = 2
        while length <= count {
            let phase = -2 * Double.pi / Double(length)
            let stepReal = cos(phase), stepImaginary = sin(phase)
            for start in stride(from: 0, to: count, by: length) {
                var wReal = 1.0, wImaginary = 0.0
                for offset in 0..<(length / 2) {
                    let even = start + offset, odd = even + length / 2
                    let r = real[odd] * wReal - imaginary[odd] * wImaginary
                    let im = real[odd] * wImaginary + imaginary[odd] * wReal
                    real[odd] = real[even] - r; imaginary[odd] = imaginary[even] - im
                    real[even] += r; imaginary[even] += im
                    let next = wReal * stepReal - wImaginary * stepImaginary
                    wImaginary = wReal * stepImaginary + wImaginary * stepReal; wReal = next
                }
            }
            length <<= 1
        }
        let amplitudes = (0...(count / 2)).map { i -> Double in
            let factor = (i == 0 || i == count / 2) ? 1.0 : 2.0
            return hypot(real[i], imaginary[i]) * factor / windowSum
        }
        let peak = amplitudes.indices.dropFirst().max { amplitudes[$0] < amplitudes[$1] }
        let strongest = peak.flatMap { amplitudes[$0] > 1e-6 ? Double($0) * sampleRate / Double(count) : nil }
        return SpectralFrame(decibels: amplitudes.map { max(-120, 20 * log10(max(1e-6, $0))) },
            peakFrequency: strongest, rmsDBFS: max(-120, 10 * log10(max(1e-12, squareMean))))
    }
}
