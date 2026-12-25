import AppKit
import SwiftUI

/// `Soak --render FOLDER`: plays a scripted session through the real app code and saves frames. No window, no sensor.
enum Offline {
    @MainActor static func run(_ args: [String]) -> Int32 {
        func opt(_ n: String) -> String? { args.firstIndex(of: n).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        guard let dir = opt("--render"), let renderer = try? Renderer() else { print("usage: --render FOLDER [--fps 30] [--width 1512] [--objects F77F33,9B111E] [--from s] [--to s] [--keys m@20,l@25]"); return 1 }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let fps = Double(opt("--fps") ?? "30")!, W = Int(opt("--width") ?? "1512")!, H = Int(Double(W) * 982 / 1512)
        let from = Double(opt("--from") ?? "0")!, to = Double(opt("--to") ?? "22")!
        var things = (opt("--objects") ?? "F77F33,9B111E").split(separator: ",").compactMap { Pigment(hex: String($0)) }
        let keys: [(Character, Double)] = (opt("--keys") ?? "").split(separator: ",").compactMap { let p = $0.split(separator: "@"); return p.count == 2 ? (p[0] == "esc" ? "\u{1b}" : p[0] == "space" ? " " : Character(String(p[0].prefix(1))), Double(p[1])!) : nil }

        let sensor = PretendSensor(), stage = Stage(library: Library(folder: nil), calibration: Calibration())
        stage.animated = false; stage.sound.on = false; stage.headroom = { 5 }; stage.reader.level = { 5 }
        sensor.lamp = { stage.reader.lamp }
        if !args.contains("--first-run") { things.insert(Pigment(r: 0.9, g: 0.9, b: 0.9), at: 0) }
        let quick = !args.contains("--first-run")
        let script = Actor(sensor: sensor, stage: stage, things: things)
        var t = 0.0, nextSample = 0.0, frame = 0, start = quick ? Double.infinity : 0, worst = 0.0
        while true {
            t += 1 / fps
            while t >= nextSample { script.step(nextSample); stage.feed(sensor.sample(nextSample)); if nextSample < t - 0.02 { _ = stage.tick(nextSample) }; nextSample += 0.1 }
            let u = stage.tick(t)
            if start == .infinity, stage.reader.goal == .color, sensor.object == nil { start = t }   // calibration happens off camera
            let shown = t - start
            for k in keys where shown >= k.1 && shown - 1 / fps < k.1 { _ = stage.key(k.0, t) }
            if shown > to || t > 400 { break }
            guard shown >= from else { continue }
            guard let (img, ms) = renderer.image(u.scene.uniforms(size: CGSize(width: W, height: H), t: u.t, headroom: u.headroom, notch: CGSize(width: 0.096, height: 0.036)), width: W, height: H) else { return 1 }
            worst = max(worst, ms)
            let r = ImageRenderer(content: OverlayView(m: stage.model).frame(width: CGFloat(W), height: CGFloat(H)))
            let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            let box = CGRect(x: 0, y: 0, width: W, height: H)
            c.draw(img, in: box)
            // Straight into our picture: with nothing to show, r.cgImage can hand back the previous frame.
            c.saveGState(); r.render { _, draw in draw(c) }; c.restoreGState()
            let n = CGFloat(H) * 0.096, nh = CGFloat(H) * 0.0326     // the notch itself
            c.setFillColor(.black); c.addPath(CGPath(roundedRect: CGRect(x: CGFloat(W) / 2 - n, y: CGFloat(H) - nh, width: n * 2, height: nh * 2), cornerWidth: 9, cornerHeight: 9, transform: nil)); c.fillPath()
            let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
            try? rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9])!.write(to: URL(fileURLWithPath: String(format: "%@/f%05d.jpg", dir, frame))); frame += 1
        }
        print("\(frame) frames, slowest picture \(String(format: "%.1f", worst)) ms")
        for s in stage.library.items { print("  read \(s.color.hex)  \(s.name)") }
        return 0
    }
}

/// Holds pretend objects up to the pretend sensor, one after another.
final class Actor {
    let sensor: PretendSensor, stage: Stage, things: [Pigment]
    var stay = 5.5, gap = 1.8
    private var i = 0, changed = 0.0, seen = 0, done: Double?
    init(sensor: PretendSensor, stage: Stage, things: [Pigment]) { self.sensor = sensor; self.stage = stage; self.things = things }
    var finished: Bool { i >= things.count && sensor.object == nil }
    func step(_ t: Double) {
        if sensor.object == nil {
            guard i < things.count, stage.reader.phase == .idle, t - changed > gap else { return }
            sensor.object = things[i]; sensor.cover = 0.15; changed = t; done = nil; i += 1
        } else {
            sensor.cover = min(1, sensor.cover + 0.22)
            if stage.reader.phase == .held { if done == nil { done = t }; if t - done! > (stage.library.items.isEmpty ? 1.5 : stay) { sensor.object = nil; sensor.cover = 0; changed = t } } else if done != nil, stage.reader.phase != .held { done = nil }
        }
    }
}
