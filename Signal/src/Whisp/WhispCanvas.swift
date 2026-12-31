// SPDX-License-Identifier: AGPL-3.0-only
import UIKit

import SignalServiceKit

struct WhispPalette {
    let name: String
    let light, body, shade, rim, orb, sky, dust: UIColor
    init(_ name: String, _ values: [Int]) {
        self.name = name
        let c: [UIColor] = values.map { UIColor(red: CGFloat($0 >> 16) / 255, green: CGFloat(($0 >> 8) & 255) / 255,
                                     blue: CGFloat($0 & 255) / 255, alpha: 1) }
        (light, body, shade, rim, orb, sky, dust) = (c[0], c[1], c[2], c[3], c[4], c[5], c[6])
    }

    static let all = [
        Self("Whispello Pink", [0xffbadb,0xfa4289,0x982980,0xf87bb7,0xff8dc4,0xe155a6,0xffcbd5]),
        Self("Lavender", [0xeadcff,0xb18cf9,0x693baf,0xdfabff,0xffc8fe,0xa06eec,0xffe6ff]),
        Self("Ocean", [0xaaeeff,0x4099ef,0x2341ae,0x67d7f9,0x77fbfa,0x429ee3,0xaafcff]),
        Self("Mint", [0xc4ffe4,0x4bd5b3,0x147581,0x87f3bd,0xcdffac,0x39b9a5,0xd6fffe]),
        Self("Sunset", [0xffe2ac,0xff8264,0xbb3369,0xff93a6,0xffb74b,0xe95362,0xffe7cb]),
        Self("Amber", [0xfff6c3,0xf9b938,0xb85a21,0xffd879,0xffed90,0xe6a139,0xffecbd]),
        Self("Arctic", [0xf2ffff,0x97d8ed,0x516eae,0xcadfff,0xedfbff,0x65badd,0xf3ffff]),
        Self("Midnight", [0xaaa9ff,0x6665cf,0x302062,0x7d8ffd,0xbcbfff,0x6554bf,0xebdfff]),
        Self("Aurora", [0xcafffb,0x51d3ce,0x7142c4,0x8effc8,0xfcaeff,0x8d75ff,0xb7fff2]),
        Self("Rose Quartz", [0xffedef,0xf9afbf,0xba668d,0xffcaca,0xffe2de,0xe198ba,0xfff4df])
    ]
    static func get(_ i: Int) -> Self { all[all.indices.contains(i) ? i : 0] }
}

struct WhispPose: Equatable {
    var style = WhispStyle()
    var form = 0
    var rest = WhispMotion.idle
    var reward: Int?
    var effects = 0.7
    var haptic = true
    init() {}
    init(_ badge: WhispBadge) {
        style = badge.style
        form = badge.form
        rest = WhispModel.rest(since: badge.lastMutual, at: Date())
    }
    init(_ model: WhispModel) {
        style = model.style
        form = model.form
        rest = model.rest(at: Date())
        reward = model.preferences.notices ? model.level : nil
        effects = model.preferences.intensity
        haptic = model.preferences.haptic
    }
}

struct WhispCue: Equatable {
    let id = UUID()
    var motions: [WhispMotion] = []
    var replay = false
}

@MainActor
private final class WhispDriver: NSObject {
    weak var canvas: WhispCanvas?
    @objc func frame(_ link: CADisplayLink) { canvas?.frameTick(at: link.targetTimestamp) }
}

final class WhispCanvas: UIView {
    private var pose = WhispPose()
    private var previous = WhispStyle()
    private var transition = -100.0
    private var machine = WhispStateMachine()
    private var cueID: UUID?
    private var clock: CADisplayLink?
    private var scrollObservation: NSKeyValueObservation?
    private var isOnScreen: Bool {
        guard let window else { return false }
        return convert(bounds, to: window).intersects(window.bounds)
    }
    private var last = CACurrentMediaTime()
    private var t = 0.0
    private var nextBlink = Double.random(in: 2...5)
    private var nextLook = 4.0
    private var gaze = 0.0
    private var target = 0.0
    private var touchX = 0.0
    private var touchedAt = 0.0
    private var sleep = 0.0
    private var initialized = false
    private var nextMood = 10.0
    private var low = ProcessInfo.processInfo.isLowPowerModeEnabled
    private var reduced = UIAccessibility.isReduceMotionEnabled
    private var stage: WhispStage?
    private var exitTime: Double?
    var preview = false
    var onState: ((WhispMotion) -> Void)?
    private var settleUntil = 0.0
    private var displayed: WhispMotion?
    private func renderStage() {
        guard !micro, window != nil, active else { return }
        if stage == nil, pose.rest != .hidden, !isHidden {
            stage = WhispStage(compact: compact)
            if let renderer = stage?.view { addSubview(renderer) }
        }
        guard let stage else { return }
        let side = min(bounds.width, bounds.height)
        let targetFrame = CGRect(x: bounds.midX-side/2, y: bounds.midY-side/2, width: side, height: side)
        if stage.view.frame != targetFrame { stage.view.frame = targetFrame }
        let motion = exitTime == nil ? machine.current : WhispMotion.hidden
        if motion != displayed {
            settleUntil = t + 0.4
            displayed = motion
            accessibilityValue = motion.title
            onState?(motion)
        }
        let hidden = pose.rest == .hidden || (exitTime.map { t-$0 >= 1.4 } ?? false)
        if stage.view.isHidden != hidden { stage.view.isHidden = hidden }
        if !stage.view.isHidden {
            stage.update(pose, motion: motion, since: exitTime ?? machine.start, time: t, reduced: reduced, compact: compact, touch: touchX)
        }
    }
    var micro = false
    var compact = false
    var openDetail: (() -> Void)?
    var active = true { didSet { if oldValue != active { refresh() } } }
    private static let space = CGColorSpaceCreateDeviceRGB()
    private static let gradients = NSCache<NSString, CGGradient>()
    private static let still = NSCache<NSString, UIBezierPath>()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "Whisp"
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap(_:))))
        for name in [UIApplication.didBecomeActiveNotification, UIApplication.willResignActiveNotification,
                     UIApplication.didEnterBackgroundNotification, UIAccessibility.reduceMotionStatusDidChangeNotification,
                     Notification.Name.NSProcessInfoPowerStateDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(environment(_:)), name: name, object: nil)
        }
    }
    required init?(coder: NSCoder) { nil }
    deinit { clock?.invalidate() }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        scrollObservation = nil
        if !micro && !compact && window != nil {
            var ancestor = superview
            while let node = ancestor {
                if let scroll = node as? UIScrollView {
                    scrollObservation = scroll.observe(\.contentOffset) { [weak self] _, _ in
                        guard let self else { return }
                        if self.clock == nil && self.isOnScreen { self.refresh() }
                        else if !self.isOnScreen { self.stop() }
                    }
                    break
                }
                ancestor = node.superview
            }
        }
        renderStage()
        refresh()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        renderStage()
        if !micro && clock == nil && isOnScreen { refresh() }
        setNeedsDisplay()
    }
    @objc private func environment(_ note: Notification) {
        if note.name == UIApplication.willResignActiveNotification || note.name == UIApplication.didEnterBackgroundNotification {
            stop()
        } else { refresh() }
    }

    func stop() { clock?.invalidate(); clock = nil }
    private func refresh() {
        low = ProcessInfo.processInfo.isLowPowerModeEnabled
        reduced = UIAccessibility.isReduceMotionEnabled
        guard window != nil, active, !micro, pose.rest != .hidden, !isHidden,
              UIApplication.shared.applicationState == .active,
              (!compact && !reduced) || machine.current.duration > 0 || t - transition < 1 || t < settleUntil else { stop(); return }
        if clock == nil {
            let driver = WhispDriver()
            driver.canvas = self
            let link = CADisplayLink(target: driver, selector: #selector(WhispDriver.frame(_:)))
            last = CACurrentMediaTime()
            link.add(to: .main, forMode: .common)
            clock = link
        }
        let fps: Float = reduced ? 20 : (low ? 30 : 60)
        clock?.preferredFrameRateRange = CAFrameRateRange(minimum: min(30, fps), maximum: fps, preferred: fps)
    }

    func configure(_ value: WhispPose, _ cue: WhispCue) {
        let changed = pose != value || !initialized
        if initialized && pose.style != value.style {
            previous = pose.style
            transition = t
        }
        pose = value
        if !initialized { sleep = depth(value.rest) }
        initialized = true
        if cue.id != cueID {
            exitTime = preview && cue.motions.contains(.hidden) ? t : nil
        }
        if cue.id != cueID && cue.replay { machine = WhispStateMachine(); sleep = depth(value.rest) }
        machine.rest(value.rest, at: t)
        if cue.id != cueID {
            cueID = cue.id
            for motion in cue.motions { machine.play(motion, at: t) }
        }
        if changed {
            accessibilityLabel = pose.style.name
            accessibilityValue = pose.rest.title
        }
        renderStage()
        setNeedsDisplay()
        refresh()
    }

    @objc private func tap(_ gesture: UITapGestureRecognizer) {
        touchX = Double(gesture.location(in: self).x / max(1, bounds.width)) * 2 - 1
        _ = accessibilityActivate()
    }
    override func accessibilityActivate() -> Bool {
        if compact { openDetail?(); return true }
        guard !compact, !micro, machine.current.duration == 0 else { return false }
        exitTime = nil
        touchedAt = t
        machine.play(.touched, at: t)
        if pose.haptic { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
        refresh()
        return true
    }
    private func depth(_ m: WhispMotion) -> Double {
        switch m { case .sleepy: return 0.52; case .sleeping: return 0.86; case .deepSleep: return 1; default: return 0 }
    }
    fileprivate func frameTick(at now: CFTimeInterval) {
        let dt = min(0.08, now - last)
        last = now
        if isHidden || !isOnScreen { stop(); return }
        t += dt
        machine.tick(t)
        if stage == nil && t > nextBlink + 0.22 { nextBlink = t + .random(in: 2.6...7.3) }
        if stage == nil && t > nextLook {
            nextLook = t + .random(in: 3...8)
            target = .random(in: -1...1)
        }
        if !preview && !compact && !reduced && machine.base == .idle && t > nextMood {
            nextMood = t + .random(in: 9...23)
            if t - touchedAt > 40 { machine.rest(.relaxed, at: t) }
            else { machine.play(Bool.random() ? .curious : .happy, at: t) }
        }
        if !preview && machine.base == .relaxed && t - touchedAt < 1 { machine.rest(.idle, at: t) }
        renderStage()
        if stage == nil {
            gaze += (target - gaze) * min(1, dt * 5)
            sleep += (depth(machine.base) - sleep) * min(1, dt * 3)
            setNeedsDisplay()
        }
        if let exitTime, t - exitTime >= 1.4 { stop(); return }
        if (compact || reduced) && machine.current.duration == 0 && t - transition >= 1 && t >= settleUntil { stop() }
    }

    // 200-unit coordinates shared with Brand/Whisp.svg. Only the cubic
    // control points at the two shoulders and the waist move.
    private func silhouette(_ l: Double, _ r: Double, _ waist: Double) -> UIBezierPath {
        let key = "\(waist)" as NSString
        if micro, let path = Self.still.object(forKey: key) { return path }
        let path = UIBezierPath()
        path.move(to: CGPoint(x: 100, y: 75))
        func curve(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ x: Double, _ y: Double) {
            path.addCurve(to: .init(x: x, y: y), controlPoint1: .init(x: a, y: b), controlPoint2: .init(x: c, y: d))
        }
        curve(66,75,69,37+l,37,41+l)
        curve(5,45+l,26,98,39,129)
        curve(53,166,83,164,100,144-waist)
        curve(117,164,147,166,161,129)
        curve(174,98,195,45+r,163,41+r)
        curve(131,37+r,134,75,100,75)
        path.close()
        if micro { Self.still.setObject(path, forKey: key) }
        return path
    }

    override func draw(_ rect: CGRect) {
        guard stage == nil else { return }
        guard let g = UIGraphicsGetCurrentContext(), pose.rest != .hidden else { return }
        let scale = min(bounds.width, bounds.height) / 200
        g.translateBy(x: bounds.midX - 100 * scale, y: bounds.midY - 100 * scale)
        g.scaleBy(x: scale, y: scale)
        let m = machine.current
        let moving = !(micro || reduced)
        let age = t - machine.start
        let u = min(1, age / max(0.001, m.duration))
        func smooth(_ x: Double) -> Double {
            let v = min(1, max(0, x))
            return v * v * (3 - 2 * v)
        }
        let pulse = sin(.pi * u)
        let a = moving ? pulse * pulse : 0
        let phase = moving ? t : 0
        let full = !micro && !compact
        let fx = full ? pose.effects * (low ? 0.35 : 1) : 0
        let birth = m == .birth && moving
        let grow = birth ? smooth((u - 0.22) / 0.45) : 1
        let d = m == .awakening && moving ? 1 - smooth(u * 1.8) : sleep
        let calm = m == .relaxed ? 0.32 : d
        let joy = [.happy, .connected, .celebration, .greeting, .levelUp, .awakening, .touched].contains(m) ? a : 0
        let energy = [.connected, .evolution, .levelUp, .celebration, .awakening].contains(m)
        let spring = a * sin(2 * Double.pi * (u - 0.12))
        let jump = joy * (m == .happy ? abs(sin(2 * .pi * u)) : smooth((u - 0.26) * 5))
        let bob = moving ? (1 - calm) * 4 * sin(phase * 1.79) : 0
        let lift = bob + 14 * jump + (m == .connected ? 5 * a : 0)
        let direction = m == .touched ? touchX : (m == .curious ? 1.0 : 0)
        let lean = (1 - d) * 0.034 * sin(phase * 1.1) + direction * 0.16 * a
        let breath = sin(phase * 1.27) * (0.015 + calm * 0.015)
        var squash = breath - 0.13 * d
        switch m {
        case .touched: squash -= (0.14 + 0.04 * sin(touchedAt)) * spring
        case .messageReaction: squash += 0.055 * spring
        case .levelUp, .evolution: squash -= 0.19 * spring
        default: squash -= 0.1 * spring
        }
        let stage = max(0, Double(pose.form) - (m == .evolution && moving ? 1 - smooth(u * 1.8) : 0))
        let fold = 28 * (1 - grow) + 15 * d - stage
        var left = fold + sin(phase * 1.9) * 4 * (1 - d)
        let right = fold + sin(phase * 1.53 + 0.8) * 4 * (1 - d)
        if m == .greeting { left -= a * (10 + 10 * sin(u * 22)) }
        if m == .curious || m == .awakening { left -= 18 * a }
        let orbX = 103 + sin(phase * 1.32) * (1 - d) * 6 - direction * 14 * a
        let orbY = 39 + 15 * d + 60 * (1 - grow) - lift * 0.65 + sin(phase * 2.15) * 3 * (1 - d) + spring * 6
        func ellipse(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: UIColor) {
            color.setFill()
            g.fillEllipse(in: CGRect(x: x-w, y: y-h, width: w*2, height: h*2))
        }
        let ink = UIColor(red: 0.18, green: 0.065, blue: 0.21, alpha: 1)
        func material(_ style: WhispStyle, _ opacity: Double) {
            let p = WhispPalette.get(style.color)
            let shade = style.blend < 0 ? p.shade : WhispPalette.get(style.blend).shade
            let orb = style.orb < 0 ? p.orb : WhispPalette.get(style.orb).orb
            func gradient(_ suffix: String, _ colors: [UIColor], _ stops: [CGFloat]) -> CGGradient {
                let key = "\(style.color)/\(style.blend)/\(style.orb)/\(suffix)" as NSString
                if let cached = Self.gradients.object(forKey: key) { return cached }
                let grad = CGGradient(colorsSpace: Self.space, colors: colors.map(\.cgColor) as CFArray, locations: stops)!
                Self.gradients.countLimit = 128
                Self.gradients.setObject(grad, forKey: key)
                return grad
            }
            func glow(_ x: Double, _ y: Double, _ radius: Double, _ alpha: Double) {
                guard alpha > 0 else { return }
                g.saveGState()
                g.setAlpha(alpha)
                let c = CGPoint(x: x, y: y)
                g.drawRadialGradient(gradient("sky", [p.sky, p.sky.withAlphaComponent(0)], [0,1]),
                                     startCenter: c, startRadius: 0, endCenter: c, endRadius: radius, options: [])
                g.restoreGState()
            }
            g.saveGState()
            g.setAlpha(opacity)
            if opacity < 1 { g.beginTransparencyLayer(auxiliaryInfo: nil) }
            if fx > 0 && style.atmosphere > 0 {
                let light = (1 - d * 0.72) * fx
                glow(100 + 5 * sin(phase), 98, 98, (0.24 + 0.08 * sin(phase * 0.8) + pulse * 0.25) * light)
                if style.atmosphere > 1 && !low {
                    for i in 0..<5 {
                        let k = Double(i)
                        let angle = k * 2.4 + phase * (0.12 + k * 0.03) * (1 - d)
                        ellipse(100 + 88 * cos(angle), 98 + 77 * sin(angle), 1+k/5, 1+k/5, p.dust.withAlphaComponent(light * 0.84))
                    }
                    g.saveGState()
                    g.move(to: .init(x: 0, y: 93))
                    g.addCurve(to: .init(x: 200, y: 112), control1: .init(x: 60, y: 35 + 18 * sin(phase)), control2: .init(x: 130, y: 160))
                    g.setLineWidth(1.4)
                    g.replacePathWithStrokedPath()
                    g.clip()
                    g.setAlpha(0.45 * light)
                    g.drawLinearGradient(gradient("wave", [p.rim.withAlphaComponent(0), p.light, p.rim.withAlphaComponent(0)], [0,0.5,1]),
                                         start: .init(x: 0,y: 0), end: .init(x: 200,y: 0), options: [])
                    g.restoreGState()
                }
                if energy && moving {
                    let wave = smooth((u - 0.25) * 1.5)
                    let radius = 90 * wave
                    p.rim.withAlphaComponent((1 - wave) * wave * light).setStroke()
                    g.setLineWidth(2)
                    g.strokeEllipse(in: .init(x: 100-radius, y: 96-radius, width: radius*2, height: radius*2))
                }
                g.saveGState()
                g.translateBy(x: 100 + lean * 24, y: 173)
                g.scaleBy(x: 1, y: 0.14)
                glow(0, 0, 65 - lift, 0.3 * grow * fx)
                g.restoreGState()
            }
            if grow > 0 {
                g.saveGState()
                g.translateBy(x: 100, y: 100-lift)
                g.rotate(by: lean)
                g.scaleBy(x: grow * (1 - squash * 0.55 - d * 0.12), y: grow * (1 + squash))
                g.translateBy(x: -100, y: -100)
                let path = silhouette(left, right, stage * 1.5)
                g.saveGState()
                path.addClip()
                g.drawLinearGradient(gradient("body", [p.light,p.body,shade,p.rim], [0,0.46,0.86,1]),
                                     start: .init(x: 88,y: 36), end: .init(x: 110,y: 160), options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
                if !micro {
                    glow(95, 120, 70, 0.35 + pulse * 0.25)
                    for side in [-1.0, 1.0] {
                        let y = side < 0 ? left : right
                        ellipse(100 + 60 * side, 52+y, 9 + 2 * sin(phase), 4, UIColor.white.withAlphaComponent(0.46))
                        ellipse(100 + 39 * side, 117, 9+joy*2, 4, p.light.withAlphaComponent(0.54+joy*0.35))
                        if stage > 0 { ellipse(100 + 48 * side, 64+y, 2, 2, p.dust.withAlphaComponent(min(1,stage))) }
                    }
                }
                g.restoreGState()
                UIColor.black.setStroke()
                path.lineWidth = micro ? 5 : 1.65
                path.stroke()
                // Match the seasonal silhouette in the micro badge and non-SceneKit fallback.
                g.saveGState()
                g.translateBy(x: 100, y: 76)
                g.scaleBy(x: 0.92, y: 0.78)
                let hat = UIBezierPath()
                hat.move(to: CGPoint(x: -20, y: 0))
                hat.addCurve(to: CGPoint(x: -30, y: -15), controlPoint1: CGPoint(x: -19, y: -16),
                             controlPoint2: CGPoint(x: -20, y: -21))
                hat.addCurve(to: CGPoint(x: 19, y: 1), controlPoint1: CGPoint(x: -24, y: -43),
                             controlPoint2: CGPoint(x: 10, y: -33))
                hat.close()
                UIColor(red: 0.89, green: 0.055, blue: 0.15, alpha: 1).setFill()
                hat.fill()
                ellipse(-30, -15, 7, 7, .white)
                ellipse(0, 0, 23, 6, .white)
                g.restoreGState()
                ellipse(40, 42 + left, 16, 5, .white)
                ellipse(50, 45 + left, 9, 4, .white)
                ellipse(160, 42 + right, 16, 5, .white)
                ellipse(150, 45 + right, 9, 4, .white)
                let blinkAt = (m == .messageReaction || m == .greeting) ? machine.start + 0.09 : nextBlink
                let blink = moving ? max(0, 1 - abs(t - blinkAt - 0.1) * 10) : 0
                let shut = max(blink, max(calm * 1.28, birth ? 1 - smooth((u - 0.58) * 8) : 0))
                let look = 3 * gaze + direction * a * 6 + (birth ? a * 6 * sin(u * 23) : 0)
                for side in [-1.0, 1.0] {
                    let x = 100 + 23 * side + look
                    let y = 104 + side * lean * 6
                    let h = max(1.6, (micro ? 12 : 9) * (1 - max(shut, joy)))
                    let w: Double = (micro ? 9.0 : 6.0) + (m == .curious ? 2*a : 0)
                    ellipse(x,y,w,h,ink)
                    if full && h > 3 { ellipse(x-1.7, y-h*0.33, 1.9, 1.9, UIColor.white.withAlphaComponent(min(1,(h-3)/3))) }
                    if joy > 0.5 {
                        ink.setStroke()
                        g.setLineWidth(3)
                        g.move(to: .init(x:x-w,y:y))
                        g.addQuadCurve(to: .init(x:x+w,y:y), control: .init(x:x,y:y-10*(joy-0.5)))
                        g.strokePath()
                    }
                }
                ink.setStroke()
                g.setLineCap(.round)
                g.setLineWidth(micro ? 5 : 3)
                let smile = 7 + joy * 4 + sin(phase) * 0.6
                g.move(to: .init(x: 100-smile,y:116))
                g.addQuadCurve(to: .init(x: 100+smile,y:116), control: .init(x:100,y:124+joy*5))
                g.strokePath()
                if m == .sleepy { ellipse(100,120,4,2+4*max(0,sin(phase)),ink) }
                g.restoreGState()
            }
            let radius = 14 + stage * 0.6 + pulse * 3 + (birth ? 2 * sin(phase*9) : 0) - d * 3

            g.saveGState()
            g.addEllipse(in: CGRect(x: orbX-radius, y: orbY-radius, width: 2*radius, height: 2*radius))
            g.clip()
            g.drawRadialGradient(gradient("orb", [.white,orb,shade], [0,0.48,1]), startCenter: .init(x:orbX-5,y:orbY-6),
                                 startRadius: 0, endCenter: .init(x:orbX,y:orbY), endRadius: radius, options: [.drawsAfterEndLocation])
            g.restoreGState()
            UIColor.black.setStroke()
            g.setLineWidth(micro ? 4 : 1.6)
            g.strokeEllipse(in: CGRect(x: orbX-radius, y: orbY-radius, width: 2*radius, height: 2*radius))
            if opacity < 1 { g.endTransparencyLayer() }
            g.restoreGState()
        }
        let mix = smooth(t - transition)
        if mix < 1 { material(previous,1) }
        if mix > 0 { material(pose.style,mix) }
        if m == .levelUp, let level = pose.reward, !micro {
            let text = String(level) as NSString
            let font = UIFont.monospacedDigitSystemFont(ofSize: compact ? 48 : 15, weight: .bold)
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.white]
            let size = text.size(withAttributes: attributes)
            let y: CGFloat = compact ? 145 : 173
            g.saveGState()
            g.setAlpha(pulse)
            let badge = CGRect(x: 100-size.width/2, y: y-size.height/2, width: size.width, height: size.height)
            WhispPalette.get(pose.style.color).shade.setFill()
            UIBezierPath(roundedRect: badge.insetBy(dx: -12, dy: -2), cornerRadius: size.height/2).fill()
            text.draw(in: badge, withAttributes: attributes)
            g.restoreGState()
        }
        if mix < 1 && full {
            // Reveal the new palette at the sphere first, then down the body.
            g.saveGState()
            g.clip(to: CGRect(x: 0, y: 0, width: 200, height: 200 * mix))
            material(pose.style, mix * (1 - mix))
            g.restoreGState()
        }
    }
}
