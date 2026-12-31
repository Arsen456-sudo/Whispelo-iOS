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
    private var timer: Timer?
    // CGRect only conforms to Hashable on iOS 18+. Snow rests on the top edge.
    private struct Surface: Hashable {
        let midX: CGFloat
        let minY: CGFloat
        let width: CGFloat

        init(_ rect: CGRect) {
            let edge = rect.integral
            midX = edge.midX
            minY = edge.minY
            width = edge.width
        }
    }

    private var banks: [Surface: CAShapeLayer] = [:]
    private let sky = CAEmitterLayer()
    private var keyboard = CGRect.null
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
                     Notification.Name.NSProcessInfoPowerStateDidChange, UIResponder.keyboardWillChangeFrameNotification,
                     UIResponder.keyboardWillHideNotification] {
            center.addObserver(snow, selector: #selector(changed(_:)), name: name, object: nil)
        }
        snow.refresh()
    }

    @objc private func changed(_ note: Notification) {
        if note.name == UIResponder.keyboardWillChangeFrameNotification {
            keyboard = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect ?? .null
            return
        }
        if note.name == UIResponder.keyboardWillHideNotification {
            keyboard = .null
            return
        }
        refresh(paused: note.name == UIApplication.willResignActiveNotification)
    }

    private func refresh(paused: Bool = false) {
        timer?.invalidate()
        timer = nil
        running = false
        sky.removeFromSuperlayer()
        sky.emitterCells = nil
        for bank in banks.values { bank.removeFromSuperlayer() }
        banks.removeAll()
        removeFromSuperview()
        guard let host, Self.enabled, !paused, UIApplication.shared.applicationState == .active else { return }
        frame = host.bounds
        host.addSubview(self)
        running = true
        if !UIAccessibility.isReduceMotionEnabled {
            layer.addSublayer(sky)
            configureSky()
        }
        updateBanks()
        // Trajectories run on the compositor. Only sample landing surfaces at low frequency.
        let poll = Timer(timeInterval: 0.35, target: self, selector: #selector(pollSurfaces(_:)), userInfo: nil, repeats: true)
        poll.tolerance = 0.05
        RunLoop.main.add(poll, forMode: .common)
        timer = poll
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard running else { return }
        if sky.superlayer != nil && sky.frame != bounds { configureSky() }
        updateBanks()
    }

    private func configureSky() {
        let flake = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image { context in
            let cg = context.cgContext
            cg.setFillColor(UIColor(red: 0.33, green: 0.56, blue: 0.78, alpha: 0.38).cgColor)
            cg.fillEllipse(in: CGRect(x: 0, y: 0, width: 10, height: 10))
            cg.setFillColor(UIColor.white.cgColor)
            cg.fillEllipse(in: CGRect(x: 1, y: 1, width: 8, height: 8))
        }
        let cell = CAEmitterCell()
        cell.contents = flake.cgImage
        cell.contentsScale = flake.scale
        cell.birthRate = Float(min(18, bounds.width / 34)) * (ProcessInfo.processInfo.isLowPowerModeEnabled ? 0.45 : 1)
        cell.velocity = 68
        cell.velocityRange = 21
        cell.lifetime = Float(bounds.height / 46 + 1)
        cell.emissionLongitude = .pi / 2
        cell.emissionRange = 0.36
        cell.scale = 0.34
        cell.scaleRange = 0.17
        cell.alphaRange = 0.24
        sky.frame = bounds
        sky.opacity = 0.68
        sky.emitterShape = .line
        sky.emitterSize = CGSize(width: bounds.width + 100, height: 1)
        sky.emitterPosition = CGPoint(x: bounds.midX, y: -6)
        sky.emitterCells = [cell]
    }

    @objc private func pollSurfaces(_ timer: Timer) { updateBanks() }

    // The foreground flakes stop at the control edge and melt into the snow.
    private func addLandingFlakes(to bank: CALayer, width: CGFloat, height: CGFloat) {
        let count = min(4, 1 + Int(width / 84))
        for index in 0..<count {
            let flake = CALayer()
            let size = CGFloat.random(in: 2...4)
            flake.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            flake.cornerRadius = size / 2
            flake.backgroundColor = UIColor.white.cgColor
            flake.opacity = 0
            let x = width * (CGFloat(index) + CGFloat.random(in: 0.25...0.75)) / CGFloat(count)
            let distance = max(16, min(height, CGFloat.random(in: 90...210)))
            let dx = CGFloat.random(in: -15...15)
            let travel = CAKeyframeAnimation(keyPath: "position")
            travel.values = [CGPoint(x: x+dx, y: -distance), CGPoint(x: x-dx/2, y: -distance*0.48),
                             CGPoint(x: x, y: 1), CGPoint(x: x, y: 2)]
            travel.keyTimes = [0, 0.39, 0.75, 1]
            let alpha = CAKeyframeAnimation(keyPath: "opacity")
            alpha.values = [0, 0.75, 0.75, 0]
            alpha.keyTimes = [0, 0.18, 0.78, 1]
            let fall = CAAnimationGroup()
            fall.duration = CFTimeInterval(distance / 52)
            travel.duration = fall.duration
            alpha.duration = fall.duration
            fall.animations = [travel, alpha]
            fall.repeatCount = .infinity
            fall.beginTime = CACurrentMediaTime() + Double.random(in: 1...5)
            // Keep the falling path independent of the bank's growth transform.
            bank.addSublayer(flake)
            flake.add(fall, forKey: "landing")
        }
    }

    private func updateBanks() {
        guard running, let host, let root = host.rootViewController, let scene = host.windowScene else { return }
        var controller = root
        while let next = controller.presentedViewController, !next.isBeingDismissed { controller = next }
        let covered = keyboard.isNull ? CGRect.null : host.convert(keyboard, from: scene.screen.coordinateSpace)
        let bottom = covered.intersects(host.bounds) ? covered.minY : bounds.maxY
        var surfaces = Set<Surface>()
        func visit(_ view: UIView, inBar: Bool = false) {
            guard !view.isHidden, view.alpha > 0.05, view.window === host else { return }
            if view is UITableView || view is UICollectionView || view is UILabel || view is UIImageView { return }
            let rect = view.convert(view.bounds, to: self)
            guard rect.intersects(bounds), rect.minY < bottom else { return }
            let bar = inBar || view is UINavigationBar || view is UIToolbar || view is ConversationInputToolbar
            let field = view is UITextField || (view as? UITextView)?.isEditable == true
            if view is UITabBar {
                let inset: CGFloat
                if #available(iOS 26, *) { inset = 22 } else { inset = 0 }
                let edge = rect.insetBy(dx: inset, dy: 0)
                if edge.width > 0 {
                    if #available(iOS 26, *), edge.width > 240, traitCollection.horizontalSizeClass == .compact {
                        let searchLeft = effectiveUserInterfaceLayoutDirection == .rightToLeft
                        let split = edge.divided(atDistance: 54, from: searchLeft ? .minXEdge : .maxXEdge)
                        surfaces.insert(Surface(split.slice.insetBy(dx: 9, dy: 0)))
                        surfaces.insert(Surface(split.remainder.insetBy(dx: 18, dy: 0)))
                    } else { surfaces.insert(Surface(edge)) }
                }
                return
            }
            if (field || view is UIButton || (bar && view is UIControl)),
               (28...160).contains(rect.height), rect.width >= 28,
               bar || rect.minY < safeAreaInsets.top + 90 || rect.maxY > bottom - 150 {
                let edge = rect.insetBy(dx: min(18, rect.width * 0.21), dy: 0)
                surfaces.insert(Surface(edge))
                return
            }
            if view is UITextView { return }
            for child in view.subviews { visit(child, inBar: bar) }
        }
        if let content = controller.viewIfLoaded { visit(content) }
        for rect in Array(banks.keys) where !surfaces.contains(rect) {
            banks.removeValue(forKey: rect)?.removeFromSuperlayer()
        }
        for rect in surfaces where banks[rect] == nil {
            let bank = CAShapeLayer()
            let width = rect.width
            let top = UIBezierPath()
            top.move(to: CGPoint(x: 0, y: 4))
            let count = max(1, Int(width / 19))
            let step = width / CGFloat(count)
            for i in 0..<count {
                let x = CGFloat(i) * step
                top.addQuadCurve(to: CGPoint(x: x + step, y: i == count-1 ? 4 : 2),
                                 controlPoint: CGPoint(x: x + step*0.55, y: i.isMultiple(of: 2) ? -2 : 0))
            }
            top.close()
            bank.path = top.cgPath
            bank.fillColor = UIColor(white: 1, alpha: 0.88).cgColor
            bank.strokeColor = UIColor(red: 0.52, green: 0.73, blue: 0.91, alpha: 0.48).cgColor
            bank.lineWidth = 0.5
            bank.anchorPoint = CGPoint(x: 0.5, y: 1)
            bank.bounds = CGRect(x: 0, y: 0, width: width, height: 4)
            bank.position = CGPoint(x: rect.midX, y: rect.minY + 1)
            layer.addSublayer(bank)
            banks[rect] = bank
            if sky.superlayer != nil {
                let buildup = CABasicAnimation(keyPath: "path")
                var flat = CGAffineTransform(translationX: 0, y: 3.8).scaledBy(x: 1, y: 0.05)
                buildup.fromValue = top.cgPath.copy(using: &flat)
                buildup.toValue = top.cgPath
                buildup.duration = 5
                bank.add(buildup, forKey: "settling")
                if !ProcessInfo.processInfo.isLowPowerModeEnabled {
                    addLandingFlakes(to: bank, width: width, height: rect.minY)
                }
            }
        }
    }
}
