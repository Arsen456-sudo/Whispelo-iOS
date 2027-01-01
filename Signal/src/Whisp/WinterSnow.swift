// SPDX-License-Identifier: AGPL-3.0-only
import UIKit

/// A single non-interactive overlay in the main app window, below the lock and call windows.
@MainActor
final class WinterSnow: UIView {
    private static let key = "Whispelo.snowfall"
    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set {
            UserDefaults.standard.set(newValue, forKey: key)
            shared.refresh()
        }
    }

    private static let shared = WinterSnow(frame: .zero)
    private weak var host: UIWindow?
    private let sky = CALayer()
    private var running = false

    static func install(in window: UIWindow) {
        let snow = shared
        snow.host = window
        snow.isUserInteractionEnabled = false
        snow.accessibilityElementsHidden = true
        snow.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        snow.layer.zPosition = 1000
        let center = NotificationCenter.default
        center.removeObserver(snow)
        for name in [UIApplication.didBecomeActiveNotification, UIApplication.willResignActiveNotification,
                     UIAccessibility.reduceMotionStatusDidChangeNotification,
                     Notification.Name.NSProcessInfoPowerStateDidChange] {
            center.addObserver(snow, selector: #selector(changed(_:)), name: name, object: nil)
        }
        snow.refresh()
    }

    @objc private func changed(_ note: Notification) {
        refresh(paused: note.name == UIApplication.willResignActiveNotification)
    }

    private func refresh(paused: Bool = false) {
        running = false
        sky.removeFromSuperlayer()
        sky.sublayers = nil
        removeFromSuperview()
        guard let host, Self.enabled, !paused, UIApplication.shared.applicationState == .active else { return }
        frame = host.bounds
        host.addSubview(self)
        running = true
        if !UIAccessibility.isReduceMotionEnabled {
            layer.addSublayer(sky)
            configureSky()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard running else { return }
        if sky.superlayer != nil && sky.frame != bounds { configureSky() }
    }

    private func configureSky() {
        let flake = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image { context in
            let cg = context.cgContext
            cg.setFillColor(UIColor(red: 0.33, green: 0.56, blue: 0.78, alpha: 0.38).cgColor)
            cg.fillEllipse(in: CGRect(x: 0, y: 0, width: 10, height: 10))
            cg.setFillColor(UIColor.white.cgColor)
            cg.fillEllipse(in: CGRect(x: 1, y: 1, width: 8, height: 8))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        sky.frame = bounds
        sky.sublayers = nil
        guard bounds.width > 0, bounds.height > 0 else { return }
        let low = ProcessInfo.processInfo.isLowPowerModeEnabled
        let count = Int(0.9 * min(176, bounds.width * bounds.height / (low ? 6700 : 3300)))
        let now = CACurrentMediaTime()
        for i in 0..<count {
            let dot = CALayer()
            let size = CGFloat.random(in: 1.9...4.7)
            dot.contents = flake.cgImage
            dot.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            let x = CGFloat.random(in: 0...bounds.width)
            let drift = CGFloat.random(in: 6...24)
            let phase = CGFloat.random(in: 0...6.28)
            let depth = i.isMultiple(of: 2) ? CGFloat(1.03) : CGFloat.random(in: 0.24...0.95)
            let length = bounds.height * depth + 10
            let path = CAKeyframeAnimation(keyPath: "position")
            var points = [NSValue]()
            for step in 0...20 {
                let t = CGFloat(step) / 20
                points.append(NSValue(cgPoint: CGPoint(x: x + sin(t * 9 + phase) * drift, y: -6 + length * t)))
            }
            path.values = points
            path.calculationMode = .cubic
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0, 0.72, 0.54, 0]
            fade.keyTimes = [0, 0.035, 0.8, 1]
            let fall = CAAnimationGroup()
            fall.duration = Double(length / (36 + 10 * size))
            path.duration = fall.duration
            fade.duration = fall.duration
            fall.animations = [path, fade]
            fall.repeatCount = .infinity
            fall.beginTime = now - Double.random(in: 0...fall.duration)
            sky.addSublayer(dot)
            dot.add(fall, forKey: "fall")
        }
    }
}
