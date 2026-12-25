import AVFoundation

/// All sound is made here from sine waves and noise. Nothing is sampled.
final class Sound {
    var on = true
    private let engine = AVAudioEngine(), format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    private var players: [AVAudioPlayerNode] = [], next = 0, ready = false
    private let voice = AVSpeechSynthesizer()

    private func wake() {
        guard !ready else { if !engine.isRunning { try? engine.start() }; return }
        ready = true
        for _ in 0..<6 { let p = AVAudioPlayerNode(); engine.attach(p); engine.connect(p, to: engine.mainMixerNode, format: format); players.append(p) }
        engine.mainMixerNode.outputVolume = 0.75
        try? engine.start()
    }
    private func play(_ seconds: Double, _ f: @escaping (Double, Int) -> Double) {
        guard on else { return }
        wake(); guard engine.isRunning else { return }
        let p = players[next]; next = (next + 1) % players.count
        p.stop(); p.scheduleBuffer(Self.buffer(seconds, format, f)); p.play()
    }
    static func buffer(_ seconds: Double, _ format: AVAudioFormat, _ f: (Double, Int) -> Double) -> AVAudioPCMBuffer {
        let n = Int(seconds * 44100), b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
        b.frameLength = AVAudioFrameCount(n)
        for c in 0..<2 { let o = b.floatChannelData![c]; for i in 0..<n { let t = Double(i) / 44100, end = min(1, (seconds - t) / 0.02); o[i] = Float(tanh(f(t, c)) * end) } }
        return b
    }
    private static func s(_ f: Double, _ t: Double) -> Double { sin(2 * .pi * f * t) }

    /// A soft tap when something is noticed.
    func notice() { play(0.35) { t, _ in Self.s(520 - 200 * min(t * 6, 1), t) * exp(-t * 16) * 0.16 } }
    /// Each light has its own note. Together they build the chord the colour lands on.
    func light(_ i: Int) {
        guard (0...5).contains(i) else { return }
        if i == 0 { play(0.7) { t, _ in Self.s(58 - 18 * min(t * 3, 1), t) * exp(-t * 5) * 0.6 }; return }
        let f = [220.0, 277.18, 329.63, 440.0, 55.0][i - 1]
        play(0.9) { t, c in
            let e = min(t * 60, 1) * exp(-t * 4.2), d = c == 0 ? 0.998 : 1.002
            return (Self.s(f * d, t) + 0.35 * Self.s(f * 2 * d, t) * exp(-t * 6) + 0.12 * Self.s(f * 5.01, t) * exp(-t * 18)) * e * 0.20
        }
    }
    /// The pour: a drop into deep water, a rush, bubbles, then a chord tuned by the hue.
    func pour(_ p: Pigment) {
        guard on else { return }
        let k = p.oklch
        let scale = [0, 2, 4, 7, 9, 12, 14, 16], step = scale[min(7, Int(k.z / 45))]
        let root = 110.0 * pow(2, (Double(step) + (k.x - 0.6) * 12) / 12), warm = min(k.y / 0.2, 1)
        var rng = SystemRandomNumberGenerator()
        let bubbles = (0..<26).map { _ in (Double.random(in: 0.15...2.6, using: &rng), Double.random(in: 280...1300, using: &rng), Double.random(in: 0.2...0.8, using: &rng)) }
        var low = [0.0, 0.0], band = [0.0, 0.0]
        play(5.0) { t, c in
            let boom = Self.s(46 + 60 * exp(-t * 16), t) * exp(-t * 2.6) * 0.75
            let cut = 0.012 + 0.16 * exp(-pow((t - 0.75) / 0.55, 2))
            low[c] += (Double.random(in: -1...1) - low[c]) * cut; band[c] += (low[c] - band[c]) * 0.02
            let rush = (low[c] - band[c]) * min(t * 5, 1) * exp(-max(t - 0.9, 0) * 1.7) * 1.1
            var b = 0.0
            for (i, x) in bubbles.enumerated() where t > x.0 && t < x.0 + 0.14 {
                let a = t - x.0, pan = (i % 2 == c) ? 1.0 : 0.45
                b += Self.s(x.1 * (1 + a * 5), a) * exp(-a * 34) * x.2 * pan * 0.20
            }
            let swell = min(max(t - 0.25, 0) * 1.6, 1) * exp(-max(t - 1.4, 0) * 0.9), w = c == 0 ? 0.997 : 1.003
            let third = warm > 0.25 ? 1.2599 : 1.1892
            let chord = (Self.s(root * w, t) + 0.7 * Self.s(root * 1.4983 * w, t) + 0.6 * Self.s(root * 2 * third * w, t) + 0.35 * Self.s(root * 4 * w, t)) * swell * 0.13
            return boom + rush + b + chord
        }
    }
    func click() { play(0.12) { t, _ in Self.s(1400, t) * exp(-t * 70) * 0.18 } }
    func miss() { play(0.5) { t, _ in Self.s(196 - 50 * t, t) * exp(-t * 7) * 0.25 } }

    func say(_ text: String) {
        voice.stopSpeaking(at: .immediate)
        let u = AVSpeechUtterance(string: text); u.rate = 0.47; u.preUtteranceDelay = 1.1
        voice.speak(u)
    }
    func hush() { voice.stopSpeaking(at: .immediate) }
}
