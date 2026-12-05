import Foundation

func check(_ value: @autoclosure () -> Bool, _ reason: String) { precondition(value(), reason) }
let sampleRate = 8192.0
let tone = (0..<2048).map { 0.5 * sin(2 * Double.pi * 1000 * Double($0) / sampleRate) }
let result = WildlifeSpectrum.frame(tone, sampleRate: sampleRate)!
check(abs(result.peakFrequency! - 1000) < 1, "FFT must recover the known tone frequency")
check(abs(result.rmsDBFS - (-9.03089987)) < 0.01, "RMS must use full-scale amplitude, not arbitrary percent")
check(abs(result.decibels[250] - (-6.0205999)) < 0.02, "Hann amplitude normalization must preserve a bin-aligned tone")
let quiet = WildlifeSpectrum.frame([Double](repeating: 0, count: 2048), sampleRate: 44100)!
check(quiet.peakFrequency == nil && quiet.rmsDBFS == -120, "Silence must not manufacture an identified frequency")
check(quiet.decibels.allSatisfy { $0 == -120 }, "Silent spectrum has a finite floor")
let dc = WildlifeSpectrum.frame([Double](repeating: 0.2, count: 2048), sampleRate: 44100)!
check(dc.peakFrequency == nil, "DC offset is removed before spectrum estimation")
check(WildlifeSpectrum.frame([Double](repeating: 0, count: 1000), sampleRate: 44100) == nil, "Non-power-of-two input rejected")
check(WildlifeSpectrum.frame(tone, sampleRate: .nan) == nil, "Invalid sample rate rejected")
var corrupt = tone; corrupt[20] = .infinity
check(WildlifeSpectrum.frame(corrupt, sampleRate: 44100) == nil, "Invalid samples rejected")
print("Bioacoustics: tone frequency, Hann calibration, RMS, silence, DC and invalid inputs passed")
