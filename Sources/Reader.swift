import Foundation
import simd

/// One report from the light sensor: colour of the light falling on it, in CIE XYZ (lux scale).
struct Sample { var t: Double; var xyz: V3 }

/// What the screen is doing as a light source.
enum Lamp: Equatable {
    case off, glow, blink, black, red, green, blue, white
    /// Linear P3 drive. Multiplied by the display's headroom when drawn.
    var rgb: V3 {
        switch self {
        case .off, .blink, .black: return V3(0, 0, 0)
        case .glow, .white: return V3(1, 1, 1)
        case .red: return V3(1, 0, 0)
        case .green: return V3(0, 1, 0)
        case .blue: return V3(0, 0, 1)
        }
    }
}

/// How the sensor answers to each light, room light already taken away.
struct Response: Codable, Equatable {
    var red: V3, green: V3, blue: V3, white: V3
    /// Room light during the measurement, and how bright the screen could go.
    var room: V3, level: Double

    func averaged(with o: Response) -> Response {
        Response(red: (red + o.red) / 2, green: (green + o.green) / 2, blue: (blue + o.blue) / 2, white: (white + o.white) / 2, room: (room + o.room) / 2, level: (level + o.level) / 2)
    }
}

/// What this Mac's screen and sensor do with nothing in front, and with white paper.
struct Calibration: Codable {
    var empty: Response?
    var paper: Response?
    var date = Date()
}

struct Reading {
    var color: Pigment
    /// 0...1. How well red + green + blue add up to white. Drops when the object moves mid-reading.
    var confidence: Double
    var calibrated: Bool
    var response: Response
}

/// Watches the sensor, notices an object, runs the lights and works out the colour.
/// No drawing, no hardware: feed it samples, ask it which lamp to show.
final class Reader {
    enum Goal { case empty, paper, color }
    enum Phase: Equatable {
        case waking, idle, near
        case hold(Double)
        case measuring(Int)
        case held            // reading done, object still there
        case failed(Failure)
    }
    enum Failure: Equatable { case nothing, moved, notPaper }

    static let steps: [Lamp] = [.black, .red, .green, .blue, .white, .black]

    private(set) var phase: Phase = .waking { didSet { if phase != oldValue { onPhase?(phase) } } }
    private(set) var lamp: Lamp = .glow
    private(set) var goal: Goal
    var secondLook: Bool { firstPass != nil }
    private(set) var last = Sample(t: 0, xyz: .zero)
    var calibration: Calibration { didSet { onCalibration?(calibration) } }
    /// Peak light the screen can give right now. Lets a reading at one brightness use a calibration from another.
    var level: () -> Double = { 1 }

    var onPhase: ((Phase) -> Void)?
    var onReading: ((Reading) -> Void)?
    var onCalibration: ((Calibration) -> Void)?
    var onGoal: ((Goal) -> Void)?

    // Tuning. Differences are natural logs of the light level against the empty room.
    var nearAt = 0.18, engageAt = 0.40
    let floor = 3.0, steadyFor = 0.55, settle = 0.24, stepMax = 0.8

    private var baseline: V3?, heldLevel: V3?
    private var recent: [Sample] = []
    private var wakeUntil: Double?, stateSince = 0.0, steadySince: Double?, awaySince: Double?
    private var step = 0, stepStart = 0.0, stepSamples: [V3] = [], got: [(t: Double, v: V3)] = []
    private var retried = false, forced = false
    // The blink: dim the lamp for a moment. If the level drops with it, something is reflecting the lamp back.
    private var probe: (from: V3, start: Double, seen: [V3])?, probedLevel: V3?, probedAt = 0.0
    private var present = false, emptyDrop: Double?, quietUntil = 0.0, emptyTries = 0, firstPass: Response?
    private let wakeTime: Double

    init(calibration: Calibration, wakeTime: Double = 1.8) {
        self.calibration = calibration; self.wakeTime = wakeTime
        goal = calibration.empty == nil ? .empty : (calibration.paper == nil ? .paper : .color)
    }

    // MARK: Commands
    func measureNow(_ t: Double) {
        if case .measuring = phase { return }
        probe = nil
        forced = true; firstPass = nil; begin(t)
    }
    func recalibrate(_ t: Double) { setGoal(.empty); baseline = nil; probe = nil; emptyDrop = nil; wakeUntil = t + 1.2; phase = .waking; lamp = .glow }
    func skipCalibration() { guard goal != .color else { return }; if case .measuring = phase { return }; setGoal(.color); probe = nil; lamp = .glow; phase = .idle }
    /// Stop whatever is going on, for example when the app loses focus.
    func pause(_ t: Double) { lamp = .glow; recent = []; steadySince = nil; probe = nil; present = false; wakeUntil = t + 1.0; baseline = nil; phase = .waking }

    private func setGoal(_ g: Goal) { if g != goal { goal = g; onGoal?(g) } }

    // MARK: Samples
    private func dev(_ a: V3, _ b: V3) -> Double {
        let d = simd_abs(V3(log((a.x + floor) / (b.x + floor)), log((a.y + floor) / (b.y + floor)), log((a.z + floor) / (b.z + floor))))
        return d.max()
    }
    private var steady: Bool {
        guard recent.count >= 4 else { return false }
        let r = recent.suffix(4), m = r.reduce(V3.zero) { $0 + $1.xyz } / 4
        return r.allSatisfy { dev($0.xyz, m) < 0.05 }
    }

    func feed(_ s: Sample) {
        last = s
        if s.t < quietUntil { return }     // the sensor is still catching up with the lamp
        recent.append(s); if recent.count > 12 { recent.removeFirst() }
        if case .measuring = phase { measure(s); return }

        if wakeUntil == nil { wakeUntil = s.t + wakeTime }
        if s.t < wakeUntil! { return }
        guard let base = baseline else {
            guard recent.count >= 4 else { return }
            baseline = recent.suffix(4).reduce(V3.zero) { $0 + $1.xyz } / 4
            if goal == .empty { forced = true; begin(s.t) } else if emptyDrop == nil { startProbe(s) } else { enter(.idle, s.t) }
            return
        }

        if probe != nil { runProbe(s); return }

        let d = dev(s.xyz, base)
        // Any new steady level that is not obviously an object gets one blink to find out.
        let changed = probedLevel.map { dev(s.xyz, $0) > 0.06 } ?? true
        if changed { present = false }

        if phase == .held {
            if d < nearAt && !present {
                if awaySince == nil { awaySince = s.t }
                if s.t - awaySince! > 0.2 && steady { startProbe(s) }
                return
            }
            awaySince = nil
            guard s.t - stateSince > 2.5, let h = heldLevel else { heldLevel = heldLevel.map { $0 + (s.xyz - $0) * 0.4 } ?? s.xyz; return }
            if dev(s.xyz, h) > engageAt && steady { hold(s) } else if dev(s.xyz, h) < 0.12 { heldLevel = h + (s.xyz - h) * 0.05 }
            return
        }
        if case .failed = phase, s.t - stateSince < 1.6 { return }

        if d >= engageAt || present { hold(s); return }
        steadySince = nil
        if steady && (changed || s.t - probedAt > 5) { startProbe(s); return }
        if d >= nearAt {
            if phase != .near { enter(.near, s.t) }
            // The sun moved or a lamp was dimmed: accept the new normal.
            if s.t - stateSince > 2.5 && steady { baseline = base + (s.xyz - base) * 0.2 }
        } else {
            if phase != .idle { enter(.idle, s.t) }
            baseline = base + (s.xyz - base) * 0.03
        }
    }

    private func startProbe(_ s: Sample) { probe = (recent.suffix(3).reduce(V3.zero) { $0 + $1.xyz } / 3, s.t, []); lamp = .blink }
    private func runProbe(_ s: Sample) {
        guard var p = probe else { return }
        if s.t - p.start >= settle { p.seen.append(s.xyz); probe = p }
        guard p.seen.count >= 1 else { return }
        probe = nil; lamp = .glow; recent = []; quietUntil = s.t + settle
        let drop = p.from.y - p.seen.last!.y
        // The smallest answer ever seen is what an empty desk looks like, so a bad first guess corrects itself.
        let e = max(min(emptyDrop ?? emptyLight * 1.2 + 0.5, drop), 0), first = emptyDrop == nil
        emptyDrop = e
        if first { probedLevel = p.from; probedAt = s.t; enter(.idle, s.t); return }
        present = drop > max(e * 3, e + 2.5, p.from.y * 0.02)
        probedLevel = p.from; probedAt = s.t
        if phase == .held && !present { baseline = p.from; enter(.idle, s.t) }
    }

    private func hold(_ s: Sample) {
        guard steady else { steadySince = nil; if phase != .hold(0) { enter(.hold(0), s.t) }; return }
        if steadySince == nil { steadySince = s.t }
        let p = (s.t - steadySince!) / steadyFor
        if p >= 1 { forced = false; firstPass = nil; begin(s.t) } else { phase = .hold(p) }
    }
    private func enter(_ p: Phase, _ t: Double) { stateSince = t; steadySince = nil; awaySince = nil; phase = p }

    // MARK: The light show
    private func begin(_ t: Double) { probe = nil; present = false; got = []; step = 0; startStep(t) }
    private func startStep(_ t: Double) {
        lamp = Self.steps[step]; stepStart = t; stepSamples = []; phase = .measuring(step)
    }
    private func measure(_ s: Sample) {
        guard s.t - stepStart >= settle else { return }
        stepSamples.append(s.xyz)
        let n = stepSamples.count
        let agree = n >= 2 && dev(stepSamples[n - 1], stepSamples[n - 2]) < 0.012
        guard agree || s.t - stepStart > stepMax else { return }
        got.append((s.t, (stepSamples[n - 1] + stepSamples[max(0, n - 2)]) / 2))
        step += 1
        if step < Self.steps.count { startStep(s.t) } else { finish(s.t) }
    }

    private func finish(_ t: Double) {
        lamp = .glow; recent = []; quietUntil = t + settle
        // Room light may drift while we measure, so blend between the two black frames.
        let d0 = got[0], d1 = got[5]
        func lit(_ i: Int) -> V3 { let k = (got[i].t - d0.t) / max(d1.t - d0.t, 0.001); return simd_max(got[i].v - (d0.v + (d1.v - d0.v) * k), .zero) }
        var r = Response(red: lit(1), green: lit(2), blue: lit(3), white: lit(4), room: (d0.v + d1.v) / 2, level: max(level(), 0.01))

        switch goal {
        case .empty:
            // Red + green + blue should equal white. If not, a hand was already on its way in: look again.
            let spoiled = Self.disagreement(r) > 0.35 || r.white.y / r.level > Self.usualLeak * 5
            if spoiled && emptyTries < 2 { emptyTries += 1; baseline = nil; wakeUntil = t + 0.8; enter(.waking, t); return }
            emptyTries = 0
            // Still unclear after three looks: use what a clear screen usually gives.
            if spoiled { let k = Self.usualLeak * r.level, i = Self.ideal; r = Response(red: i.red * k, green: i.green * k, blue: i.blue * k, white: i.white * k, room: r.room, level: r.level) }
            calibration = Calibration(empty: r, paper: nil)
            baseline = nil; wakeUntil = t + 0.6
            setGoal(.paper); enter(.waking, t)
        case .paper:
            if isNothing(r) || !looksWhite(r) { fail(isNothing(r) ? .nothing : .notPaper, t); return }
            calibration.paper = r; calibration.date = Date()
            setGoal(.color); heldLevel = nil; enter(.held, t)
        case .color:
            if !forced && isNothing(r) { fail(.nothing, t); return }
            // Dark things send back little light. Go round once more and average.
            let paper = calibration.paper.map { $0.white.y / $0.level } ?? Self.usualPaper
            if firstPass == nil && r.white.y / r.level < paper * 0.15 { firstPass = r; begin(t); return }
            if let f = firstPass { r = f.averaged(with: r); firstPass = nil }
            let out = Self.solve(r, calibration)
            if out.confidence < 0.72 && !retried && !forced { retried = true; fail(.moved, t); return }
            retried = false; heldLevel = nil; enter(.held, t)
            onReading?(out)
        }
    }
    private func fail(_ f: Failure, _ t: Double) {
        // Nothing was there: what we took for an object is just the room now.
        if f == .nothing { baseline = nil; wakeUntil = t + 0.5; probedLevel = nil }
        enter(.failed(f), t)
    }

    private var emptyLight: Double { calibration.empty.map { $0.white.y * level() / $0.level } ?? 5 }
    private func isNothing(_ r: Response) -> Bool {
        return r.white.y < emptyLight * 1.35 + 0.3
    }
    private func looksWhite(_ r: Response) -> Bool {
        let e = calibration.empty?.white.y ?? 5
        guard r.white.y > e * 3 else { return false }
        let a = Self.amounts(r, against: Self.ideal), m = a.max()
        return a.min() > m * 0.25     // screens and sensors differ, so only catch clearly coloured things
    }

    // MARK: The maths
    /// What a perfect white would send back if screen and sensor were ideal.
    static let ideal: Response = {
        let m = Pigment.p3ToXYZ
        let r = V3(m[0].x, m[1].x, m[2].x), g = V3(m[0].y, m[1].y, m[2].y), b = V3(m[0].z, m[1].z, m[2].z)
        return Response(red: r, green: g, blue: b, white: r + g + b, room: .zero, level: 1)
    }()
    /// How much of each light came back, compared with a reference object.
    static func amounts(_ r: Response, against w: Response) -> V3 {
        func k(_ a: V3, _ b: V3) -> Double { max(simd_dot(a, b) / max(simd_dot(b, b), 1e-9), 0) }
        return V3(k(r.red, w.red), k(r.green, w.green), k(r.blue, w.blue)) * (w.level / r.level)
    }
    /// Light that reaches the sensor with nothing in front, per unit of screen level. Measured on a MacBook Pro.
    static let usualLeak = 2.4, usualPaper = 173.0, paperWhite = 0.90, leakShare = 0.5

    static func solve(_ r: Response, _ c: Calibration) -> Reading {
        var r = r
        let measured = r
        var w = c.paper ?? {
            let k = usualPaper, i = ideal
            return Response(red: i.red * k, green: i.green * k, blue: i.blue * k, white: i.white * k, room: .zero, level: 1)
        }()
        // Part of the screen's light reaches the sensor through the glass. Take it out of both sides.
        if let e = c.empty {
            // The leak is about one percent of what paper returns. Never believe more than three.
            let cap = 0.03 * simd_reduce_add(w.white) / w.level * e.level / max(simd_reduce_add(e.white), simd_reduce_add(e.red + e.green + e.blue), 1e-9)
            let trust = leakShare * min(1, cap)
            func less(_ x: inout Response, _ k: Double) {
                x.red = simd_max(x.red - e.red * k, .zero); x.green = simd_max(x.green - e.green * k, .zero)
                x.blue = simd_max(x.blue - e.blue * k, .zero); x.white = simd_max(x.white - e.white * k, .zero)
            }
            less(&r, trust * r.level / e.level); less(&w, trust * w.level / e.level)
        }

        // What an eye would see: all the light that comes back, whichever flash caused it. Vivid things often answer
        // a green flash partly in red, so matching each flash only with its own colour makes oranges look yellow.
        // Paper under red, green and blue says how to turn sensor numbers into screen colours.
        let paper = simd_double3x3(columns: (w.red, w.green, w.blue))
        guard abs(paper.determinant) > 1e-6 else { return Reading(color: .black, confidence: 0, calibrated: false, response: measured) }
        let toScreen = paper.inverse, scale = w.level / r.level
        let parts = toScreen * (r.red + r.green + r.blue) * scale
        let whole = toScreen * r.white * scale / simd_max(toScreen * w.white, V3(repeating: 0.2))
        // Two measurements of the same thing: average them.
        var a = (parts + whole) / 2 * paperWhite
        if a.max() > 1 { a /= a.max() }
        return Reading(color: Pigment(a).inP3, confidence: check(r, w), calibrated: c.paper != nil, response: measured)
    }
    static func disagreement(_ r: Response) -> Double {
        let sum = simd_reduce_add(r.red + r.green + r.blue), w = simd_reduce_add(r.white)
        return max(abs(sum - w) - 3 - simd_reduce_add(r.room) * 0.012, 0) / max(w, 1e-9)     // allow for noise, which grows with room light
    }
    private static func check(_ r: Response, _ w: Response) -> Double {
        func k(_ x: Response) -> Double { simd_reduce_add(x.white) / max(simd_reduce_add(x.red + x.green + x.blue), 1e-9) }
        // Very dark objects send back so little light that noise dominates; allow for one sensor step.
        let sum = simd_reduce_add(r.red + r.green + r.blue), off = abs(simd_reduce_add(r.white) - sum * k(w))
        return max(0, 1 - max(0, off - 1.5) / max(sum * k(w), 1e-9))
    }
}
