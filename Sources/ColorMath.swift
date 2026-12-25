import Foundation
import simd

typealias V3 = SIMD3<Double>

/// A colour, stored as linear Display P3 (0...1 per channel, D65 white).
struct Pigment: Codable, Equatable {
    var r: Double, g: Double, b: Double
    init(_ v: V3) { r = v.x; g = v.y; b = v.z }
    init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }
    var p3: V3 { V3(r, g, b) }

    static func mul(_ m: [V3], _ v: V3) -> V3 { V3(simd_dot(m[0], v), simd_dot(m[1], v), simd_dot(m[2], v)) }

    static let p3ToXYZ = [V3(0.4865709, 0.2656677, 0.1982173), V3(0.2289746, 0.6917385, 0.0792869), V3(0, 0.0451134, 1.0439444)]
    static let xyzToP3 = [V3(2.4934969, -0.9313836, -0.4027108), V3(-0.8294890, 1.7626641, 0.0236247), V3(0.0358458, -0.0761724, 0.9568845)]
    static let srgbToXYZ = [V3(0.4124564, 0.3575761, 0.1804375), V3(0.2126729, 0.7151522, 0.0721750), V3(0.0193339, 0.1191920, 0.9503041)]
    static let xyzToSRGB = [V3(3.2404542, -1.5371385, -0.4985314), V3(-0.9692660, 1.8760108, 0.0415560), V3(0.0556434, -0.2040259, 1.0572252)]

    static func encode(_ x: Double) -> Double { x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055 }
    static func decode(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
    static func clamp01(_ v: V3) -> V3 { simd_clamp(v, V3(repeating: 0), V3(repeating: 1)) }

    var xyz: V3 { Self.mul(Self.p3ToXYZ, p3) }
    /// Linear sRGB. May fall outside 0...1 when the colour is too vivid for sRGB.
    var linearSRGB: V3 { Self.mul(Self.xyzToSRGB, xyz) }
    init(linearSRGB v: V3) { self.init(Self.mul(Self.xyzToP3, Self.mul(Self.srgbToXYZ, v))) }

    init?(hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard h.count == 6, let n = Int(h, radix: 16) else { return nil }
        self.init(linearSRGB: V3(Self.decode(Double(n >> 16 & 255) / 255), Self.decode(Double(n >> 8 & 255) / 255), Self.decode(Double(n & 255) / 255)))
    }

    var fitsSRGB: Bool { let v = linearSRGB; return v.min() > -0.004 && v.max() < 1.004 }

    // MARK: OKLab / OKLCH
    var oklab: V3 {
        let c = linearSRGB
        let l = cbrt(0.4122214708 * c.x + 0.5363325363 * c.y + 0.0514459929 * c.z)
        let m = cbrt(0.2119034982 * c.x + 0.6806995451 * c.y + 0.1073969566 * c.z)
        let s = cbrt(0.0883024619 * c.x + 0.2817188376 * c.y + 0.6299787005 * c.z)
        return V3(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                  1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                  0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }
    init(oklab v: V3) {
        let l = pow(v.x + 0.3963377774 * v.y + 0.2158037573 * v.z, 3)
        let m = pow(v.x - 0.1055613458 * v.y - 0.0638541728 * v.z, 3)
        let s = pow(v.x - 0.0894841775 * v.y - 1.2914855480 * v.z, 3)
        self.init(linearSRGB: V3(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                                 -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                                 -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s))
    }
    /// Lightness 0...1, chroma, hue in degrees.
    var oklch: V3 {
        let o = oklab, c = hypot(o.y, o.z)
        var h = atan2(o.z, o.y) * 180 / .pi
        if h < 0 { h += 360 }
        return V3(o.x, c, c < 0.0005 ? 0 : h)
    }
    init(L: Double, C: Double, h: Double) { self.init(oklab: V3(L, C * cos(h * .pi / 180), C * sin(h * .pi / 180))) }

    /// Bring a colour into range the way CSS does: give up chroma, not lightness or hue,
    /// but stop as soon as simply clipping would look the same. Keeps vivid things vivid.
    private func fitted(_ fits: (Pigment) -> Bool, _ clip: (Pigment) -> Pigment) -> Pigment {
        if fits(self) { return clip(self) }
        let k = oklch
        if k.x >= 1 { return .white }; if k.x <= 0 { return .black }
        func gap(_ p: Pigment) -> Double { simd_distance(clip(p).oklab, p.oklab) }
        if gap(self) < 0.02 { return clip(self) }
        var lo = 0.0, hi = k.y, best = self
        while hi - lo > 0.0002 { let m = (lo + hi) / 2; best = Pigment(L: k.x, C: m, h: k.z); if fits(best) || gap(best) < 0.02 { lo = m } else { hi = m } }
        return clip(best)
    }
    /// Closest colour sRGB can show.
    var inSRGB: Pigment { fitted({ $0.fitsSRGB }) { Pigment(linearSRGB: Self.clamp01($0.linearSRGB)) } }
    /// Closest colour this screen can show.
    var inP3: Pigment { fitted({ $0.p3.min() > -0.0005 && $0.p3.max() < 1.0005 }) { Pigment(Self.clamp01($0.p3)) } }
    /// sRGB, gamma encoded, 0...1.
    var srgb: V3 { let v = inSRGB.linearSRGB; let c = Self.clamp01(v); return V3(Self.encode(c.x), Self.encode(c.y), Self.encode(c.z)) }
    var bytes: (Int, Int, Int) { let s = srgb; return (Int((s.x * 255).rounded()), Int((s.y * 255).rounded()), Int((s.z * 255).rounded())) }

    // MARK: Lab and difference
    var lab: V3 {
        let w = V3(0.95047, 1, 1.08883), t = xyz / w
        func f(_ x: Double) -> Double { x > 216.0 / 24389 ? cbrt(x) : (24389.0 / 27 * x + 16) / 116 }
        let a = f(t.x), b = f(t.y), c = f(t.z)
        return V3(116 * b - 16, 500 * (a - b), 200 * (b - c))
    }
    /// CIEDE2000. About 1 is the smallest difference an eye can see side by side.
    func difference(_ o: Pigment) -> Double {
        let p = lab, q = o.lab, rad = Double.pi / 180
        let c1 = hypot(p.y, p.z), c2 = hypot(q.y, q.z), cb = pow((c1 + c2) / 2, 7)
        let G = 0.5 * (1 - sqrt(cb / (cb + 6103515625)))
        let a1 = (1 + G) * p.y, a2 = (1 + G) * q.y
        let d1 = hypot(a1, p.z), d2 = hypot(a2, q.z)
        func hue(_ b: Double, _ a: Double) -> Double { if a == 0 && b == 0 { return 0 }; let h = atan2(b, a) / rad; return h < 0 ? h + 360 : h }
        let h1 = hue(p.z, a1), h2 = hue(q.z, a2)
        let dL = q.x - p.x, dC = d2 - d1
        var dh = 0.0
        if d1 * d2 != 0 { dh = h2 - h1; if dh > 180 { dh -= 360 } else if dh < -180 { dh += 360 } }
        let dH = 2 * sqrt(d1 * d2) * sin(dh / 2 * rad)
        let Lm = (p.x + q.x) / 2, Cm = (d1 + d2) / 2
        var hm = h1 + h2
        if d1 * d2 != 0 { hm = abs(h1 - h2) <= 180 ? hm / 2 : (hm < 360 ? (hm + 360) / 2 : (hm - 360) / 2) }
        let T = 1 - 0.17 * cos((hm - 30) * rad) + 0.24 * cos(2 * hm * rad) + 0.32 * cos((3 * hm + 6) * rad) - 0.20 * cos((4 * hm - 63) * rad)
        let c7 = pow(Cm, 7), Rc = 2 * sqrt(c7 / (c7 + 6103515625))
        let Sl = 1 + 0.015 * pow(Lm - 50, 2) / sqrt(20 + pow(Lm - 50, 2)), Sc = 1 + 0.045 * Cm, Sh = 1 + 0.015 * Cm * T
        let Rt = -sin(60 * exp(-pow((hm - 275) / 25, 2)) * rad) * Rc
        return sqrt(pow(dL / Sl, 2) + pow(dC / Sc, 2) + pow(dH / Sh, 2) + Rt * dC / Sc * dH / Sh)
    }

    // MARK: Text
    var hex: String { let b = bytes; return String(format: "#%02X%02X%02X", b.0, b.1, b.2) }
    func text(_ f: Format) -> String {
        let (R, G, B) = bytes, k = oklch
        switch f {
        case .hex: return hex
        case .rgb: return "rgb(\(R) \(G) \(B))"
        case .hsl:
            let s = srgb, mx = s.max(), mn = s.min(), d = mx - mn, l = (mx + mn) / 2
            let sat = d < 1e-6 ? 0 : d / (1 - abs(2 * l - 1))
            var h = 0.0
            if d > 1e-6 {
                if mx == s.x { h = ((s.y - s.z) / d).truncatingRemainder(dividingBy: 6) } else if mx == s.y { h = (s.z - s.x) / d + 2 } else { h = (s.x - s.y) / d + 4 }
                h *= 60; if h < 0 { h += 360 }
            }
            return String(format: "hsl(%.0f %.0f%% %.0f%%)", h, sat * 100, l * 100)
        case .oklch: return String(format: "oklch(%.1f%% %.3f %.1f)", k.x * 100, k.y, k.z)
        case .p3:
            let c = Self.clamp01(p3)
            return String(format: "color(display-p3 %.3f %.3f %.3f)", Self.encode(c.x), Self.encode(c.y), Self.encode(c.z))
        case .swift:
            let c = Self.clamp01(p3)
            return String(format: "Color(.displayP3, red: %.3f, green: %.3f, blue: %.3f)", Self.encode(c.x), Self.encode(c.y), Self.encode(c.z))
        }
    }

    /// Nine steps from light to dark on the same hue.
    var ramp: [Pigment] {
        let k = oklch
        return [0.96, 0.89, 0.80, 0.71, 0.62, 0.52, 0.42, 0.32, 0.22].map { L in
            Pigment(L: L, C: k.y * min(1, 1.15 - abs(L - 0.6) * 1.6), h: k.z).inSRGB
        }
    }
    /// Colours that sit well next to this one: the opposite, and two on either side of it.
    var partners: [Pigment] { let k = oklch; return [180.0, 150, 210].map { Pigment(L: k.x, C: k.y, h: k.z + $0).inSRGB } }

    func contrast(_ o: Pigment) -> Double { let a = xyz.y + 0.05, b = o.xyz.y + 0.05; return max(a, b) / min(a, b) }
    static let white = Pigment(r: 1, g: 1, b: 1), black = Pigment(r: 0, g: 0, b: 0)
    /// The readable ink for text on this colour: near white or near black, tinted by the hue.
    var ink: Pigment {
        let k = oklch, light = Pigment(L: 0.985, C: min(k.y, 0.012), h: k.z).inSRGB, dark = Pigment(L: 0.17, C: min(k.y, 0.035), h: k.z).inSRGB
        return contrast(light) >= 3.2 || contrast(light) > contrast(dark) ? light : dark
    }
}

enum Format: String, CaseIterable, Codable {
    case hex, rgb, hsl, oklch, p3, swift
    var label: String { ["hex": "HEX", "rgb": "RGB", "hsl": "HSL", "oklch": "OKLCH", "p3": "P3", "swift": "SwiftUI"][rawValue]! }
}

struct Match {
    let delta: Double
    init(_ a: Pigment, _ b: Pigment) { delta = a.difference(b) }
    var percent: Int { Int((100 * exp(-delta / 35)).rounded()) }
    var verdict: String {
        switch delta {
        case ..<1.5: return "Same to the eye"
        case ..<4: return "Very close"
        case ..<10: return "Cousins"
        case ..<25: return "Related, but no match"
        default: return "Different colours"
        }
    }
}
