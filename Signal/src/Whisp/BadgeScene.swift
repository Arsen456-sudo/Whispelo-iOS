// SPDX-License-Identifier: AGPL-3.0-only
import UIKit
import SignalUI

extension HolidayBadge {
    var backdropStyle: (Int, Int, String) {
        switch self {
        case .cherry: return (0xD63868, 0x5A112D, "heart.fill")
        case .whale: return (0x3189D8, 0x142F64, "drop.fill")
        case .kite: return (0xE18F30, 0x513663, "wind")
        case .vinyl: return (0x9858B5, 0x361855, "music.quarternote.3")
        case .koi: return (0x209CA7, 0x0F374A, "fish.fill")
        case .butterfly: return (0xB262C8, 0x482378, "leaf.fill")
        case .hourglass: return (0xC18B38, 0x472653, "hourglass")
        case .lotus: return (0xCD4786, 0x511551, "camera.macro")
        case .phoenix: return (0xDD5529, 0x4D1223, "flame.fill")
        case .dragon: return (0x16BFA8, 0x281645, "flame.fill")
        case .palace: return (0x7668DB, 0x2B1D50, "crown.fill")
        case .firstStar: return (0x577BED, 0x201449, "sparkles")
        case .polarNight: return (0x368BA9, 0x101D42, "moon.stars.fill")
        case .fox: return (0xDB7032, 0x571836, "pawprint.fill")
        case .bell: return (0xCB933A, 0x602823, "bell.fill")
        case .gift: return (0x259D8A, 0x103841, "gift.fill")
        case .penguin: return (0x6C65D4, 0x141846, "headphones")
        case .crystal: return (0x5398D9, 0x102654, "snowflake")
        case .ginger: return (0xC27F45, 0x4E1D1B, "heart.fill")
        case .cocoa: return (0xAC644D, 0x36152F, "cup.and.saucer.fill")
        case .lantern: return (0xD58538, 0x351946, "lightbulb.fill")
        case .snowman: return (0x4FAFC6, 0x21335A, "cloud.snow.fill")
        case .fir: return (0x2D996F, 0x0C2D31, "leaf.fill")
        case .luna: return (0x866CD3, 0x21144B, "moon.fill")
        case .owl: return (0xA160AD, 0x301431, "eye.fill")
        case .skate: return (0x617AC4, 0x12284A, "wind")
        case .mittens: return (0xDB627B, 0x4C103B, "hand.raised.fill")
        case .candle: return (0xCE6F38, 0x3D162C, "flame.fill")
        case .deer: return (0xAA7259, 0x372035, "star.fill")
        case .echo: return (0x347FE8, 0x18164D, "bubble.left.fill")
        case .pulse: return (0xD74385, 0x42154E, "waveform")
        case .orbit: return (0x9550CA, 0x311553, "crown.fill")
        case .sonata: return (0x2BA5B9, 0x142756, "music.note")
        case .aurora: return (0x21AE9A, 0x26205F, "mountain.2.fill")
        case .eclipse: return (0xB85096, 0x290E40, "sun.max.fill")
        }
    }
}

final class BadgeScene: UIView {
    private let wash = CAGradientLayer()
    private let pattern = CALayer()
    private var tileSize = CGSize.zero
    private var glyphs: [(layer: CALayer, origin: CGPoint, opacity: Float)] = []
    private var profileMotion: (height: CGFloat, baseline: CGFloat, center: CGPoint, anchor: CGPoint, progress: CGFloat)?

    func compress(height: CGFloat, baseline: CGFloat, toward center: CGPoint, from anchor: CGPoint, progress: CGFloat) {
        profileMotion = (height, baseline, center, anchor, progress)
        updatePattern()
    }

    private func updatePattern() {
        guard let pose = profileMotion, bounds.width > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        wash.frame = CGRect(x: 0, y: 0, width: bounds.width, height: pose.height)
        let reach = max(1, hypot(bounds.midX, max(pose.anchor.y, pose.baseline - pose.anchor.y)))
        let reduced = UIAccessibility.isReduceMotionEnabled
        for glyph in glyphs {
            let x = glyph.origin.x
            let y = glyph.origin.y * pose.baseline
            let distance = hypot(x - pose.anchor.x, y - pose.anchor.y)
            let delay = 0.68 * min(1, distance / reach)
            let phase = max(0, min(1, (pose.progress - delay) / 0.32))
            let t = reduced ? 0 : phase * phase * (3 - 2 * phase)
            let rise = glyph.origin.y * pose.height
            let bend = (x - bounds.midX) * 0.22 * sin(.pi * t)
            let point = CGPoint(x: x + (pose.center.x - x) * t + bend,
                                y: rise + (pose.center.y - rise) * t)
            glyph.layer.position = point
            glyph.layer.opacity = glyph.opacity * Float(1 - t * t)
            let scale = 1 - 0.88 * t
            let angle: CGFloat = x < bounds.midX ? 0.24 : -0.24
            glyph.layer.setAffineTransform(CGAffineTransform(rotationAngle: angle * (1 + t * 3)).scaledBy(x: scale, y: scale))
        }
    }
    private(set) var badge: HolidayBadge?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        layer.addSublayer(wash)
        layer.addSublayer(pattern)
        wash.type = .radial
        wash.startPoint = CGPoint(x: 0.5, y: 0.22)
        wash.endPoint = CGPoint(x: 1.34, y: 0.85)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }

    required init?(coder: NSCoder) { nil }

    func show(_ value: HolidayBadge?) {
        guard badge != value else { return }
        badge = value
        refresh()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        refresh()
    }

    @objc private func refresh() {
        pattern.removeAllAnimations()
        glyphs.removeAll(keepingCapacity: true)
        pattern.sublayers = nil
        tileSize = .zero
        guard let badge else { wash.colors = nil; return }
        func color(_ v: Int) -> UIColor {
            UIColor(red: CGFloat(v >> 16) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
        }
        let (light, dark, _) = badge.backdropStyle
        let seed = HolidayBadge.allCases.firstIndex(of: badge) ?? 0
        let focus = CGFloat((seed * 13) % 35) / 35
        wash.startPoint = CGPoint(x: 0.32 + focus * 0.36, y: 0.16 + CGFloat(seed % 5) * 0.035)
        var hue: CGFloat = 0, sat: CGFloat = 0, brightness: CGFloat = 0
        color(light).getHue(&hue, saturation: &sat, brightness: &brightness, alpha: nil)
        let shift: CGFloat = seed.isMultiple(of: 2) ? 0.065 : -0.055
        let mid = UIColor(hue: (hue + 1 + shift).truncatingRemainder(dividingBy: 1), saturation: sat * 0.88, brightness: brightness * 0.66, alpha: 1)
        wash.colors = [color(light).cgColor, mid.cgColor, color(dark).cgColor, UIColor.black.cgColor]
        wash.locations = [0, NSNumber(value: Double(0.21 + focus * 0.1)), 0.59, 1]
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if profileMotion == nil { wash.frame = bounds }
        pattern.frame = bounds
        guard let badge, window != nil, bounds.width > 0, tileSize != bounds.size else { return }
        defer { updatePattern() }
        tileSize = bounds.size
        glyphs.removeAll(keepingCapacity: true)
        pattern.sublayers = nil
        let symbol = UIImage(systemName: badge.backdropStyle.2) ?? UIImage(systemName: "sparkle")
        let glyph = symbol?.withTintColor(.white, renderingMode: .alwaysOriginal).cgImage
        for row in 0..<8 {
            for col in 0..<6 {
                let index = row * 6 + col
                let dot = CALayer()
                let side = CGFloat(14 + (index * 13) % 16)
                dot.bounds = CGRect(x: 0, y: 0, width: side, height: side)
                dot.position = CGPoint(x: (CGFloat(col) + (row.isMultiple(of: 2) ? 0.25 : 0.75)) * bounds.width / 6,
                                       y: (CGFloat(row) + 0.4) * min(bounds.height / 8, 74))
                dot.contents = glyph
                dot.contentsGravity = .resizeAspect
                dot.opacity = row < 5 ? 0.13 : 0.055
                dot.setAffineTransform(CGAffineTransform(rotationAngle: index.isMultiple(of: 2) ? 0.24 : -0.24))
                pattern.addSublayer(dot)
                glyphs.append((dot, CGPoint(x: dot.position.x, y: (CGFloat(row) + 0.4) / 8), dot.opacity))
                guard !UIAccessibility.isReduceMotionEnabled else { continue }
                let drift = CABasicAnimation(keyPath: "position.y")
                drift.isAdditive = true
                drift.fromValue = -5
                drift.toValue = 5
                drift.duration = 2.6 + Double(index % 5) * 0.37
                drift.beginTime = CACurrentMediaTime() - Double(index % 11) * 0.54
                drift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                drift.autoreverses = true
                drift.repeatCount = .infinity
                dot.add(drift, forKey: "float")
            }
        }
    }
}
