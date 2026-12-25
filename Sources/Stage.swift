import AppKit
import SwiftUI

/// Turns what the reader notices into light, liquid, words and sound.
/// Knows nothing about windows, so the live app, the demo and the offline renderer all run this same code.
final class Stage {
    let reader: Reader, library: Library, model = Model(), sound = Sound()
    var scene = Scene()
    var headroom: () -> Double = { 1 }
    var copy: (String) -> Void = { _ in }
    var animated = true
    private var t = 0.0, lastTick: Double?, later: [(Double, () -> Void)] = [], lastSensor = 0.0
    private var readings = 0, whiteJustSet = false
    /// Called with every state change. Used by --trace.
    var trace: ((String) -> Void)?

    init(library: Library, calibration: Calibration) {
        self.library = library
        reader = Reader(calibration: calibration)
        model.items = library.items
        model.calibrated = calibration.paper != nil
        reader.onPhase = { [weak self] in self?.phase($0) }
        reader.onReading = { [weak self] in self?.show($0) }
        reader.onCalibration = { [weak self] in self?.library.calibration = $0 }
        reader.onGoal = { [weak self] in self?.model.calibrating = $0 != .color; self?.whiteJustSet = $0 == .color }
        model.calibrating = reader.goal != .color
        phase(.waking)
    }

    private func change(_ a: Animation = .easeInOut(duration: 0.22), _ f: () -> Void) { if animated { withAnimation(a, f) } else { f() } }
    private func after(_ d: Double, _ f: @escaping () -> Void) { later.append((t + d, f)) }

    func feed(_ s: Sample) {
        guard model.sheet == .none else { return }
        t = s.t; reader.feed(s)
        if s.t - lastSensor > 0.25 { lastSensor = s.t; model.sensor = s.xyz }
    }

    func tick(_ time: Double) -> Uniformable {
        t = time
        let due = later.filter { $0.0 <= t }; later.removeAll { $0.0 <= t }; due.forEach { $0.1() }
        let measuring: Bool = { if case .measuring = reader.phase { return true }; return false }()
        scene.set(lamp: reader.lamp, measuring: measuring, at: t)
        scene.dimGoal = model.sheet == .none ? 0 : 1
        scene.step(min(t - (lastTick ?? t), 0.1), t); lastTick = t
        return Uniformable(scene: scene, t: t, headroom: headroom())
    }
    struct Uniformable { let scene: Scene, t: Double, headroom: Double }

    // MARK: Reader events
    private func say(_ title: String, _ hint: String = "", progress: Double = 0, show: Bool = true) {
        if model.title != title || model.hint != hint || model.showStatus != show { change { model.title = title; model.hint = hint; model.showStatus = show } }
        model.progress = progress
    }
    private func phase(_ p: Reader.Phase) {
        scene.holdGoal = 0; scene.presenceGoal = 0
        var measuring = false
        trace?("\(p)  goal \(reader.goal)")
        switch p {
        case .waking:
            if reader.goal == .empty { say("Warming up the lamp", "Keep the top of the screen clear. It will flash once.") } else { idle() }
        case .idle: idle()
        case .near: scene.presenceGoal = 0.6; say("Closer", "Flat against the glass, right over the light.", show: true)
        case .hold(let x):
            if scene.presenceGoal == 0, x == 0 { sound.notice() }
            scene.presenceGoal = 1; scene.holdGoal = x
            say("Hold it there", "", progress: max(0.02, x * 0.25))
        case .measuring(let i):
            measuring = true
            if !model.measuring { change { model.measuring = true; model.showResult = false; model.match = nil; model.matchWith = nil }; scene.under = nil; scene.pour = nil }
            say([reader.secondLook ? "A dark one. Second look" : "Dark, to hear the room", "Red", "Green", "Blue", "All of it", "Dark again"][i], progress: 0.25 + 0.75 * Double(i + 1) / 6)
            sound.light(i)
        case .held:
            if whiteJustSet { whiteJustSet = false; say("White is set", "Now hold up anything with a colour.") } else { say("", show: false) }
        case .failed(let f):
            sound.miss()
            switch f {
            case .nothing: say("Nothing there", "Hold it right against the notch, or press Space to read anyway.")
            case .moved: say("It moved", "Keep it still and Soak will try again.")
            case .notPaper: say("That is not plain white paper", "Try a blank sheet, flat against the notch.")
            }
        }
        if model.measuring != measuring { change { model.measuring = measuring } }
        if reader.calibration.paper != nil, !model.calibrated { model.calibrated = true }
    }
    private func idle() {
        switch reader.goal {
        case .empty: say("Warming up the lamp", "Keep the top of the screen clear. It will flash once.")
        case .paper: say("Hold up plain white paper", "Flat against the notch, once. It teaches Soak what white looks like on your Mac.")
        case .color:
            if model.result == nil { say("Hold something up to the notch", "Flat against the glass, right over the light.\nThe screen flashes, then drinks its colour.") }
            else if model.showResult && model.match == nil { say("Hold up the next thing") }
            else { say("", show: false) }
        }
    }
    private func show(_ r: Reading) {
        readings += 1
        trace?("read \(r.color.hex) steady \(r.confidence) \(r.response)")
        library.log(r)
        let s = library.add(r)
        scene.pour(r.color, at: t); sound.pour(r.color)
        model.result = s; model.items = library.items; model.calibrated = r.calibrated; model.showResult = false
        copy(r.color.text(model.format))
        let n = readings
        after(1.25) { [weak self] in guard let self, n == self.readings, !self.model.measuring else { return }; self.change(.spring(response: 0.55, dampingFraction: 0.72)) { self.model.showResult = true } }
        after(1.7) { [weak self] in guard let self, n == self.readings else { return }; self.toast("Copied \(r.color.text(self.model.format))") }
        if model.voice { sound.say(s.name) }
    }
    func toast(_ x: String) {
        change(.spring(response: 0.3, dampingFraction: 0.7)) { model.toast = x }
        after(1.6) { [weak self] in guard let self, self.model.toast == x else { return }; self.change { self.model.toast = nil } }
    }

    // MARK: Keys
    enum Outcome { case handled, quit, save(Library.Kind), ignored }
    func key(_ c: Character, _ time: Double) -> Outcome {
        t = time
        if model.sheet != .none { return sheetKey(c) }
        if case .measuring = reader.phase { return c == "\u{1b}" ? .quit : .ignored }
        switch c {
        case "\u{1b}": return .quit
        case " ": reader.measureNow(t)
        case "k": reader.skipCalibration()
        case "w": clearResult(); reader.recalibrate(t)
        case "l": model.picked = 0; open(.library)
        case "?", "/", "h": open(.help)
        case "s": model.sound.toggle(); sound.on = model.sound; if model.sound { sound.click() }
        case "v": model.voice.toggle(); if model.voice { sound.say(model.result?.name ?? "Voice on") } else { sound.hush() }
        case "c": if let r = model.result { copy(r.color.text(model.format)); toast("Copied \(r.color.text(model.format))"); sound.click() }
        case "f":
            let a = Format.allCases; change { model.format = a[(a.firstIndex(of: model.format)! + 1) % a.count] }
            if let r = model.result { copy(r.color.text(model.format)); toast("Copied as \(model.format.label)") }; sound.click()
        case "m":
            if model.match != nil { closeMatch() } else if library.items.count > 1, let r = model.result, let i = library.items.firstIndex(where: { $0.id == r.id }), i > 0 { match(library.items[i - 1], r) }
        default: return .ignored
        }
        return .handled
    }
    private func sheetKey(_ c: Character) -> Outcome {
        let all = Array(library.items.reversed()), n = all.count
        func move(_ d: Int) { if n > 0 { model.picked = min(max(model.picked + d, 0), n - 1) } }
        if model.sheet == .help { open(.none); return .handled }
        switch c {
        case "\u{1b}", "l": open(.none)
        case Character(UnicodeScalar(NSLeftArrowFunctionKey)!): move(-1)
        case Character(UnicodeScalar(NSRightArrowFunctionKey)!): move(1)
        case Character(UnicodeScalar(NSUpArrowFunctionKey)!): move(-LibraryView.columns)
        case Character(UnicodeScalar(NSDownArrowFunctionKey)!): move(LibraryView.columns)
        case "\r", "c": if n > 0 { let x = all[model.picked].color.text(model.format); copy(x); toast("Copied \(x)"); sound.click() }
        case "m": if n > 1 { let r = library.items.last!, w = all[model.picked]; if w.id != r.id { open(.none); setResult(r); match(w, r) } }
        case "\u{7f}", "\u{8}": if n > 0 { library.remove(all[model.picked].id); model.items = library.items; move(0); if n == 1 { model.picked = 0 } }
        case "1": if n > 0 { return .save(.css) }
        case "2": if n > 0 { return .save(.json) }
        case "3": if n > 0 { return .save(.ase) }
        default: return .ignored
        }
        return .handled
    }
    private func open(_ s: Model.Sheet) {
        change(.spring(response: 0.4, dampingFraction: 0.85)) { model.sheet = s }
        reader.pause(t)
    }
    private func setResult(_ r: Swatch) { model.result = r; scene.pour = nil; scene.under = r.color; model.showResult = true }
    private func clearResult() { change { model.result = nil; model.showResult = false; model.match = nil; model.matchWith = nil }; scene.under = nil; scene.pour = nil }
    private func match(_ a: Swatch, _ b: Swatch) {
        scene.other = a.color; scene.split = 0; scene.splitGoal = 1
        if scene.pour != nil { scene.under = scene.pour; scene.pour = nil }
        change(.spring(response: 0.5, dampingFraction: 0.75)) { model.matchWith = a; model.match = Match(a.color, b.color); model.showStatus = false }
        sound.notice(); if model.voice { sound.say("\(model.match!.percent) percent. \(model.match!.verdict)") }
    }
    private func closeMatch() { scene.splitGoal = 0; change { model.match = nil; model.matchWith = nil } }
}
