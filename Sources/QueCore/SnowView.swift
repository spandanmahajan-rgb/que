// Que
// Copyright (c) 2026 Spandan Mahajan. https://github.com/spandanmahajan-rgb/que
// Licensed under the PolyForm Noncommercial License 1.0.0 (see LICENSE). Commercial use is not permitted.

import AppKit

/// Winter: the badge fills with soft snow as images join Que (8 images = full), the count pressed into it in blue and
/// the dot's light glowing through. Plays once a day: from the day's first image until Que is first cleared that day
/// (`Que_winterSnowDay` holds that clear), and not at all after 31 December 2026. Drawn pixel by pixel (a lit height field) into one layer, only while the snow is moving.
public final class SnowView: NSView {
    public static let doneKey = "Que_winterSnowDay"   // 2.16.0's once-ever "Que_winterSnowDone" is ignored
    /// The snow season ends at midnight on 31 December 2026 (local time), whether or not it has played.
    public static var seasonEnds = DateComponents(calendar: Calendar(identifier: .gregorian), year: 2027, month: 1, day: 1).date!
    private static var isDone: Bool { (UserDefaults.standard.object(forKey: doneKey) as? Date).map { Calendar.current.isDateInToday($0) } == true || Date() >= seasonEnds }
    private static let fullAt: CGFloat = 8

    /// Where the count and the dot sit, in this view's coordinates (set by DeckHUDView on layout).
    var countFrame = NSRect.zero { didSet { if countFrame != oldValue { maskKey = "" } } }
    var dotCenter = NSPoint.zero { didSet { if dotCenter != oldValue { maskKey = "" } } }
    var glowColor = NSColor.green { didSet { render() } }
    var isDark = true { didSet { render() } }

    private let snowLayer = CALayer()
    private var level: CGFloat = 0, velocity: CGFloat = 0, target: CGFloat = 0, phase: CGFloat = 0
    private var count = 0
    private var hadSnow = false
    private var link: AnyObject?
    private weak var linkWindow: NSWindow?
    private var lastTick: CFTimeInterval = 0

    public override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(snowLayer)
        snowLayer.contentsGravity = .resize
        isHidden = true
        setAccessibilityElement(false)
    }
    public required init?(coder: NSCoder) { fatalError("not used") }

    public override func hitTest(_ point: NSPoint) -> NSView? { nil }

    public override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        snowLayer.frame = bounds
        CATransaction.commit()
        render()
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stopLink()
        if level != target { startLink() }
    }

    /// Called with Que's image count. Rises toward count/8; Que emptying after it held snow ends the season.
    public func setCount(_ n: Int) {
        count = n
        maskKey = ""
        if n > 0, !Self.isDone { hadSnow = true }
        if n == 0, hadSnow { UserDefaults.standard.set(Date(), forKey: Self.doneKey); hadSnow = false }
        guard !Self.isDone, n > 0 else {   // empty: the badge collapses anyway, so no need to watch it melt
            level = 0; velocity = 0; target = 0; stopLink(); isHidden = true
            return
        }
        target = min(1, CGFloat(n) / Self.fullAt)
        isHidden = false
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || window == nil {
            level = target; velocity = 0
        } else {
            startLink()
        }
        render()
    }

    /// Opening the preview from a full snow badge: the snow leaves the badge (the burst draws the crumbs) and comes
    /// back with `refill()` once the badge shows again. Returns false (nothing happens) unless the badge is full.
    public func takeBurst() -> Bool {
        guard !isHidden, target >= 1, level >= 0.999 else { return false }
        stopLink()
        level = 0; velocity = 0
        render()
        return true
    }

    /// The badge is back after the preview: the snow rises to where it was.
    public func refill() {
        guard !isHidden, level < target else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { level = target; render() } else { startLink() }
    }

    // MARK: - Motion (critically damped spring: no bounce; slower up than down)

    private func startLink() {
        guard link == nil, let window = window else { return }
        lastTick = CACurrentMediaTime()
        link = window.startFrameLink(target: self, selector: #selector(tick))
        linkWindow = window
    }

    private func stopLink() {
        linkWindow?.stopFrameLink(link)
        link = nil
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(0.05, now - lastTick))
        lastTick = now
        let w = 2 * .pi / (target < level ? 0.55 : 1.1)
        velocity += (w * w * (target - level) - 2 * w * velocity) * dt
        level += velocity * dt
        phase += abs(velocity) * dt * 4
        if abs(target - level) < 0.001, abs(velocity) < 0.002 { level = target; velocity = 0; stopLink() }
        render()
    }

    // MARK: - Drawing

    private struct Fields { var pw = 0, ph = 0, scale: CGFloat = 0; var clump = [Float](), fine = [Float](), crumb = [Float](), edge = [Float](), grain = [Float]() }
    private var fields = Fields()
    private var maskKey = ""
    private var deep = [Float](), wide = [Float](), glow = [Float]()
    private var hs = [Float](), hb = [Float](), ha = [Float](), px = [UInt8]()

    private func render() {
        guard !isHidden, let scale = window?.backingScaleFactor else { return }
        let pw = Int(ceil(bounds.width * scale)), ph = Int(ceil(bounds.height * scale))
        guard pw > 0, ph > 0 else { return }
        let n = pw * ph
        if fields.pw != pw || fields.ph != ph || fields.scale != scale { buildFields(pw, ph, scale); maskKey = "" }
        let key = "\(count)|\(countFrame)|\(dotCenter)|\(pw)x\(ph)"
        if key != maskKey { buildMask(pw, ph, scale); maskKey = key }
        if hs.count != n { hs = .init(repeating: 0, count: n); px = .init(repeating: 0, count: n * 4) }

        let s = Float(scale), W = Float(bounds.width), H = Float(bounds.height)
        let R = H / 2, cx = W / 2, cy = H / 2, half = max(0, cx - R)
        let ew: Float = 7.5, fw: Float = 6, lvl = Float(level), ph0 = Float(phase)
        var surf = [Float](repeating: 0, count: pw)
        for i in 0..<pw {
            let x = (Float(i) + 0.5) / s
            surf[i] = cy + R + 2 - lvl * (2 * R + 9) + (Self.fbm(x / 5.5, ph0) - 0.5) * 4.6 + (Self.vn(x / 2.2 + 3, ph0 * 1.4) - 0.5) * 0.9
        }

        // Height of the snow body: a pillow that rounds off at the badge's edges and at its own top, plus soft clumps.
        var alpha = [Float](repeating: 0, count: n)
        for j in 0..<ph {
            let y = (Float(j) + 0.5) / s
            for i in 0..<pw {
                let k = j * pw + i, x = (Float(i) + 0.5) / s
                let d = (max(abs(x - cx) - half, 0) * max(abs(x - cx) - half, 0) + (y - cy) * (y - cy)).squareRoot() - R
                let below = y - surf[i]
                guard d < 0, below > 0 else { hs[k] = 0; continue }
                let inward = max(0, -(d + fields.edge[k] * 1.2))
                let a = min(1, inward / ew), b = min(1, below / fw)
                var h = min(ew * (1 - (1 - a) * (1 - a)).squareRoot(), fw * (1 - (1 - b) * (1 - b)).squareRoot())
                h += ((fields.clump[k] - 0.5) * 3.0 + (fields.fine[k] - 0.5) * 0.18) * min(1, h / 2)
                let cover = min(1, below / 3)
                h -= 3.2 * deep[k] * cover
                h += 0.6 * max(0, wide[k] - deep[k]) * cover * (0.6 + fields.clump[k])
                hs[k] = h
                alpha[k] = min(1, -d * s) * min(1, below * s / 1.5)
            }
        }
        hb = Self.boxBlur(hs, pw, ph, r: max(1, Int((scale / 3).rounded())))
        ha = Self.boxBlur(hs, pw, ph, r: Int((scale * 1.67).rounded()))

        // Light from the top-left; cool blue in shadow; the count's hollow tinted deeper blue; the dot glowing through.
        let l: (Float, Float, Float) = { let v: (Float, Float, Float) = (-0.5, -0.68, 0.54); let m = (v.0 * v.0 + v.1 * v.1 + v.2 * v.2).squareRoot(); return (v.0 / m, v.1 / m, v.2 / m) }()
        let sh: (Float, Float, Float) = isDark ? (180, 196, 222) : (162, 182, 214)
        let wh: (Float, Float, Float) = (252, 253, 255), ink: (Float, Float, Float) = (78, 112, 182)
        let g = glowColor.usingColorSpace(.sRGB) ?? .green
        let gc = (Float(g.redComponent) * 255, Float(g.greenComponent) * 255, Float(g.blueComponent) * 255)
        for j in 0..<ph {
            let y = (Float(j) + 0.5) / s
            for i in 0..<pw {
                let k = j * pw + i, o = k * 4, A = alpha[k]
                guard A > 0 else { px[o] = 0; px[o + 1] = 0; px[o + 2] = 0; px[o + 3] = 0; continue }
                let hl = hb[i > 0 ? k - 1 : k], hr = hb[i < pw - 1 ? k + 1 : k], hu = hb[j > 0 ? k - pw : k], hd = hb[j < ph - 1 ? k + pw : k]
                var nx = -(hr - hl) * s / 2 * 0.75, ny = -(hd - hu) * s / 2 * 0.75, nz: Float = 1
                let nn = (nx * nx + ny * ny + nz * nz).squareRoot(); nx /= nn; ny /= nn; nz /= nn
                var w = min(1, max(0, (nx * l.0 + ny * l.1 + nz * l.2 + 0.45) / 1.3)); w = w * w * (3 - 2 * w)
                w *= 1 - min(1, max(0, (ha[k] - hb[k]) * 0.3)) * 0.45
                var r = sh.0 + (wh.0 - sh.0) * w, gr = sh.1 + (wh.1 - sh.1) * w, b = sh.2 + (wh.2 - sh.2) * w
                if deep[k] > 0 { let t = deep[k] * (0.5 + 0.25 * (1 - w)); r += (ink.0 - r) * t; gr += (ink.1 - gr) * t; b += (ink.2 - b) * t }
                let gl = glow[k] * min(1, (y - surf[i]) / 2.5) * 0.7 * 0.35
                r = r * (1 - gl) + gc.0 * gl; gr = gr * (1 - gl) + gc.1 * gl; b = b * (1 - gl) + gc.2 * gl
                let grain = 1 + fields.grain[k] * 0.018
                px[o] = UInt8(min(255, r * grain) * A); px[o + 1] = UInt8(min(255, gr * grain) * A)
                px[o + 2] = UInt8(min(255, b * grain) * A); px[o + 3] = UInt8(A * 255)
            }
        }
        guard let provider = CGDataProvider(data: Data(px) as CFData),
              let image = CGImage(width: pw, height: ph, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: pw * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        snowLayer.contents = image
        CATransaction.commit()
    }

    private func buildFields(_ pw: Int, _ ph: Int, _ scale: CGFloat) {
        var f = Fields(pw: pw, ph: ph, scale: scale)
        let n = pw * ph
        f.clump = .init(repeating: 0, count: n); f.fine = f.clump; f.crumb = f.clump; f.edge = f.clump; f.grain = f.clump
        let s = Float(scale)
        for j in 0..<ph {
            for i in 0..<pw {
                let x = (Float(i) + 0.5) / s, y = (Float(j) + 0.5) / s, k = j * pw + i
                let q = Self.fbm(x / 4, y / 4), r = Self.fbm(x / 4 + 5.2, y / 4 + 1.3)
                f.clump[k] = Self.fbm(x / 3.1 + 1.6 * q, y / 3.1 + 1.6 * r)
                f.fine[k] = Self.vn(x / 1.1 + 11, y / 1.1)
                f.crumb[k] = Self.vn(x / 0.6 + 40, y / 0.6 + 9)
                f.edge[k] = Self.fbm(x / 3.2 + 70, y / 3.2)
                f.grain[k] = Self.hash(i + 17, j + 31) - 0.5
            }
        }
        fields = f
    }

    /// The count pressed into the snow (a crisp mask with crumbly edges, plus a soft halo for the pushed-up rim) and
    /// the dot's glow.
    private func buildMask(_ pw: Int, _ ph: Int, _ scale: CGFloat) {
        let n = pw * ph
        var raw = [Float](repeating: 0, count: n)
        if count > 0, let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: pw,
                                           space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) {
            ctx.scaleBy(x: scale, y: scale)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            let text = "\(count)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .bold), .foregroundColor: NSColor.white]
            let size = text.size(withAttributes: attrs)
            text.draw(at: NSPoint(x: countFrame.midX - size.width / 2, y: countFrame.midY - size.height / 2), withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()
            if let data = ctx.data {
                let bytes = data.bindMemory(to: UInt8.self, capacity: n)
                for k in 0..<n { raw[k] = Float(bytes[k]) / 255 }
            }
        }
        deep = Self.boxBlur(raw, pw, ph, r: max(1, Int((scale * 0.3).rounded())))
        wide = Self.boxBlur(raw, pw, ph, r: Int((scale * 1.5).rounded()))
        for k in 0..<n { deep[k] = min(1, max(0, (deep[k] + (fields.crumb[k] - 0.5) * 0.45 - 0.25) / 0.5)) }
        glow = .init(repeating: 0, count: n)
        let s = Float(scale), dx = Float(dotCenter.x), dy = Float(bounds.height - dotCenter.y)
        for j in 0..<ph {
            for i in 0..<pw {
                let r = (((Float(i) + 0.5) / s - dx) * ((Float(i) + 0.5) / s - dx) + ((Float(j) + 0.5) / s - dy) * ((Float(j) + 0.5) / s - dy)).squareRoot()
                glow[j * pw + i] = exp(-max(0, r - 2.5) / 3)
            }
        }
    }

    // MARK: - Noise and blur

    static func hash(_ i: Int, _ j: Int) -> Float {
        var h = UInt32(truncatingIfNeeded: i &* 374761393 &+ j &* 668265263)
        h = (h ^ (h >> 13)) &* 1274126177
        return Float(Double(h ^ (h >> 16)) / 4294967295)
    }

    static func vn(_ x: Float, _ y: Float) -> Float {
        let xi = Int(x.rounded(.down)), yi = Int(y.rounded(.down))
        let xf = x - Float(xi), yf = y - Float(yi), u = xf * xf * (3 - 2 * xf), v = yf * yf * (3 - 2 * yf)
        let a = hash(xi, yi), b = hash(xi + 1, yi), c = hash(xi, yi + 1), d = hash(xi + 1, yi + 1)
        return a + (b - a) * u + (c - a) * v + (a - b - c + d) * u * v
    }

    static func fbm(_ x: Float, _ y: Float) -> Float {
        vn(x, y) * 0.6 + vn(x * 2.1 + 3, y * 2.1) * 0.3 + vn(x * 4.3 + 7, y * 4.3) * 0.1
    }

    /// Separable box blur (clamped edges).
    static func boxBlur(_ src: [Float], _ w: Int, _ h: Int, r: Int) -> [Float] {
        guard r > 0 else { return src }
        var tmp = src, dst = src
        let span = Float(2 * r + 1)
        for j in 0..<h {
            let row = j * w
            var sum: Float = 0
            for i in -r...r { sum += src[row + min(w - 1, max(0, i))] }
            for i in 0..<w {
                tmp[row + i] = sum / span
                sum += src[row + min(w - 1, i + r + 1)] - src[row + max(0, i - r)]
            }
        }
        for i in 0..<w {
            var sum: Float = 0
            for j in -r...r { sum += tmp[min(h - 1, max(0, j)) * w + i] }
            for j in 0..<h {
                dst[j * w + i] = sum / span
                sum += tmp[min(h - 1, j + r + 1) * w + i] - tmp[max(0, j - r) * w + i]
            }
        }
        return dst
    }
}

/// The burst when a full snow badge opens the preview: about 30 small lit snow crumbs and some powder fly a short way
/// out of the badge, spin, fall and fade in under a second. Drawn in a click-through overlay around the badge (the badge's
/// own window is only its size). Reduce Motion: no burst.
final class SnowBurst: NSObject {
    private struct Bit { let layer: CALayer; var x, y, vx, vy, rot, spin, age: CGFloat; let life, radius: CGFloat; let dust: Bool }
    private static var current: SnowBurst?
    private static let margin: CGFloat = 70
    private let panel: NSPanel
    private var bits: [Bit] = []
    private var link: AnyObject?
    private var lastTick = CACurrentMediaTime()

    static func play(around badge: NSRect, dark: Bool) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        current?.finish()
        let burst = SnowBurst(badge: badge, dark: dark)
        current = burst
        burst.link = burst.panel.startFrameLink(target: burst, selector: #selector(step))
    }

    private init(badge: NSRect, dark: Bool) {
        let frame = badge.insetBy(dx: -Self.margin, dy: -Self.margin)
        panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)   // above the opening preview, which would hide the crumbs
        panel.contentView?.wantsLayer = true
        guard let root = panel.contentView?.layer else { return }

        // Bits start anywhere inside the capsule (overlay coordinates, y up) and fly outward from its centre, a little upward.
        let w = badge.width, h = badge.height, r = h / 2, cx = Self.margin + w / 2, cy = Self.margin + h / 2
        func spot() -> (CGFloat, CGFloat) {
            for _ in 0..<40 {
                let x = CGFloat.random(in: -w / 2 + 2 ... w / 2 - 2), y = CGFloat.random(in: -r + 1 ... r - 1)
                if hypot(max(abs(x) - (w / 2 - r), 0), y) < r - 1 { return (cx + x, cy + y) }
            }
            return (cx, cy)
        }
        let sprites = Self.sprites(dark: dark)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for n in 0..<60 {
            let dust = n >= 32
            let (x, y) = spot()
            let angle = atan2(y - cy, x - cx) + CGFloat.random(in: dust ? -3.2...3.2 : -0.6...0.6)
            let speed = dust ? CGFloat.random(in: 15...48) : CGFloat.random(in: 24...72)
            let layer = CALayer()
            let radius = dust ? CGFloat.random(in: 0.15...0.3) : CGFloat.random(in: 0.9...2.0)
            if dust {
                layer.backgroundColor = (dark ? NSColor(red: 0.93, green: 0.95, blue: 0.98, alpha: 1) : NSColor(red: 0.80, green: 0.85, blue: 0.93, alpha: 1)).cgColor
            } else {
                layer.contents = sprites[n % sprites.count]
                layer.contentsScale = 2
            }
            layer.bounds = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
            layer.position = CGPoint(x: x, y: y)
            root.addSublayer(layer)
            bits.append(Bit(layer: layer, x: x, y: y, vx: cos(angle) * speed, vy: sin(angle) * speed + (dust ? 6 : CGFloat.random(in: 10...32)),
                            rot: .random(in: 0...(2 * .pi)), spin: dust ? 0 : .random(in: -8...8), age: 0,
                            life: dust ? .random(in: 0.35...0.65) : .random(in: 0.5...0.8), radius: radius, dust: dust))
        }
        CATransaction.commit()
        panel.orderFrontRegardless()
    }

    @objc private func step() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(0.05, now - lastTick))
        lastTick = now
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for i in bits.indices {
            var b = bits[i]
            b.age += dt
            let drag = pow(b.dust ? 0.08 : 0.25, dt)   // air slows the bits so the burst stays near the badge
            b.vx *= drag; b.vy *= drag
            b.vy -= (b.dust ? 25 : 140) * dt
            b.x += b.vx * dt; b.y += b.vy * dt
            b.rot += b.spin * dt
            let left = max(0, 1 - b.age / b.life)
            b.layer.position = CGPoint(x: b.x, y: b.y)
            b.layer.opacity = Float(min(1, left * 1.8) * (b.dust ? 0.6 : 0.9))
            b.layer.setAffineTransform(CGAffineTransform(rotationAngle: b.rot).scaledBy(x: 0.85 + 0.15 * left, y: 0.85 + 0.15 * left))
            bits[i] = b
        }
        CATransaction.commit()
        if bits.allSatisfy({ $0.age >= $0.life }) { finish() }
    }

    private func finish() {
        panel.stopFrameLink(link)
        link = nil
        panel.orderOut(nil)
        if Self.current === self { Self.current = nil }
    }

    // MARK: Crumb material

    private static var cache: [Bool: [CGImage]] = [:]

    /// 16 crumb pictures, drawn once: a few merged lumps with rough, pitted edges, lit like the badge's snow (bright to
    /// the top-left, cool blue underneath), slightly see-through at the rim and with fine grain.
    private static func sprites(dark: Bool) -> [CGImage] {
        if let done = cache[dark] { return done }
        let size = 40, n2 = size * size
        let shade: (Float, Float, Float) = dark ? (168, 186, 218) : (146, 168, 204)
        let lit: (Float, Float, Float) = (253, 254, 255)
        let l: (Float, Float, Float) = (-0.48, 0.62, 0.62)   // from the top-left; ny below is flipped to point up
        var images: [CGImage] = []
        for n in 0..<16 {
            let lumps = (0..<(3 + Int(SnowView.hash(n, 1) * 4))).map { m in
                (x: (SnowView.hash(n, m + 2) - 0.5) * 0.6, y: (SnowView.hash(n, m + 9) - 0.5) * 0.55, r: 0.22 + SnowView.hash(n, m + 20) * 0.28)
            }
            var height = [Float](repeating: 0, count: n2)
            for j in 0..<size {
                for i in 0..<size {
                    let u = (Float(i) + 0.5) / Float(size) * 2 - 1, v = (Float(j) + 0.5) / Float(size) * 2 - 1
                    var h: Float = 0
                    for lump in lumps {
                        let d = 1 - ((u - lump.x) * (u - lump.x) + (v - lump.y) * (v - lump.y)) / (lump.r * lump.r)
                        if d > 0 { h = max(h, d.squareRoot() * lump.r) }
                    }
                    guard h > 0 else { continue }
                    let rough = (SnowView.vn(u * 5 + Float(n) * 7, v * 5) - 0.5) * 0.14 + (SnowView.vn(u * 12 + Float(n) * 3, v * 12 + 5) - 0.5) * 0.08
                    let pits = (SnowView.vn(u * 22 + Float(n), v * 22) - 0.5) * 0.03
                    height[j * size + i] = h + (rough + pits) * min(1, h * 6)
                }
            }
            var px = [UInt8](repeating: 0, count: n2 * 4)
            for j in 0..<size {
                for i in 0..<size {
                    let k = j * size + i, h = height[k]
                    guard h > 0.01 else { continue }
                    let hl = i > 0 ? height[k - 1] : 0, hr = i < size - 1 ? height[k + 1] : 0
                    let hu = j > 0 ? height[k - size] : 0, hd = j < size - 1 ? height[k + size] : 0
                    var nx = -(hr - hl) * Float(size) / 4, ny = (hd - hu) * Float(size) / 4, nz: Float = 1
                    let nn = (nx * nx + ny * ny + nz * nz).squareRoot(); nx /= nn; ny /= nn; nz /= nn
                    let ln = (l.0 * l.0 + l.1 * l.1 + l.2 * l.2).squareRoot()
                    var w = min(1, max(0, ((nx * l.0 + ny * l.1 + nz * l.2) / ln + 0.35) / 1.25)); w = w * w * (3 - 2 * w)
                    w *= 0.82 + 0.18 * min(1, h * 5)                      // creases between lumps sit in shadow
                    let grain = 1 + (SnowView.hash(i + n * 91, j) - 0.5) * 0.1
                    let a = min(1, (h - 0.01) * 12) * (0.8 + 0.2 * min(1, h * 4))   // the rim is a little see-through
                    let o = k * 4
                    px[o] = UInt8(min(255, (shade.0 + (lit.0 - shade.0) * w) * grain) * a)
                    px[o + 1] = UInt8(min(255, (shade.1 + (lit.1 - shade.1) * w) * grain) * a)
                    px[o + 2] = UInt8(min(255, (shade.2 + (lit.2 - shade.2) * w) * grain) * a)
                    px[o + 3] = UInt8(a * 255)
                }
            }
            if let provider = CGDataProvider(data: Data(px) as CFData),
               let image = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
                                   space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                   provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) {
                images.append(image)
            }
        }
        cache[dark] = images
        return images
    }
}
