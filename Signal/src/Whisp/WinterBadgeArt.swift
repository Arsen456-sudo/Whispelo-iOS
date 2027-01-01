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

    private struct Track: Decodable {
        let key: String
        let duration: Double
        let values: [Double]
        let phase: Double
    }

    // Positions and pivots are in the original SVG's 512-point coordinate space.
    private struct Part: Decodable {
        let parent: Int
        let pivot: [CGFloat]
        let origin: [CGFloat]?
        let rect: [CGFloat]?
        let tracks: [Track]
    }

    private static let motion: [String: [Part]] = {
        guard let data = NSDataAsset(name: "WinterMotion")?.data else { return [:] }
        return (try? JSONDecoder().decode([String: [Part]].self, from: data)) ?? [:]
    }()

    private static let textures = NSCache<NSString, UIImage>()

    private func texture(named name: String) -> CGImage? {
        let key = name as NSString
        if let cached = Self.textures.object(forKey: key) { return cached.cgImage }
        guard let data = NSDataAsset(name: "Motion-" + name)?.data,
              let image = UIImage(data: data), let cg = image.cgImage else { return nil }
        Self.textures.totalCostLimit = 36 * 1024 * 1024
        Self.textures.setObject(image, forKey: key, cost: cg.bytesPerRow * cg.height)
        return cg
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
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if badge == .dragon {
            let sprite = CALayer()
            sprite.frame = scene.bounds
            scene.addSublayer(sprite)
            guard !UIAccessibility.isReduceMotionEnabled, let sheet = UIImage(named: "DragonFlight")?.cgImage else {
                sprite.contents = badge.image?.cgImage
                return
            }
            sprite.contents = sheet
            let frames = (0..<180).map { i in
                NSValue(cgRect: CGRect(x: CGFloat(i % 15) / 15, y: CGFloat(i / 15) / 12, width: 1.0 / 15, height: 1.0 / 12))
            }
            sprite.contentsRect = frames[97].cgRectValue
            let flight = CAKeyframeAnimation(keyPath: "contentsRect")
            flight.values = frames
            flight.calculationMode = .discrete
            flight.duration = 6
            flight.repeatCount = .infinity
            sprite.add(flight, forKey: "flight")
            return
        }
        let name = badge.motionName
        guard !UIAccessibility.isReduceMotionEnabled,
              let parts = Self.motion[name], !parts.isEmpty,
              let image = texture(named: name) else {
            scene.contents = badge.image?.cgImage
            return
        }
        scene.contents = nil
        var nodes: [CALayer] = []
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        for part in parts {
            let node = CALayer()
            node.bounds = scene.bounds
            node.anchorPoint = CGPoint(x: part.pivot[0] / 512, y: part.pivot[1] / 512)
            node.position = CGPoint(x: part.pivot[0], y: part.pivot[1])
            let parent = part.parent < 0 ? scene : nodes[part.parent]
            parent.addSublayer(node)
            nodes.append(node)
            if let rect = part.rect, let origin = part.origin {
                let sprite = CALayer()
                sprite.frame = CGRect(x: origin[0], y: origin[1], width: rect[2], height: rect[3])
                sprite.contents = image
                sprite.contentsRect = CGRect(x: rect[0] / width, y: rect[1] / height, width: rect[2] / width, height: rect[3] / height)
                node.addSublayer(sprite)
            }
            for track in part.tracks {
                let spins = track.key == "transform.rotation.z" && track.values.count == 2
                animate(node, track.key, track.values, track.duration, phase: track.phase, linear: spins)
            }
        }

        if badge.rarity == .epic {
            // A pair of cool glints for the intermediate tier, distinct from the golden orbit.
            for i in 0..<2 {
                let gem = CAShapeLayer()
                let path = UIBezierPath()
                path.move(to: CGPoint(x: 0, y: -18))
                path.addLine(to: CGPoint(x: 10, y: 0))
                path.addLine(to: CGPoint(x: 0, y: 18))
                path.addLine(to: CGPoint(x: -10, y: 0))
                path.close()
                gem.path = path.cgPath
                gem.fillColor = UIColor(red: 0.64, green: 0.94, blue: 1, alpha: 1).cgColor
                gem.position = i == 0 ? CGPoint(x: 53, y: 202) : CGPoint(x: 459, y: 301)
                scene.addSublayer(gem)
                let phase = Double(i) * 0.5
                animate(gem, "transform.translation.y", [20, -22, 20], 3.4, phase: phase)
                animate(gem, "transform.scale", [0, 1.1, 0, 0, 0], 3.4, phase: phase)
            }
        }
        if badge.rarity == .legendary {
            let orbit = CALayer()
            orbit.frame = scene.bounds
            scene.addSublayer(orbit)
            for index in 0..<5 {
                let angle = CGFloat(index) * 2 * .pi / 5
                let point = CAShapeLayer()
                let star = UIBezierPath()
                star.move(to: CGPoint(x: 0, y: -17))
                star.addQuadCurve(to: CGPoint(x: 13, y: 0), controlPoint: .zero)
                star.addQuadCurve(to: CGPoint(x: 0, y: 17), controlPoint: .zero)
                star.addQuadCurve(to: CGPoint(x: -13, y: 0), controlPoint: .zero)
                star.addQuadCurve(to: CGPoint(x: 0, y: -17), controlPoint: .zero)
                point.path = star.cgPath
                point.fillColor = UIColor(red: 1, green: 0.89, blue: 0.52, alpha: 1).cgColor
                point.position = CGPoint(x: 256 + cos(angle) * 222, y: 256 + sin(angle) * 222)
                orbit.addSublayer(point)
                animate(point, "transform.scale", [0, 1.15, 0.35, 0, 0], 2.9, phase: Double(index) / 5)
            }
            animate(orbit, "transform.rotation.z", [0, 2 * Double.pi], 16, linear: true)
        }
        switch badge {
        case .firstStar:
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
                nodes[0].addSublayer(glint)
                animate(glint, "transform.scale", [0,1.16,0,0,0], 2.4, phase: Double(i) * 0.19)
            }
        case .polarNight:
            let snow = CALayer()
            snow.frame = CGRect(x: 74, y: 36, width: 364, height: 364)
            snow.masksToBounds = true
            snow.cornerRadius = 182
            nodes[0].addSublayer(snow)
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
        default:
            break
        }
    }
}

private extension HolidayBadge {
    var motionName: String {
        switch self {
        case .firstStar: return "New-Year-2027"
        case .polarNight: return "PolarNight"
        case .fox: return "FrostFox"
        default: return String(asset.dropFirst("Winter".count))
        }
    }
}
