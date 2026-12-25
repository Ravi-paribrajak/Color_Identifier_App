import AppKit
import SwiftUI

final class StageWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { r }   // cover the strip beside the notch too
}

enum Display {
    /// The Mac's own screen: the light sensor sits in it.
    static var builtIn: NSScreen? {
        NSScreen.screens.first { s in (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32).map { CGDisplayIsBuiltin($0) != 0 } ?? false }
    }
    private static let services = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    /// Backlight level, 0...1. Read only: Soak never changes your brightness.
    static func brightness(_ s: NSScreen) -> Double {
        typealias F = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
        guard let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32, let h = services, let f = dlsym(h, "DisplayServicesGetLinearBrightness") else { return 0.5 }
        var x: Float = 0; return unsafeBitCast(f, to: F.self)(id, &x) == 0 && x > 0 ? Double(x) : 0.5
    }
    static func headroom(_ s: NSScreen) -> Double { max(1, min(16, s.maximumExtendedDynamicRangeColorComponentValue)) }
    /// Half width and height of the notch in screen heights. Macs without one get a lamp at the top centre.
    static func notch(_ s: NSScreen) -> CGSize {
        let H = s.frame.height
        guard s.safeAreaInsets.top > 0, let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea else { return CGSize(width: 0.08, height: 0.012) }
        return CGSize(width: (r.minX - l.maxX) / 2 / H, height: s.safeAreaInsets.top / H)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let demo: Bool, limit: Double?
    private var window: StageWindow!, stage: Stage!, sensor: LightSource!, actor: Actor?, view: StageView!
    private var awake: NSObjectProtocol?, began = 0.0

    init(demo: Bool, limit: Double?) { self.demo = demo; self.limit = limit }

    func applicationDidFinishLaunching(_ n: Notification) {
        guard let screen = Display.builtIn ?? (demo ? NSScreen.main : nil) else { return stop("Soak needs the Mac's own screen", "The light sensor is next to the camera, so open the lid and try again.") }
        let renderer: Renderer
        do { renderer = try Renderer() } catch { return stop("Soak could not start the graphics", error.localizedDescription) }

        if demo {
            let p = PretendSensor(); sensor = p
            stage = Stage(library: Library(folder: nil), calibration: Calibration())
            p.lamp = { [unowned self] in stage.reader.lamp }
            stage.reader.level = { 5 }; p.peak = 5
            actor = Actor(sensor: p, stage: stage, things: ["#F3F3F3", "#F77F33", "#0F6B4F", "#9B111E", "#E8D3A9", "#1F3FD1"].map { Pigment(hex: $0)! })
        } else {
            guard let s = HardwareSensor() else { return stop("No colour light sensor found", "Soak reads colour with the sensor behind True Tone. This Mac does not seem to have one. You can still look around with:  Soak --demo") }
            sensor = s
            let lib = Library(folder: Library.home)
            stage = Stage(library: lib, calibration: lib.calibration)
            stage.reader.level = { Display.headroom(screen) * Display.brightness(screen) }
            stage.copy = { NSPasteboard.general.clearContents(); NSPasteboard.general.setString($0, forType: .string) }
        }
        stage.headroom = { Display.headroom(screen) }
        let notch = Display.notch(screen)

        window = StageWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = true; window.backgroundColor = .black; window.collectionBehavior = [.fullScreenPrimary, .managed]
        view = StageView(frame: NSRect(origin: .zero, size: screen.frame.size), renderer: renderer)
        view.frameCallback = { [unowned self] t in
            let u = stage.tick(t)
            if let l = limit, t - began > l { print("frames \(view.frames), \(String(format: "%.0f", Double(view.frames) / l)) per second, readings \(stage.library.items.map { $0.color.hex + " " + $0.name })"); NSApp.terminate(nil) }
            return u.scene.uniforms(size: view.metal.drawableSize, t: u.t, headroom: u.headroom, notch: notch)
        }
        let over = NSHostingView(rootView: OverlayView(m: stage.model) { [unowned self] in press($0) })
        over.frame = view.bounds; over.autoresizingMask = [.width, .height]; over.sizingOptions = []
        view.addSubview(over)
        window.contentView = view
        window.setFrame(screen.frame, display: true)
        NSApp.presentationOptions = [.hideDock, .hideMenuBar]
        window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)

        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [unowned self] e in
            guard e.window === window, !e.modifierFlags.contains(.command), window.attachedSheet == nil, let c = e.charactersIgnoringModifiers?.first else { return e }
            press(Character(c.lowercased())); return nil
        }
        awake = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .userInitiated], reason: "Reading colours")
        began = now()
        if CommandLine.arguments.contains("--trace") {
            let t0 = began; stage.trace = { print(String(format: "%7.2f  ", now() - t0) + $0) }
            sensor.onSample = { [unowned self] in
                actor?.step($0.t); stage.feed($0)
                print(String(format: "%7.2f    X %7.2f  Y %7.2f  Z %7.2f  ", $0.t - t0, $0.xyz.x, $0.xyz.y, $0.xyz.z) + "\(stage.reader.lamp)" + String(format: "  level %.2f", stage.reader.level()))
            }
        } else { sensor.onSample = { [unowned self] in actor?.step($0.t); stage.feed($0) } }
        sensor.start()
    }

    private func press(_ c: Character) {
        switch stage.key(c, now()) {
        case .quit: NSApp.terminate(nil)
        case .save(let k): save(k)
        default: break
        }
    }
    private func save(_ k: Library.Kind) {
        let p = NSSavePanel(); p.nameFieldStringValue = "soak-colors.\(k.rawValue)"; p.message = "Save your colours as \(k.label)"
        p.beginSheetModal(for: window) { [unowned self] r in
            guard r == .OK, let u = p.url else { return }
            do { try stage.library.export(k).write(to: u); stage.toast("Saved \(u.lastPathComponent)") } catch { stage.toast("Could not save: \(error.localizedDescription)") }
        }
    }
    private func stop(_ a: String, _ b: String) {
        let x = NSAlert(); x.messageText = a; x.informativeText = b; x.runModal(); NSApp.terminate(nil)
    }
    func applicationDidResignActive(_ n: Notification) { stage?.reader.pause(now()) }
    func applicationDidBecomeActive(_ n: Notification) { stage?.reader.pause(now()) }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) { sensor?.stop() }
}

/// `Soak --doctor`: what this Mac can and cannot do.
enum Doctor {
    static func run() -> Int32 {
        func line(_ ok: Bool, _ s: String) { print((ok ? "  yes   " : "  NO    ") + s) }
        var good = true
        if let s = HardwareSensor(), let v = s.read() { line(true, String(format: "colour light sensor, now reading X %.1f  Y %.1f  Z %.1f", v.x, v.y, v.z)) } else { line(false, "colour light sensor (needed)"); good = false }
        if let s = Display.builtIn {
            line(true, "built-in screen, \(Int(s.frame.width)) x \(Int(s.frame.height))\(s.safeAreaInsets.top > 0 ? ", with a notch" : ", no notch: hold things under the camera")")
            let p = s.maximumPotentialExtendedDynamicRangeColorComponentValue
            line(p > 1, p > 1 ? String(format: "brighter than white, up to %.0f times", p) : "brighter than white (works without, best at full brightness)")
        } else { line(false, "built-in screen (needed, open the lid)"); good = false }
        do { _ = try Renderer(); line(true, "Metal") } catch { line(false, "Metal: \(error.localizedDescription)"); good = false }
        let l = Library(folder: Library.home); line(l.calibration.paper != nil, l.calibration.paper != nil ? "white is set" : "white is not set yet (Soak asks on first run)")
        print("  \(l.items.count) colours saved in \((Library.home.path as NSString).abbreviatingWithTildeInPath)")
        return good ? 0 : 1
    }
}
