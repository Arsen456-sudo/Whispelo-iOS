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
    private static let glassButtons = NSHashTable<UIButton>.weakObjects()
    static func registerGlass(_ button: UIButton) {
        glassButtons.add(button)
    }
    private weak var host: UIWindow?
    private var timer: Timer?
    private struct Surface: Equatable {
        let bounds: CGRect
        let radius: CGFloat
        let insetY: CGFloat
    }
    private struct Bank {
        weak var owner: UIView?
        let surface: Surface
        let shape: CAShapeLayer
    }
    private struct BankID: Hashable {
        let owner: ObjectIdentifier
        let slot: Int
    }
    private var banks = [BankID: Bank]()
    private let sky = CALayer()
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
        sky.sublayers = nil
        for bank in banks.values { bank.shape.removeFromSuperlayer() }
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
        let poll = Timer(timeInterval: 0.2, target: self, selector: #selector(pollSurfaces(_:)), userInfo: nil, repeats: true)
        poll.tolerance = 0.02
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
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        sky.frame = bounds
        sky.sublayers = nil
        guard bounds.width > 0, bounds.height > 0 else { return }
        let low = ProcessInfo.processInfo.isLowPowerModeEnabled
        let count = Int(min(176, bounds.width * bounds.height / (low ? 6700 : 3300)))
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

    @objc private func pollSurfaces(_ timer: Timer) { updateBanks() }

    // The foreground flakes stop at the control edge and melt into the snow.
    private func addLandingFlakes(to bank: CALayer, surface: Surface, height: CGFloat) {
        let width = surface.bounds.width
        let count = min(4, 1 + Int(width / 84))
        for index in 0..<count {
            let flake = CALayer()
            let size = CGFloat.random(in: 2...4)
            flake.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            flake.cornerRadius = size / 2
            flake.backgroundColor = UIColor.white.cgColor
            flake.opacity = 0
            let x = width * (CGFloat(index) + CGFloat.random(in: 0.25...0.75)) / CGFloat(count)
            let y = edgeY(x, surface)
            let distance = max(16, min(height, CGFloat.random(in: 90...210)))
            let dx = CGFloat.random(in: -15...15)
            let travel = CAKeyframeAnimation(keyPath: "position")
            travel.values = [CGPoint(x: x+dx, y: -distance), CGPoint(x: x-dx/2, y: -distance*0.48),
                             CGPoint(x: x, y: y), CGPoint(x: x, y: y+1)]
            travel.keyTimes = [0, 0.39, 0.75, 1]
            let alpha = CAKeyframeAnimation(keyPath: "opacity")
            alpha.values = [0, 0.75, 0.75, 0]
            alpha.keyTimes = [0, 0.18, 0.78, 1]
            let fall = CAAnimationGroup()
            fall.duration = CFTimeInterval(distance / 52) * (1 + Double(height / max(1, bounds.height)))
            travel.duration = fall.duration
            alpha.duration = fall.duration
            fall.animations = [travel, alpha]
            fall.repeatCount = .infinity
            fall.beginTime = CACurrentMediaTime() + Double.random(in: 1...5)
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
        var seen = Set<BankID>()
        func cover(_ view: UIView, radius: CGFloat, at y: CGFloat, frame: CGRect? = nil, slot: Int = 0) {
            let id = BankID(owner: ObjectIdentifier(view), slot: slot)
            let area = frame ?? view.bounds
            guard area.width > 1, area.height > 1 else { return }
            guard seen.insert(id).inserted else { return }
            let surface = Surface(bounds: area, radius: min(radius, min(area.width, area.height)/2),
                                  insetY: view.clipsToBounds ? 3.8 : 1.2)
            if let old = banks[id], old.owner === view, old.surface == surface, old.shape.superlayer === view.layer { return }
            banks[id]?.shape.removeFromSuperlayer()
            let shape = CAShapeLayer()
            shape.frame = surface.bounds
            shape.zPosition = 5
            shape.fillColor = UIColor(white: 1, alpha: 0.94).cgColor
            shape.path = contour(surface, depth: 3.8)
            view.layer.addSublayer(shape)
            banks[id] = Bank(owner: view, surface: surface, shape: shape)
            if sky.superlayer != nil {
                let buildup = CABasicAnimation(keyPath: "path")
                buildup.fromValue = contour(surface, depth: 0)
                buildup.toValue = shape.path
                buildup.duration = 17 + 34 * Double(max(0, y) / max(1, bounds.height))
                buildup.beginTime = shape.convertTime(CACurrentMediaTime(), from: nil) + 1.5
                buildup.fillMode = .backwards
                shape.add(buildup, forKey: "settling")
                if !view.clipsToBounds && !ProcessInfo.processInfo.isLowPowerModeEnabled {
                    addLandingFlakes(to: shape, surface: surface, height: y)
                }
            }
        }
        // Find outer glass backgrounds before visiting controls. UIKit may draw the
        // background as a sibling of the button stack, not as its superview.
        @available(iOS 26, *)
        func hasGlass(_ view: UIView) -> Bool {
            if let visual = view as? UIVisualEffectView { return visual.effect is UIGlassEffect }
            if let button = view as? UIButton { return Self.glassButtons.contains(button) || button.configuration?.background.visualEffect is UIGlassEffect }
            return false
        }
        @available(iOS 26, *)
        func panels(in bar: UIView) -> [CGRect] {
            var frames = [CGRect]()
            func collect(_ view: UIView) {
                guard !view.isHidden, view.alpha > 0.05 else { return }
                if hasGlass(view) {
                    let box = view.convert(view.bounds, to: bar).integral
                    if box.width >= 28, (28...110).contains(box.height), box.intersects(bar.bounds) {
                        frames.append(box)
                        return
                    }
                }
                for child in view.subviews { collect(child) }
            }
            collect(bar)
            var outer = [CGRect]()
            for box in frames.sorted(by: { $0.width > $1.width }) {
                if !outer.contains(where: { $0.insetBy(dx: -3, dy: -3).contains(CGPoint(x: box.midX, y: box.midY)) }) {
                    outer.append(box)
                }
            }
            return outer
        }

        // UIKit may render a shared navigation background without exposing a
        // UIGlassEffect view. Recover the outer groups from the navigation items.
        @available(iOS 26, *)
        func navigationPanels(_ bar: UINavigationBar, detected: [CGRect]) -> [CGRect] {
            guard let item = bar.topItem, bar.bounds.width > 0 else { return detected }
            let rtl = bar.effectiveUserInterfaceLayoutDirection == .rightToLeft
            let height = min(44, bar.bounds.height)
            guard height >= 28 else { return detected }
            let middle = bar.bounds.midX
            let title = item.titleView
            var targets = [CGRect]()
            func findControls(_ view: UIView) {
                guard !view.isHidden, view.alpha > 0.05, view !== title else { return }
                if view is UIControl {
                    let rect = view.convert(view.bounds, to: bar)
                    if (26...68).contains(rect.height), rect.width >= 25,
                       rect.width < bar.bounds.width * 0.55, rect.intersects(bar.bounds),
                       abs(rect.midX - middle) > 28 {
                        targets.append(rect)
                        return
                    }
                }
                for child in view.subviews { findControls(child) }
            }
            findControls(bar)
            var frames = detected
            func appendSide(_ items: [UIBarButtonItem], fromLeft: Bool, back: Bool) {
                var candidates = targets.filter { ($0.midX < middle) == fromLeft }
                candidates.sort { fromLeft ? $0.midX < $1.midX : $0.midX > $1.midX }
                let margin = max(16, fromLeft ? bar.layoutMargins.left : bar.layoutMargins.right)
                var cursor = fromLeft ? bar.bounds.minX + margin : bar.bounds.maxX - margin
                var group = CGRect.null
                func finish() {
                    guard !group.isNull else { return }
                    let box = group.integral
                    // Prefer UIKit's actual outer glass when available. If only
                    // child backgrounds were detected, replace them by one bank.
                    if !frames.contains(where: { $0.insetBy(dx: -4, dy: -4).contains(box) }) {
                        frames.removeAll { box.contains(CGPoint(x: $0.midX, y: $0.midY)) }
                        frames.append(box)
                    }
                    group = .null
                }
                let total = items.count + (back ? 1 : 0)
                for index in 0..<total {
                    let button: UIBarButtonItem? = back && index == 0 ? nil : items[index - (back ? 1 : 0)]
                    let custom = button?.customView
                    let shared = button?.sharesBackground ?? false
                    if !shared { finish() }
                    let measured = custom.map { $0.convert($0.bounds, to: bar) }
                    let target = measured ?? (index < candidates.count ? candidates[index] : nil)
                    let w = max(height, target?.width ?? height)
                    let cx = target?.midX ?? (cursor + (fromLeft ? w/2 : -w/2))
                    let cy = target?.midY ?? (bar.bounds.minY + height/2)
                    let box = CGRect(x: cx - w/2, y: cy - height/2, width: w, height: height)
                    cursor = fromLeft ? box.maxX + 8 : box.minX - 8
                    if button?.hidesSharedBackground == true || custom?.isHidden == true {
                        finish()
                        continue
                    }
                    if custom != nil && !shared { continue }
                    if !box.intersects(bar.bounds) || (box.midX < middle) != fromLeft { continue }
                    group = group.union(box)
                    if !shared { finish() }
                }
                finish()
            }
            let leading = item.leftBarButtonItems ?? []
            let hasBack = bar.backItem != nil && !item.hidesBackButton && (leading.isEmpty || item.leftItemsSupplementBackButton)
            appendSide(leading, fromLeft: !rtl, back: hasBack)
            appendSide(item.rightBarButtonItems ?? [], fromLeft: rtl, back: false)
            return frames.sorted { $0.midX < $1.midX }
        }

        func coverUpperGlass(in view: UIView) {
            if #available(iOS 26, *) {
                var frames = panels(in: view)
                if let bar = view as? UINavigationBar { frames = navigationPanels(bar, detected: frames) }
                for (index, frame) in frames.enumerated() {
                    let y = view.convert(frame, to: self).minY
                    cover(view, radius: frame.height / 2, at: y, frame: frame, slot: index + 1)
                }
            }
        }

        func visit(_ view: UIView, inBar: Bool = false, excluding: [CGRect] = []) {
            guard !view.isHidden, view.alpha > 0.05, view.window === host,
                  !(view is UILabel || view is UIImageView) else { return }
            if let list = view as? UITableView {
                if let header = list.tableHeaderView { visit(header) }
                if let footer = list.tableFooterView { visit(footer) }
                return
            }
            if view is UICollectionView { return }
            let rect = view.convert(view.bounds, to: self)
            guard rect.intersects(bounds), rect.minY < bottom else { return }
            if excluding.contains(where: { $0.contains(CGPoint(x: rect.midX, y: rect.midY)) }),
               view is UIControl || view is UIVisualEffectView || view is UITextView { return }
            let upperBar = view is UINavigationBar || (view is UIToolbar && rect.midY < bounds.midY)
            let upperControl = rect.midY < safeAreaInsets.top + 106 && !inBar
            if upperBar {
                // A navigation item can contain a portrait, glyph, label and hit target.
                // Only the outer glass owns a bank, even when UIKit uses sibling views.
                coverUpperGlass(in: view)
                return
            }
            var occupied = excluding
            if #available(iOS 26, *), view is UITabBar || view is UIToolbar || view is ConversationInputToolbar {
                var islands = panels(in: view)
                if let tabs = view as? UITabBar {
                    // Treat the entire tab strip as one surface. Never follow the
                    // moving selection capsule or tab item controls.
                    if let strip = islands.first, strip.width >= 2 * strip.height && strip.width > tabs.bounds.width * 0.45 {
                        islands = [strip] + Array(islands.dropFirst().filter {
                            !$0.intersects(strip) && abs($0.width - $0.height) <= 8
                        }.prefix(1))
                    } else {
                        let width = tabs.bounds.width
                        let compact = traitCollection.horizontalSizeClass == .compact
                        let h = min(62, tabs.bounds.height)
                        let margin = min(20, width * 0.05)
                        let hasSearch = compact && (tabs.items?.count ?? 0) > 4 && width > 245
                        let extra = hasSearch ? h + 8 : 0
                        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
                        let y = max(0, (tabs.bounds.height - tabs.safeAreaInsets.bottom - h) / 2)
                        islands = [CGRect(x: margin + (rtl ? extra : 0), y: y, width: width - 2*margin - extra, height: h)]
                        if hasSearch {
                            islands.append(CGRect(x: rtl ? margin : width - margin - h, y: y, width: h, height: h))
                        }
                    }
                }
                for (index, island) in islands.enumerated() {
                    let onScreen = view.convert(island, to: self)
                    cover(view, radius: island.height/2, at: onScreen.minY, frame: island, slot: index + 1)
                    occupied.append(onScreen.insetBy(dx: -2, dy: -2))
                }
                if view is UITabBar { return }
            }
            let bar = inBar || view is UIToolbar || view is ConversationInputToolbar || view is UITabBar
            let field = view is UITextField || (view as? UITextView)?.isEditable == true
            if #unavailable(iOS 26) {
                if view is UITabBar || view is UIToolbar {
                    cover(view, radius: 0, at: rect.minY)
                    return
                }
            }
            var glass = false
            if #available(iOS 26, *) { glass = hasGlass(view) }
            if upperControl, !glass, view is UIControl || view is UITextView {
                coverUpperGlass(in: view)
                return
            }
            let segment = view is UISegmentedControl
            let capsule = (view as? UIButton)?.configuration?.cornerStyle == .capsule
            if (field || view is UIButton || glass || segment || (bar && view is UIControl)),
               (28...160).contains(rect.height), rect.width >= 28,
               bar || glass || segment || capsule || rect.maxY > bottom - 150 {
                var radius = view.layer.cornerRadius
                if radius == 0 {
                    if glass || bar || field || segment || capsule {
                        radius = view.bounds.height / 2
                    } else if let button = view as? UIButton {
                        radius = button.configuration?.background.cornerRadius ?? 0
                    }
                }
                cover(view, radius: radius, at: rect.minY)
                return
            }
            if view is UITextView { return }
            for child in view.subviews { visit(child, inBar: bar, excluding: occupied) }
        }
        if let content = controller.viewIfLoaded { visit(content) }
        for id in Array(banks.keys) where !seen.contains(id) {
            banks.removeValue(forKey: id)?.shape.removeFromSuperlayer()
        }
    }

    // Sample the upper circular arcs and the straight section of a rounded rectangle.
    private func edgeY(_ x: CGFloat, _ surface: Surface) -> CGFloat {
        let radius = surface.radius
        let dx = max(0, radius - min(x, surface.bounds.width - x))
        return radius - sqrt(max(0, radius * radius - dx * dx))
    }

    private func contour(_ surface: Surface, depth: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let width = surface.bounds.width
        let inset = max(1, surface.radius * 0.14)
        let steps = max(20, Int(width / 2))
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let x = inset + t * (width - 2 * inset)
            let point = CGPoint(x: x, y: edgeY(x, surface) + surface.insetY)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        for i in (0...steps).reversed() {
            let t = CGFloat(i) / CGFloat(steps)
            let x = inset + t * (width - 2 * inset)
            let taper = min(1, min(t, 1-t) * 8)
            let ridge = depth * taper * (0.86 + 0.12 * sin(x / 4) + 0.08 * cos(x / 9))
            path.addLine(to: CGPoint(x: x, y: edgeY(x, surface) + surface.insetY - ridge))
        }
        path.closeSubpath()
        return path
    }

    static func navigationChanged() {
        guard shared.running else { return }
        DispatchQueue.main.async { shared.updateBanks() }
    }
}
