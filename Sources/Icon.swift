import AppKit
import SwiftUI

/// `Soak --icon FILE.png`: draws the app icon with the same liquid the app uses.
enum Icon {
    @MainActor static func write(_ path: String) -> Int32 {
        guard let r = try? Renderer() else { return 1 }
        var s = Scene(); s.glow = 1; s.pour = Pigment(hex: "#FF6A2B"); s.seed = 21
        guard let (img, _) = r.image(s.uniforms(size: CGSize(width: 1648, height: 1648), t: 0.86, headroom: 4, notch: CGSize(width: 0.15, height: 0.045)), width: 1648, height: 1648) else { return 1 }
        let v = ZStack {
            Image(decorative: img, scale: 2).resizable().frame(width: 824, height: 824)
            VStack { UnevenRoundedRectangle(bottomLeadingRadius: 26, bottomTrailingRadius: 26).fill(.black).frame(width: 250, height: 62); Spacer() }.frame(height: 824)
        }
        .clipShape(RoundedRectangle(cornerRadius: 185, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 185, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 3))
        .frame(width: 1024, height: 1024)
        guard let c = ImageRenderer(content: v).cgImage, let d = NSBitmapImageRep(cgImage: c).representation(using: .png, properties: [:]) else { return 1 }
        do { try d.write(to: URL(fileURLWithPath: path)); return 0 } catch { return 1 }
    }
}
