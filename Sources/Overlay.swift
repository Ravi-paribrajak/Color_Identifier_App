import AppKit
import SwiftUI

extension Pigment {
    var ui: Color { let c = Pigment.clamp01(p3); return Color(.displayP3, red: Pigment.encode(c.x), green: Pigment.encode(c.y), blue: Pigment.encode(c.z)) }
}

final class Model: ObservableObject {
    enum Sheet { case none, library, help }
    @Published var title = ""
    @Published var hint = ""
    @Published var progress = 0.0
    @Published var measuring = false
    @Published var showStatus = true
    @Published var result: Swatch?
    @Published var showResult = false
    @Published var calibrated = true
    @Published var match: Match?
    @Published var matchWith: Swatch?
    @Published var format: Format = .hex
    @Published var sound = true
    @Published var voice = false
    @Published var toast: String?
    @Published var sheet: Sheet = .none
    @Published var items: [Swatch] = []
    @Published var picked = 0
    @Published var sensor = V3.zero
    @Published var calibrating = false
    /// What text sits on: nil is the black room.
    var ink: Color { (result?.color.ink ?? Pigment(r: 0.93, g: 0.92, b: 0.90)).ui }
}

struct OverlayView: View {
    @ObservedObject var m: Model
    var act: (Character) -> Void = { _ in }

    static func display(_ s: CGFloat) -> Font { face(heavy, s) ?? .system(size: s, weight: .heavy) }
    static func text(_ s: CGFloat) -> Font { face(medium, s) ?? .system(size: s, weight: .semibold) }
    // Loaded by file: both weights carry the same internal name, so asking by name would mix them up.
    private static let heavy = load("Bricolage-ExtraBold"), medium = load("Bricolage-SemiBold")
    private static func load(_ n: String) -> CTFontDescriptor? {
        let dirs = [Bundle.main.resourceURL, URL(fileURLWithPath: "Resources")].compactMap { $0 }
        for d in dirs { if let x = CTFontManagerCreateFontDescriptorsFromURL(d.appendingPathComponent(n + ".ttf") as CFURL) as? [CTFontDescriptor], let f = x.first { return f } }
        return nil
    }
    private static func face(_ d: CTFontDescriptor?, _ s: CGFloat) -> Font? { d.map { Font(CTFontCreateWithFontDescriptor($0, s, nil)) } }
    static func mono(_ s: CGFloat) -> Font { .system(size: s, weight: .medium, design: .monospaced) }

    var body: some View {
        GeometryReader { g in
            let H = g.size.height, pad = H * 0.050
            ZStack {
                if m.sheet == .none {
                    status(H)
                    if m.showResult, let r = m.result { result(r, H).padding(pad).transition(.opacity) }
                    if !m.measuring && (m.result == nil || m.showResult) { footer(H).padding(.horizontal, pad).padding(.bottom, H * 0.024).transition(.opacity) }
                }
                if m.sheet == .library { LibraryView(m: m, H: H, act: act).transition(.opacity.combined(with: .offset(y: 24))) }
                if m.sheet == .help { HelpView(H: H).transition(.opacity.combined(with: .offset(y: 24))) }
                if let t = m.toast {
                    Text(t).font(Self.text(H * 0.019)).padding(.horizontal, H * 0.024).padding(.vertical, H * 0.012)
                        .background(Capsule().fill(.white)).foregroundStyle(.black)
                        .position(x: g.size.width / 2, y: H * 0.35).transition(.scale(scale: 0.8).combined(with: .opacity))
                }
            }
            .foregroundStyle(m.ink)
        }
        .ignoresSafeArea()
    }

    // MARK: Status line
    @ViewBuilder private func status(_ H: CGFloat) -> some View {
        if m.showStatus {
            let small = m.measuring || m.showResult
            VStack(spacing: H * 0.014) {
                Text(m.title).font(Self.display(H * (small ? 0.030 : 0.062))).id(m.title).transition(.opacity)
                if !m.hint.isEmpty && !m.measuring { Text(m.hint).font(Self.text(H * 0.021)).opacity(0.62).multilineTextAlignment(.center).lineSpacing(H * 0.005) }
                if m.progress > 0 {
                    Capsule().fill(.white.opacity(0.18)).frame(width: H * 0.24, height: 3)
                        .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: H * 0.24 * m.progress, height: 3) }
                        .padding(.top, H * 0.006)
                }
            }
            .foregroundStyle(m.measuring ? Color.white : m.ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(y: H * (m.measuring ? 0.37 : (m.showResult ? -0.06 : 0.06)))
        }
    }

    // MARK: Result
    private func result(_ r: Swatch, _ H: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            if let x = m.match, let w = m.matchWith {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: H * 0.006) {
                        Text("\(x.percent)%").font(Self.display(H * 0.20)).kerning(-H * 0.006)
                        Text(x.verdict).font(Self.display(H * 0.036))
                        Text("\(w.name) \(w.color.hex)  against  \(r.name) \(r.color.hex)   ΔE \(String(format: "%.1f", x.delta))").font(Self.mono(H * 0.0155)).opacity(0.75)
                    }.foregroundStyle(w.color.ink.ui)
                    Spacer()
                }
            } else {
                HStack(alignment: .bottom, spacing: H * 0.05) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(r.name).font(Self.display(H * (r.name.count > 14 ? 0.098 : 0.135))).kerning(-H * 0.004).lineLimit(1).minimumScaleFactor(0.5)
                        Text(m.format == .hex ? r.color.hex : r.color.text(m.format)).font(Self.display(H * (m.format == .hex ? 0.056 : 0.034))).lineLimit(1).minimumScaleFactor(0.5).opacity(0.92)
                        Text(detail(r)).font(Self.mono(H * 0.0148)).opacity(0.66).padding(.top, H * 0.014)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: H * 0.022) {
                        VStack(alignment: .trailing, spacing: H * 0.007) {
                            ForEach(Format.allCases.filter { $0 != m.format && $0 != .swift }, id: \.self) { f in
                                Text(r.color.text(f)).font(Self.mono(H * 0.0148)).opacity(0.82)
                            }
                        }
                        strip("Shades", r.color.ramp, H)
                        strip("Goes with", r.color.partners, H)
                    }
                }
            }
        }
        .padding(.bottom, H * 0.034)
    }
    private func detail(_ r: Swatch) -> String {
        let d = DateFormatter(); d.dateFormat = "d MMM, HH:mm"
        var s = String(format: "No. %03d   %@   ", r.number, d.string(from: r.date))
        s += m.calibrated ? "\(Int(r.confidence * 100))% steady" : "lightness is a guess, press W to set white"
        if !r.color.fitsSRGB { s += "   beyond sRGB" }
        return s
    }
    private func strip(_ label: String, _ cs: [Pigment], _ H: CGFloat) -> some View {
        HStack(spacing: H * 0.014) {
            Text(label).font(Self.text(H * 0.0155)).opacity(0.66)
            HStack(spacing: 0) { ForEach(cs.indices, id: \.self) { i in Rectangle().fill(cs[i].ui).frame(width: H * (cs.count > 5 ? 0.034 : 0.102), height: H * 0.040) } }
                .clipShape(RoundedRectangle(cornerRadius: H * 0.010)).overlay(RoundedRectangle(cornerRadius: H * 0.010).strokeBorder(m.ink.opacity(0.22), lineWidth: 1))
        }
    }

    // MARK: Footer
    private func footer(_ H: CGFloat) -> some View {
        VStack {
            Spacer()
            HStack(spacing: H * 0.017) {
                if m.calibrating { key("K", "Skip", H, "k") } else {
                    if m.showResult { key("C", "Copy", H, "c"); key("F", "Format", H, "f"); if m.items.count > 1 { key("M", m.match == nil ? "Match with last" : "Close match", H, "m") } }
                    key("L", "Library", H, "l"); key("Space", "Read now", H, " "); key("W", "Set white", H, "w")
                    key("S", m.sound ? "Sound on" : "Sound off", H, "s"); key("V", m.voice ? "Voice on" : "Voice off", H, "v"); key("?", "Help", H, "?")
                }
                key("Esc", "Quit", H, "\u{1b}")
                Spacer()
                Text(String(format: "sensor X %.0f Y %.0f Z %.0f  camera off", m.sensor.x, m.sensor.y, m.sensor.z)).font(Self.mono(H * 0.0125)).lineLimit(1).fixedSize().opacity(0.5)
            }
        }
    }
    private func key(_ k: String, _ t: String, _ H: CGFloat, _ c: Character) -> some View {
        Button { act(c) } label: {
            HStack(spacing: H * 0.007) {
                Text(k).font(Self.mono(H * 0.0118)).padding(.horizontal, H * 0.007).padding(.vertical, H * 0.0028)
                    .overlay(RoundedRectangle(cornerRadius: H * 0.005).strokeBorder(m.ink.opacity(0.4), lineWidth: 1))
                Text(t).font(Self.text(H * 0.0142)).lineLimit(1).fixedSize()
            }.opacity(0.72).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct LibraryView: View {
    @ObservedObject var m: Model
    let H: CGFloat, act: (Character) -> Void
    static let columns = 6, rows = 3
    var body: some View {
        let per = Self.columns * Self.rows, all = Array(m.items.reversed()), page = m.picked / per, shown = Array(all.dropFirst(page * per).prefix(per))
        VStack(alignment: .leading, spacing: H * 0.028) {
            HStack(alignment: .firstTextBaseline) {
                Text(all.isEmpty ? "Nothing soaked up yet" : "\(all.count) colour\(all.count == 1 ? "" : "s")").font(OverlayView.display(H * 0.062))
                Spacer()
                if all.count > per { Text("Page \(page + 1) of \((all.count - 1) / per + 1)").font(OverlayView.text(H * 0.018)).opacity(0.6) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: H * 0.016), count: Self.columns), spacing: H * 0.016) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, s in
                    let on = page * per + i == m.picked
                    VStack(alignment: .leading, spacing: 2) {
                        Spacer()
                        Text(s.name).font(OverlayView.display(H * 0.020)).lineLimit(1).minimumScaleFactor(0.7)
                        Text(s.color.hex).font(OverlayView.mono(H * 0.0142)).opacity(0.8)
                    }
                    .foregroundStyle(s.color.ink.ui).padding(H * 0.016)
                    .frame(maxWidth: .infinity, alignment: .leading).frame(height: H * 0.185)
                    .background(RoundedRectangle(cornerRadius: H * 0.020).fill(s.color.ui))
                    .overlay(RoundedRectangle(cornerRadius: H * 0.026).strokeBorder(.white, lineWidth: on ? 3 : 0).padding(-6))
                    .onTapGesture { m.picked = page * per + i; act("\r") }
                }
            }
            Spacer(minLength: 0)
            Text(all.isEmpty ? "Hold something up to the notch and it lands here.     Esc  Back" : "Arrows  Choose     Return  Copy     M  Match with latest     Delete  Remove     1  Save CSS     2  Save JSON     3  Save Adobe swatches     Esc  Back")
                .font(OverlayView.text(H * 0.0155)).opacity(0.66)
        }
        .foregroundStyle(.white).padding(.horizontal, H * 0.12).padding(.top, H * 0.12).padding(.bottom, H * 0.040)
    }
}

struct HelpView: View {
    let H: CGFloat
    private let steps: [(Pigment?, String, String)] = [
        (Pigment(r: 0.03, g: 0.03, b: 0.03), "Dark", "The screen goes black, so the sensor sees only the light in your room. That gets subtracted."),
        (Pigment(r: 0.9, g: 0.02, b: 0.02), "Red, green, blue", "The screen lights your object with one pure colour at a time and adds up all the light that comes back."),
        (Pigment(r: 0.95, g: 0.95, b: 0.95), "White", "The same measurement again, all at once. If the two do not agree, the object moved."),
        (Pigment(hex: "#F77F33"), "Answer", "Your sheet of white paper is the yardstick. Everything else is measured against it."),
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: H * 0.034) {
            Text("Your screen is the lamp.\nThe light sensor is the eye.").font(OverlayView.display(H * 0.062)).lineSpacing(-H * 0.004)
            VStack(alignment: .leading, spacing: H * 0.022) {
                ForEach(steps.indices, id: \.self) { i in
                    HStack(alignment: .top, spacing: H * 0.022) {
                        Circle().fill(i == 1 ? AnyShapeStyle(AngularGradient(colors: [.red, .green, .blue, .red], center: .center)) : AnyShapeStyle(steps[i].0!.ui)).overlay(Circle().strokeBorder(.white.opacity(0.3), lineWidth: 1)).frame(width: H * 0.034, height: H * 0.034)
                        VStack(alignment: .leading, spacing: H * 0.004) {
                            Text(steps[i].1).font(OverlayView.display(H * 0.022))
                            Text(steps[i].2).font(OverlayView.text(H * 0.018)).opacity(0.7).frame(maxWidth: H * 0.86, alignment: .leading)
                        }
                    }
                }
            }
            Text("Flat, matt things read best. Shiny ones throw some of the lamp straight back and come out lighter.\nThe camera is never used, and nothing leaves your Mac.     Esc  Back").font(OverlayView.text(H * 0.017)).opacity(0.6).lineSpacing(H * 0.006)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, H * 0.12).padding(.top, H * 0.13)
    }
}
