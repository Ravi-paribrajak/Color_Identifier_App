import Foundation
import IOKit.hidsystem
import simd

protocol LightSource: AnyObject {
    var onSample: ((Sample) -> Void)? { get set }
    func start()
    func stop()
}

func now() -> Double { ProcessInfo.processInfo.systemUptime }

// The sensor beside the camera that macOS uses for auto-brightness and True Tone.
// These calls live in IOKit but have no public header, so they are declared by name.
@_silgen_name("IOHIDEventSystemClientCreate") private func hidCreate(_ a: CFAllocator?) -> Unmanaged<IOHIDEventSystemClient>?
@_silgen_name("IOHIDEventSystemClientSetMatching") private func hidMatch(_ c: IOHIDEventSystemClient, _ d: CFDictionary)
private typealias HIDCallback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, CFTypeRef) -> Void
@_silgen_name("IOHIDEventSystemClientRegisterEventCallback") private func hidRegister(_ c: IOHIDEventSystemClient, _ cb: HIDCallback, _ t: UnsafeMutableRawPointer?, _ r: UnsafeMutableRawPointer?)
@_silgen_name("IOHIDEventSystemClientScheduleWithRunLoop") private func hidSchedule(_ c: IOHIDEventSystemClient, _ r: CFRunLoop, _ m: CFString)
@_silgen_name("IOHIDEventSystemClientUnscheduleWithRunLoop") private func hidUnschedule(_ c: IOHIDEventSystemClient, _ r: CFRunLoop, _ m: CFString)
@_silgen_name("IOHIDServiceClientCopyEvent") private func hidCopy(_ s: IOHIDServiceClient, _ type: Int64, _ o: Int32, _ ts: Int64) -> Unmanaged<CFTypeRef>?
@_silgen_name("IOHIDEventGetFloatValue") private func hidFloat(_ e: CFTypeRef, _ field: Int32) -> Double
@_silgen_name("IOHIDEventGetType") private func hidType(_ e: CFTypeRef) -> UInt32

private let alsType: Int32 = 12
private func colour(_ e: CFTypeRef) -> V3 {
    V3(hidFloat(e, alsType << 16 | 7), hidFloat(e, alsType << 16 | 8), hidFloat(e, alsType << 16 | 9))
}

final class HardwareSensor: LightSource {
    var onSample: ((Sample) -> Void)?
    private var client: IOHIDEventSystemClient?, service: IOHIDServiceClient?
    private var timer: Timer?, lastEvent = 0.0

    /// Nil when this Mac has no colour light sensor.
    init?() {
        guard let c = hidCreate(nil)?.takeRetainedValue() else { return nil }
        hidMatch(c, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 4] as CFDictionary)
        guard let s = (IOHIDEventSystemClientCopyServices(c) as? [IOHIDServiceClient])?.first,
              let e = hidCopy(s, Int64(alsType), 0, 0)?.takeRetainedValue(),
              hidFloat(e, alsType << 16 | 6) == 1 else { return nil }   // 1 = reports CIE XYZ
        client = c; service = s
    }

    func read() -> V3? { service.flatMap { hidCopy($0, Int64(alsType), 0, 0)?.takeRetainedValue() }.map(colour) }

    func start() {
        guard let c = client, let s = service else { return }
        IOHIDServiceClientSetProperty(s, "ReportInterval" as CFString, 100_000 as CFNumber)   // ten reports a second
        hidRegister(c, { target, _, _, event in
            guard hidType(event) == 12, let target else { return }
            let me = Unmanaged<HardwareSensor>.fromOpaque(target).takeUnretainedValue()
            me.lastEvent = now()
            me.onSample?(Sample(t: me.lastEvent, xyz: colour(event)))
        }, Unmanaged.passUnretained(self).toOpaque(), nil)
        hidSchedule(c, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        // If reports ever stop arriving, ask for them instead.
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self, now() - self.lastEvent > 0.5, let v = self.read() else { return }
            self.onSample?(Sample(t: now(), xyz: v))
        }
        RunLoop.main.add(t, forMode: .common); timer = t
    }
    func stop() {
        timer?.invalidate(); timer = nil
        if let c = client { hidUnschedule(c, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) }
    }
}

/// A made-up room, screen and object. Used by the tests and by --demo.
final class PretendSensor: LightSource {
    var onSample: ((Sample) -> Void)?
    /// What the screen is showing, asked for at every report.
    var lamp: () -> Lamp = { .glow }
    var object: Pigment?, cover = 0.0
    /// Share of the green flash that comes back red, and of the blue flash that comes back green, as vivid things do.
    var crossRed = 0.0, crossGreen = 0.0
    var room = V3(142, 147, 167), reach = 60.0, leak = 1.0, noise = 0.002, peak = 5.0
    private var seen = V3.zero, timer: Timer?, rng = SystemRandomNumberGenerator()

    func sample(_ t: Double) -> Sample {
        let l = lamp()
        let drive = l.rgb * (l == .glow ? 0.45 : 1) * peak
        let k = object == nil ? 0 : reach * cover, o = object?.p3 ?? .zero
        let back = drive * leak + (drive * o + V3(drive.y * crossRed, drive.z * crossGreen, 0)) * k
        let target = room * (1 - 0.93 * cover) + Pigment.mul(Pigment.p3ToXYZ, back)
        let mid = (seen + target) / 2     // a report straddles the change it was taken in
        seen = target
        let n = 1 + noise * Double.random(in: -1...1, using: &rng)
        return Sample(t: t, xyz: mid * n)
    }
    func start() {
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in guard let self else { return }; self.onSample?(self.sample(now())) }
        RunLoop.main.add(t, forMode: .common); timer = t
    }
    func stop() { timer?.invalidate(); timer = nil }
}
