import AppKit
import Metal
import QuartzCore
import simd

struct Uniforms {
    var view = SIMD4<Float>(), notch = SIMD4<Float>(), lamp = SIMD4<Float>(), lampOld = SIMD4<Float>()
    var bg = SIMD4<Float>(), ink = SIMD4<Float>(), other = SIMD4<Float>(), misc = SIMD4<Float>()
}

/// Everything the picture depends on, eased over time.
struct Scene {
    var lamp: Lamp = .glow, lampOld: Lamp = .black, lampChanged = -10.0
    var measuring = false
    var under: Pigment?, pour: Pigment?, pourStart = 0.0
    var other: Pigment?, split = 0.0, splitGoal = 0.0
    var presence = 0.0, presenceGoal = 0.0, hold = 0.0, holdGoal = 0.0, dim = 0.0, dimGoal = 0.0, glow = 0.0, glowGoal = 1.0
    var seed = 1.0

    mutating func set(lamp l: Lamp, measuring m: Bool, at t: Double) {
        guard l != lamp || m != measuring else { return }
        lampOld = measuring ? lamp : .black; lamp = l; measuring = m; lampChanged = t
    }
    mutating func pour(_ p: Pigment, at t: Double) {
        if let q = pour { under = q }
        pour = p; pourStart = t; seed = Double.random(in: 1...60); split = 0; splitGoal = 0
    }
    mutating func step(_ dt: Double, _ t: Double) {
        func go(_ x: inout Double, _ g: Double, _ rate: Double) { x += (g - x) * (1 - exp(-dt * rate)) }
        go(&presence, presenceGoal, 7); go(&hold, holdGoal, 14); go(&dim, dimGoal, 9); go(&split, splitGoal, 5)
        go(&glow, lamp == .blink ? 0 : glowGoal, lamp == .blink ? 60 : 24)
        if let p = pour, t - pourStart > 6.9 { under = p; pour = nil }
    }
    func uniforms(size: CGSize, t: Double, headroom: Double, notch: CGSize) -> Uniforms {
        func f(_ p: Pigment?, _ w: Double) -> SIMD4<Float> { p.map { SIMD4(Float($0.r), Float($0.g), Float($0.b), Float(w)) } ?? .zero }
        func l(_ x: Lamp, _ w: Double) -> SIMD4<Float> { SIMD4(Float(x.rgb.x), Float(x.rgb.y), Float(x.rgb.z), Float(w)) }
        var u = Uniforms()
        u.view = SIMD4(Float(size.width), Float(size.height), Float(t.truncatingRemainder(dividingBy: 3600)), Float(headroom))
        u.notch = SIMD4(Float(notch.width), Float(notch.height), Float(presence), Float(hold))
        u.lamp = l(measuring ? lamp : .glow, min(max((t - lampChanged) / 0.09, 0), 1))
        u.lampOld = l(lampOld, measuring ? 1 : 0)
        u.bg = f(under, 1)
        u.ink = pour == nil ? SIMD4(0, 0, 0, -1) : f(pour, t - pourStart)
        u.other = f(other, other == nil ? 0 : split)
        u.misc = SIMD4(Float(seed), Float(dim), Float(glow), Float(size.width / size.height))
        return u
    }
}

final class Renderer {
    let device: MTLDevice, queue: MTLCommandQueue, pipeline: MTLRenderPipelineState

    init() throws {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { throw NSError(domain: "Soak", code: 1, userInfo: [NSLocalizedDescriptionKey: "Metal is not available"]) }
        device = d; queue = q
        let lib = try d.makeLibrary(source: shaderSource, options: nil), p = MTLRenderPipelineDescriptor()
        p.vertexFunction = lib.makeFunction(name: "vmain"); p.fragmentFunction = lib.makeFunction(name: "fmain")
        p.colorAttachments[0].pixelFormat = .rgba16Float
        pipeline = try d.makeRenderPipelineState(descriptor: p)
    }

    func encode(_ u: Uniforms, to tex: MTLTexture, _ b: MTLCommandBuffer) {
        let p = MTLRenderPassDescriptor(); var u = u
        p.colorAttachments[0].texture = tex; p.colorAttachments[0].loadAction = .dontCare; p.colorAttachments[0].storeAction = .store
        guard let e = b.makeRenderCommandEncoder(descriptor: p) else { return }
        e.setRenderPipelineState(pipeline)
        e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
    }

    /// Draws one frame into an ordinary image. Brighter-than-white light is rolled off so it stays visible.
    func image(_ u: Uniforms, width: Int, height: Int) -> (CGImage, Double)? {
        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false)
        td.usage = [.renderTarget]; td.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: td), let b = queue.makeCommandBuffer() else { return nil }
        encode(u, to: tex, b); b.commit(); b.waitUntilCompleted()
        let ms = (b.gpuEndTime - b.gpuStartTime) * 1000
        var half = [Float16](repeating: 0, count: width * height * 4)
        tex.getBytes(&half, bytesPerRow: width * 8, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        var out = [UInt8](repeating: 255, count: width * height * 4)
        for i in 0..<(width * height) {
            for c in 0..<3 {
                let x = Double(half[i * 4 + c]), y = x < 0.85 ? x : 0.85 + 0.15 * (1 - exp(-(x - 0.85) / 0.6))
                out[i * 4 + c] = UInt8(max(0, min(255, Pigment.encode(y) * 255)))
            }
        }
        let cs = CGColorSpace(name: CGColorSpace.displayP3)!
        guard let pr = CGDataProvider(data: Data(out) as CFData),
              let img = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: cs, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: pr, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return (img, ms)
    }
}

/// The full-screen Metal surface, allowed to go brighter than white where the display can.
final class StageView: NSView {
    let metal = CAMetalLayer(), renderer: Renderer
    var frameCallback: ((Double) -> Uniforms?)?
    private var link: CADisplayLink?
    /// Share of the panel's real pixels that get drawn. Text is separate and always sharp.
    var quality = 0.75
    private(set) var frames = 0

    init(frame: NSRect, renderer: Renderer) {
        self.renderer = renderer; super.init(frame: frame)
        metal.device = renderer.device; metal.pixelFormat = .rgba16Float; metal.wantsExtendedDynamicRangeContent = true
        metal.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3); metal.framebufferOnly = true
        layer = metal; wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidMoveToWindow() {
        guard let w = window else { link?.invalidate(); link = nil; return }
        let s = w.backingScaleFactor * quality
        metal.contentsScale = s; metal.drawableSize = CGSize(width: bounds.width * s, height: bounds.height * s)
        link = displayLink(target: self, selector: #selector(tick)); link?.add(to: .main, forMode: .common)
    }
    @objc private func tick() {
        guard let u = frameCallback?(now()), let d = metal.nextDrawable(), let b = renderer.queue.makeCommandBuffer() else { return }
        renderer.encode(u, to: d.texture, b); b.present(d); b.commit(); frames += 1
    }
}
