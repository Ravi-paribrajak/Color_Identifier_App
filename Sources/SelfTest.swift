import Foundation

/// `Soak --self-test`: runs the real reader against a pretend room and checks what comes out.
enum SelfTest {
    static var failed = 0
    static func check(_ ok: Bool, _ what: String) { print(ok ? "  ok    \(what)" : "  FAIL  \(what)"); if !ok { failed += 1 } }

    /// Plays objects through the reader and returns what it read.
    static func session(room: V3 = V3(142, 147, 167), objects: [Pigment], gap: Double = 1.5, calibrate: Bool = true, peakAfter: Double? = nil, jitter: Bool = false) -> (readings: [Reading], reader: Reader, seconds: [Double]) {
        let s = PretendSensor(); s.room = room
        let r = Reader(calibration: Calibration())
        r.level = { s.peak }; s.lamp = { r.lamp }
        var out: [Reading] = [], took: [Double] = [], t = 0.0, shown = 0.0
        r.onReading = { out.append($0); took.append(t - shown) }
        func run(_ d: Double, _ stop: () -> Bool = { false }) { let end = t + d; while t < end && !stop() { t += 0.1; if jitter { s.cover = s.object == nil ? 0 : Double.random(in: 0.4...1) }; r.feed(s.sample(t)) } }
        func show(_ p: Pigment?) { s.object = p; if p == nil { s.cover = 0 } else { for c in [0.3, 0.7, 1.0] { s.cover = c; run(0.1) } }; shown = t }
        run(6)
        if calibrate { show(Pigment(r: 0.9, g: 0.9, b: 0.9)); run(8) { r.goal == .color }; run(3); show(nil); run(2) } else { r.skipCalibration() }
        if let p = peakAfter { s.peak = p }
        for o in objects { let n = out.count; show(o); run(9) { out.count > n }; run(3); if gap > 0 { show(nil); run(gap) } }
        return (out, r, took)
    }

    static func run() -> Int32 {
        print("colour maths")
        check(Pigment(hex: "#F77F33")!.hex == "#F77F33", "hex survives the round trip")
        check(abs(Pigment(hex: "#FF0000")!.oklch.x - 0.628) < 0.002, "OKLCH of red")
        check(Pigment.white.difference(.white) < 1e-9, "no difference between equals")
        let red = Pigment(hex: "#FF0000")!, blue = Pigment(hex: "#0000FF")!
        check(abs(red.difference(blue) - 52.88) < 0.3, "CIEDE2000 red to blue is 52.9 (\(String(format: "%.2f", red.difference(blue))))")
        check(Pigment(hex: "#336699")!.text(.hsl) == "hsl(210 50% 40%)", "HSL")
        check(!Pigment(r: 0, g: 1, b: 0).fitsSRGB && Pigment(r: 0, g: 1, b: 0).inSRGB.fitsSRGB, "vivid P3 green is brought into sRGB")
        check(Names.nearest(Pigment(hex: "#9A1020")!) == "Ruby", "names")
        check(Names.table.allSatisfy { Names.nearest($0.1) == $0.0 }, "every name finds itself")

        print("reading")
        let hexes = ["#F77F33", "#9B111E", "#1B6B35", "#0047AB", "#FFDB58", "#808080", "#2B2B2D", "#FADADD", "#673147", "#40E0D0"]
        let things = hexes.map { Pigment(hex: $0)! }
        for (label, room) in [("lit room", V3(142, 147, 167)), ("dark room", V3(0, 0, 0)), ("warm lamp", V3(110, 100, 35)), ("bright day", V3(950, 1000, 1080))] {
            let s = session(room: room, objects: things)
            let e = zip(s.readings, things).map { $0.color.difference($1) }
            check(s.readings.count == things.count && (e.max() ?? 99) < (room.y > 500 ? 9 : 5), "\(label): \(s.readings.count)/\(things.count) read, worst error \(String(format: "%.1f", e.max() ?? 99)), slowest \(String(format: "%.1f", s.seconds.max() ?? 0)) s")
        }
        let dim = session(objects: things, peakAfter: 2.5)
        check(dim.readings.count == 10 && zip(dim.readings, things).allSatisfy { $0.color.difference($1) < 5 }, "still right after the screen brightness changes")
        let swap = session(objects: [things[0], things[3], things[4]], gap: 0)
        check(swap.readings.count == 3, "swapping objects without a pause (\(swap.readings.count)/3)")
        let raw = session(objects: [things[0]], calibrate: false)
        check(raw.readings.count == 1 && !raw.readings[0].calibrated && abs(raw.readings[0].color.oklch.z - things[0].oklch.z) < 4, "without calibration the hue is still right")

        let s = PretendSensor(), r = Reader(calibration: Calibration()); s.lamp = { r.lamp }
        var t = 0.0, reads = 0; r.onReading = { _ in reads += 1 }
        func go(_ d: Double) { let e = t + d; while t < e { t += 0.1; r.feed(s.sample(t)) } }
        go(6); r.skipCalibration(); go(30)
        check(reads == 0 && r.phase == .idle, "an empty desk stays quiet")
        s.room *= 3; go(12)
        check(reads == 0 && r.phase == .idle, "switching the room light on is not an object")
        s.room *= 0.2; go(12)
        check(reads == 0 && r.phase == .idle, "switching it off is not an object either")
        let eager = PretendSensor(), e = Reader(calibration: Calibration()); eager.lamp = { e.lamp }; eager.object = Pigment(r: 0.9, g: 0.9, b: 0.9); t = 0
        while t < 30 && e.goal != .color { t += 0.1; if t > 4.4 { eager.cover = 1 }; e.feed(eager.sample(t)) }
        check(e.goal == .color, "paper held up too early is still found")
        // The worst user: already holding paper up, and never lets go.
        let stuck = PretendSensor(), u = Reader(calibration: Calibration()); stuck.lamp = { u.lamp }; u.level = { 5 }; stuck.object = Pigment(r: 0.9, g: 0.9, b: 0.9); stuck.cover = 1; t = 0
        while t < 40 && u.goal != .color { t += 0.1; if t > 15 { stuck.cover = t < 18 ? 0 : 1 }; u.feed(stuck.sample(t)) }
        check(u.goal == .color, "paper held up from the very start does not get stuck")
        check(session(objects: [things[0]], jitter: true).readings.isEmpty, "a waving hand is never read")
        // Numbers from a real MacBook Pro: white paper, and an "empty" flash spoiled by a hand moving in.
        let paper = Response(red: V3(178.1, 81.2, 0), green: V3(97.2, 248.4, 17.1), blue: V3(67, 21.2, 370.8), white: V3(341.4, 350.1, 366), room: V3(52.4, 53.4, 37.7), level: 2.05)
        let spoiled = Response(red: V3(2.6, 1.5, 0.6), green: V3(10.2, 19.9, 1.1), blue: V3(4.2, 2.8, 13.6), white: V3(11.3, 11.2, 10.7), room: V3(106, 108.8, 117.2), level: 2.05)
        check(Reader.disagreement(spoiled) > 0.35 && Reader.disagreement(paper) < 0.05, "a spoiled empty flash is noticed")
        func scaled(_ k: V3) -> Response { Response(red: paper.red * k.x, green: paper.green * k.y, blue: paper.blue * k.z, white: paper.red * k.x + paper.green * k.y + paper.blue * k.z, room: paper.room, level: 2.05) }
        let want = Pigment(hex: "#9B111E")!, out = Reader.solve(scaled(want.p3 / Reader.paperWhite), Calibration(empty: spoiled, paper: paper))
        check(out.color.difference(want) < 5 && out.confidence > 0.9, "and barely moves the result (\(out.color.hex) for #9B111E)")
        print("real objects, from a real sensor")
        let real: [(String, ClosedRange<Double>, Response)] = [
            ("blue", 235...265, Response(red: V3(17.2, 10.3, 5.5), green: V3(10.4, 36.9, 2.4), blue: V3(22.4, 2.5, 140.5), white: V3(52.2, 53.4, 152.7), room: V3(17.9, 19.5, 31.4), level: 2.05)),
            ("orange", 35...60, Response(red: V3(146.5, 65.3, 0.0), green: V3(107.3, 96.8, 4.4), blue: V3(45.3, 32.3, 27.4), white: V3(291.6, 191.4, 28.5), room: V3(102.5, 87.8, 68.2), level: 2.05)),
            ("red-orange", 30...50, Response(red: V3(91.6, 39.2, 0.0), green: V3(42.9, 41.8, 0.0), blue: V3(5.8, 0.0, 11.9), white: V3(135.3, 81.4, 9.9), room: V3(96.8, 92.1, 100.3), level: 2.05)),
            ("green", 135...155, Response(red: V3(24.4, 12.8, 1.5), green: V3(40.0, 115.8, 10.6), blue: V3(13.0, 35.6, 25.8), white: V3(75.2, 159.4, 36.6), room: V3(62.4, 74.5, 67.6), level: 2.05)),
            ("yellow", 100...120, Response(red: V3(185.5, 88.5, 3.4), green: V3(118.4, 258.2, 19.9), blue: V3(57.3, 96.1, 46.3), white: V3(348.3, 431.7, 53.5), room: V3(75.8, 83.7, 31.4), level: 2.05)),
        ]
        for (name, hue, r) in real {
            var parts = r, whole = r
            parts.white = r.red + r.green + r.blue; whole.red = r.white; whole.green = .zero; whole.blue = .zero
            let cal = Calibration(empty: spoiled, paper: paper), c = Reader.solve(r, cal).color
            let gap = Reader.solve(parts, cal).color.difference(Reader.solve(whole, cal).color)
            check(hue.contains(c.oklch.z) && gap < 8, "\(name): \(c.hex) \(Names.nearest(c)), the two ways of measuring differ by \(String(format: "%.1f", gap))")
        }
        let vivid = PretendSensor(), v = Reader(calibration: Calibration()); vivid.lamp = { v.lamp }; v.level = { 5 }; t = 0
        var seen: Reading?; v.onReading = { seen = $0 }
        func hold(_ p: Pigment?, _ red: Double, _ green: Double, _ d: Double) { vivid.object = p; vivid.crossRed = red; vivid.crossGreen = green; vivid.cover = p == nil ? 0 : 1; let e = t + d; while t < e { t += 0.1; v.feed(vivid.sample(t)) } }
        hold(nil, 0, 0, 6); hold(Pigment(r: 0.9, g: 0.9, b: 0.9), 0, 0, 8); hold(nil, 0, 0, 2)
        hold(Pigment(r: 0.6, g: 0.18, b: 0.03), 0.25, 0.04, 9)
        let truth = Pigment(r: 0.85, g: 0.22, b: 0.03)
        check((seen?.color.difference(truth) ?? 99) < 4, "a neon orange is not mistaken for yellow (\(seen?.color.hex ?? "nothing") for \(truth.hex))")
        print(failed == 0 ? "all good" : "\(failed) failed")
        return failed == 0 ? 0 : 1
    }
}
