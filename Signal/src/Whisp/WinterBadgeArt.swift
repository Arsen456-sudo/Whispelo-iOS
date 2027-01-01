// SPDX-License-Identifier: AGPL-3.0-only
import UIKit

final class WinterBadgeArt: UIView {
    private let badge: HolidayBadge
    private let scene = CALayer()

    init(_ badge: HolidayBadge) {
        self.badge = badge
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        scene.bounds = CGRect(x: 0, y: 0, width: 512, height: 512)
        layer.addSublayer(scene)
        for event in [UIAccessibility.reduceMotionStatusDidChangeNotification, UIApplication.didBecomeActiveNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: event, object: nil)
        }
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = min(bounds.width, bounds.height) / 512
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scene.position = CGPoint(x: bounds.midX, y: bounds.midY)
        scene.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        refresh()
    }

    @discardableResult
    private func sprite(_ name: String, _ x: CGFloat = 256, _ y: CGFloat = 256) -> CALayer {
        let part = CALayer()
        part.bounds = scene.bounds
        part.anchorPoint = CGPoint(x: x / 512, y: y / 512)
        part.position = CGPoint(x: x, y: y)
        part.contents = UIImage(named: name)?.cgImage
        part.minificationFilter = .trilinear
        scene.addSublayer(part)
        return part
    }

    private func animate(_ part: CALayer, _ key: String, _ values: [Double], _ seconds: Double, phase: Double = 0, linear: Bool = false) {
        let motion = CAKeyframeAnimation(keyPath: key)
        motion.values = values
        motion.duration = seconds
        motion.beginTime = part.convertTime(CACurrentMediaTime(), from: nil) - phase * seconds
        motion.timingFunctions = Array(repeating: CAMediaTimingFunction(name: linear ? .linear : .easeInEaseOut), count: values.count - 1)
        motion.repeatCount = .infinity
        part.add(motion, forKey: key)
    }

    @objc private func refresh() {
        scene.sublayers = nil
        guard window != nil else { return }
        guard !UIAccessibility.isReduceMotionEnabled else {
            sprite(badge.asset)
            return
        }
        switch badge {
        case .firstStar:
            sprite("WinterStarBase")
            animate(sprite("WinterStarEyes", 256, 261), "transform.scale.y", [1,1,1,1,1,1,1,0.06,1,1,1,1,1,1,1,1,1,1,1,1,1], 3.6)
            for (i, point) in [CGPoint(x: 256, y: 40), CGPoint(x: 152, y: 126), CGPoint(x: 380, y: 142), CGPoint(x: 321, y: 375)].enumerated() {
                let glint = CAShapeLayer()
                let path = UIBezierPath()
                for j in 0..<8 {
                    let angle = CGFloat(j) * .pi / 4
                    let r: CGFloat = j.isMultiple(of: 2) ? 26 : 6
                    let p = CGPoint(x: cos(angle) * r, y: sin(angle) * r)
                    if j == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                path.close()
                glint.path = path.cgPath
                glint.fillColor = UIColor.white.cgColor
                glint.position = point
                scene.addSublayer(glint)
                animate(glint, "transform.scale", [0,1.16,0,0,0], 2.4, phase: Double(i) * 0.19)
            }
        case .polarNight:
            sprite(badge.asset)
            let snow = CALayer()
            snow.frame = CGRect(x: 74, y: 36, width: 364, height: 364)
            snow.masksToBounds = true
            snow.cornerRadius = 182
            scene.addSublayer(snow)
            for j in 0..<22 {
                let flake = CALayer()
                let size = CGFloat(6 + 2 * (j % 4))
                flake.bounds = CGRect(x: 0, y: 0, width: size, height: size)
                flake.position = CGPoint(x: CGFloat(44 + (j * 83) % 272), y: 0)
                flake.backgroundColor = UIColor.white.cgColor
                flake.cornerRadius = size / 2
                snow.addSublayer(flake)
                let phase = Double(j) * 0.381966
                let duration = j.isMultiple(of: 2) ? 4.0 : 2.5
                animate(flake, "position.y", [0,364], duration, phase: phase, linear: true)
                animate(flake, "transform.translation.x", [-12,14,-12], duration, phase: phase)
                animate(flake, "opacity", [0,0.94,1,0.94,0], duration, phase: phase)
            }
        case .fox:
            sprite("WinterFoxScarf")
            animate(sprite("WinterFoxHead", 256, 300), "transform.rotation.z", [0,0.105,0,-0.105,0], 4)
        case .bell:
            animate(sprite(badge.asset, 256, 125), "transform.rotation.z", [0,0.24,-0.21,0.16,-0.1,0.05,0,0,0,0,0,0], 3.8)
        case .gift:
            sprite("WinterMintGiftBase")
            animate(sprite("WinterMintGiftMoving"), "transform.translation.y", [0,3,-38,-32,3,-4,0,0,0,0], 3)
        case .penguin:
            sprite("WinterPenguinBase")
            animate(sprite("WinterPenguinMoving", 395, 320), "transform.rotation.z", [0,-0.52,0,-0.52,0,-0.38,0,0,0,0], 3.2)
            sprite("WinterPenguinTop")
        case .crystal:
            animate(sprite(badge.asset), "transform.rotation.z", [0,2 * Double.pi], 24, linear: true)
        case .ginger:
            let body = sprite(badge.asset, 256, 300)
            animate(body, "transform.translation.y", [0,-16,0], 1)
            animate(body, "transform.rotation.z", [0,0.14,0,-0.14,0], 2)
        case .cocoa:
            sprite(badge.asset + "Base")
            animate(sprite(badge.asset + "Moving", 215, 105), "transform.translation.y", [0, -13, -10, 4, 0], 2)
        case .lantern:
            sprite(badge.asset + "Base")
            animate(sprite(badge.asset + "Moving", 256, 289), "transform.scale", [1, 0.75, 1.08, 0.88, 1, 0.68, 1], 3)
        case .snowman:
            sprite(badge.asset + "Base")
            animate(sprite(badge.asset + "Moving", 256, 235), "transform.rotation.z", [0, 0.17, 0.17, -0.09, 0], 4)
        case .fir:
            sprite(badge.asset + "Base")
            animate(sprite(badge.asset + "Moving", 256, 92), "transform.scale", [1, 0.87, 1.09, 0.98, 1], 2)
        case .luna:
            sprite(badge.asset + "Base")
            animate(sprite(badge.asset + "Moving", 353, 32), "transform.rotation.z", [0, 0.22, 0, -0.22, 0], 4)
        case .owl:
            sprite(badge.asset + "Base")
            animate(sprite(badge.asset + "Moving", 256, 208), "transform.scale.y", [1, 1, 1, 0.06, 1, 1, 1, 1, 1, 0.06, 1], 4)
        case .skate:
            sprite(badge.asset + "Base")
            animate(sprite(badge.asset + "Moving", 370, 150), "transform.translation.x", [0, -35, -12, 18, 0], 2)
        case .mittens:
            sprite(badge.asset + "Base")
            animate(sprite(badge.asset + "Moving", 386, 366), "transform.rotation.z", [0, 0.18, -0.08, 0.13, 0, 0, 0], 3)
        case .candle:
            sprite(badge.asset + "Base")
            animate(sprite(badge.asset + "Moving", 256, 170), "transform.rotation.z", [0, 0.13, -0.08, 0.17, -0.15, 0.04, 0], 2)
        case .deer:
            sprite(badge.asset + "Base")
            animate(sprite(badge.asset + "Moving", 256, 345), "transform.scale", [1, 1.21, 1, 1.12, 1, 1, 1], 2)
        }
    }
}
