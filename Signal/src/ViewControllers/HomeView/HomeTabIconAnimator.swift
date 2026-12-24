//
// SPDX-License-Identifier: AGPL-3.0-only
//

import UIKit

@MainActor
final class HomeTabIconAnimator: NSObject {
    private struct Animation {
        let tab: HomeTabBarController.Tabs
        let image: UIImage
        let renderer: UIGraphicsImageRenderer
        let startTime: CFTimeInterval
        let updateImage: (UIImage) -> Void
    }

    private let animatedLayers = NSHashTable<CALayer>.weakObjects()
    private static let motionKey = "whispelo.tab.motion"

    // Only transform the artwork. Replacing UITab.image during selection
    // causes UIKit to lay out the Liquid Glass indicator again.
    func animateArtwork(_ image: UIImage?, tab: HomeTabBarController.Tabs?, in bar: UITabBar) {
        stop()
        guard !UIAccessibility.isReduceMotionEnabled, let image, !bar.isHidden else { return }
        var matches = [UIImageView]()
        var labeled = [UIImageView]()
        let title = tab?.title
        func visit(_ view: UIView) {
            if let icon = view as? UIImageView, let displayed = icon.image,
               displayed.isEqual(image) || (image.cgImage != nil && displayed.cgImage === image.cgImage)
                || (image.imageAsset != nil && displayed.imageAsset === image.imageAsset) {
                matches.append(icon)
            }
            // UIKit can rasterize the selected template into a different image.
            // In that case accept only artwork within the matching tab control.
            if let title, let control = view as? UIControl, control.accessibilityLabel == title {
                func findArtwork(_ node: UIView) {
                    if let icon = node as? UIImageView, icon.image != nil,
                       (16...36).contains(icon.bounds.width), (16...36).contains(icon.bounds.height) {
                        labeled.append(icon)
                    }
                    for child in node.subviews { findArtwork(child) }
                }
                findArtwork(control)
            }
            for child in view.subviews { visit(child) }
        }
        visit(bar)
        if matches.isEmpty { matches = labeled }
        let rotations: [Double]
        let lifts: [Double]
        let scales: [Double]
        switch tab {
        case .chatList:
            rotations = [0, -0.06, 0.075, -0.025, 0.012, 0]
            lifts = [0, 1, -3.5, 0.8, -0.45, 0]
            scales = [1, 0.92, 1.12, 0.98, 1.02, 1]
        case .contacts:
            rotations = [0, 0, 0, 0, 0, 0]
            lifts = [0, 0.8, -2, 0.6, -0.4, 0]
            scales = [1, 0.90, 1.13, 0.96, 1.025, 1]
        case .calls:
            rotations = [0, -0.17, 0.21, -0.13, 0.07, 0]
            lifts = [0, -1, -2, -1.4, -0.5, 0]
            scales = [1, 1.03, 1.08, 1.05, 1.02, 1]
        case .settings:
            rotations = [0, -0.09, 0.55, 0.20, -0.055, 0]
            lifts = [0, 0, 0, 0, 0, 0]
            scales = [1, 0.92, 1.06, 1.03, 1, 1]
        case nil:
            rotations = [0, 0, -0.08, 0.035, 0, 0]
            lifts = [0, 0, -1, 0, 0, 0]
            scales = [1, 0.92, 1.14, 0.99, 1.02, 1]
        }
        func motion(_ key: String, _ values: [Double], additive: Bool) -> CAKeyframeAnimation {
            let animation = CAKeyframeAnimation(keyPath: key)
            animation.values = values.map { NSNumber(value: $0) }
            animation.keyTimes = [0, 0.14, 0.38, 0.62, 0.80, 1]
            animation.duration = 0.55
            animation.isAdditive = additive
            animation.calculationMode = .cubic
            return animation
        }
        for icon in matches {
            let group = CAAnimationGroup()
            group.duration = 0.55
            group.animations = [
                motion("transform.rotation.z", rotations, additive: true),
                motion("position.y", lifts, additive: true),
                motion("transform.scale", scales, additive: false),
            ]
            icon.layer.add(group, forKey: Self.motionKey)
            animatedLayers.add(icon.layer)
        }
    }

    private var animation: Animation?
    private var displayLink: CADisplayLink?

    func play(_ tab: HomeTabBarController.Tabs, image: UIImage?, scale: CGFloat, updateImage: @escaping (UIImage) -> Void) {
        // Replacing tab images every frame can interrupt the Liquid Glass selection transition.
        guard #unavailable(iOS 26) else { return }

        stop()
        guard !UIAccessibility.isReduceMotionEnabled, let image, image.size.width > 0, image.size.height > 0 else {
            return
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = max(1, scale)
        animation = Animation(
            tab: tab,
            image: image,
            renderer: UIGraphicsImageRenderer(size: image.size, format: format),
            startTime: CACurrentMediaTime() + 0.05,
            updateImage: updateImage,
        )

        let displayLink = CADisplayLink(target: self, selector: #selector(updateFrame(_:)))
        displayLink.preferredFramesPerSecond = 60
        displayLink.add(to: .main, forMode: .common)
        self.displayLink = displayLink
    }

    func stop() {
        for layer in animatedLayers.allObjects { layer.removeAnimation(forKey: Self.motionKey) }
        animatedLayers.removeAllObjects()
        displayLink?.invalidate()
        displayLink = nil
        let previousAnimation = animation
        animation = nil
        if let previousAnimation {
            UIView.performWithoutAnimation {
                previousAnimation.updateImage(previousAnimation.image)
            }
        }
    }

    @objc
    private func updateFrame(_ displayLink: CADisplayLink) {
        guard let animation, !UIAccessibility.isReduceMotionEnabled else {
            stop()
            return
        }

        let progress = (displayLink.targetTimestamp - animation.startTime) / 0.73
        guard progress >= 0 else { return }
        guard progress < 1 else {
            stop()
            return
        }

        let frame = renderFrame(animation, progress: CGFloat(progress))
        UIView.performWithoutAnimation {
            animation.updateImage(frame)
        }
    }

    private func renderFrame(_ animation: Animation, progress: CGFloat) -> UIImage {
        let rise = smoothStep(progress / 0.28)
        let settle = smoothStep((progress - 0.42) / 0.58)
        let motion = rise * (1 - settle)
        let rebound = sin(2 * .pi * progress) * sin(.pi * progress)
        let anticipation = sin(.pi * smoothStep(progress / 0.20))
        let detailOpacity = smoothStep((progress - 0.13) / 0.24) * (1 - smoothStep((progress - 0.56) / 0.40))

        return animation.renderer.image { rendererContext in
            let context = rendererContext.cgContext
            // Keep the canvas fixed while the artwork moves within the tab item.
            let canvas = CGRect(x: 0, y: 0, width: 25, height: 25)
            context.scaleBy(x: animation.image.size.width / canvas.width, y: animation.image.size.height / canvas.height)

            switch animation.tab {
            case .chatList:
                let echo = canvas.insetBy(dx: 4 * motion, dy: 4 * motion)
                animation.image.draw(in: echo.offsetBy(dx: 4.5 * motion, dy: -4 * motion), blendMode: .normal, alpha: 0.85 * motion)
                let bubble = canvas.insetBy(dx: 2.2 * motion, dy: 2.5 * motion + 0.85 * anticipation)
                    .offsetBy(dx: -2 * motion, dy: 2.3 * motion + 0.7 * rebound)
                animation.image.draw(in: bubble)

                for index in 0..<3 {
                    let phase = smoothStep((progress - 0.16 - CGFloat(index) * 0.065) / 0.19)
                    let lift = sin(.pi * phase) * 1.65
                    let radius = 0.8 + 0.35 * phase
                    context.setFillColor(UIColor.black.withAlphaComponent(detailOpacity * phase).cgColor)
                    let x = bubble.midX + (CGFloat(index) - 1) * 4
                    context.fillEllipse(in: CGRect(x: x - radius, y: bubble.midY - lift - radius, width: 2 * radius, height: 2 * radius))
                }

            case .contacts:
                let rearMotion = smoothStep((progress - 0.07) / 0.31) * (1 - settle)
                let rearPortrait = canvas.insetBy(dx: 5 * rearMotion, dy: 5 * rearMotion)
                animation.image.draw(in: rearPortrait.offsetBy(dx: 5.5 * rearMotion, dy: 2.1 * rearMotion), blendMode: .normal, alpha: 0.88 * rearMotion)
                let portrait = canvas.insetBy(dx: 2 * motion, dy: 2 * motion + 0.6 * anticipation)
                animation.image.draw(in: portrait.offsetBy(dx: -3.3 * motion, dy: -2.3 * motion + 0.7 * rebound))

                let sparkle = smoothStep((progress - 0.24) / 0.14) * (1 - smoothStep((progress - 0.43) / 0.26))
                context.setStrokeColor(UIColor.black.withAlphaComponent(sparkle).cgColor)
                context.setLineCap(.round)
                context.setLineWidth(1)
                let center = CGPoint(x: 20.4, y: 4.8 - 1.5 * sparkle)
                let reach = 1.65 * sparkle
                context.move(to: CGPoint(x: center.x - reach, y: center.y))
                context.addLine(to: CGPoint(x: center.x + reach, y: center.y))
                context.move(to: CGPoint(x: center.x, y: center.y - reach))
                context.addLine(to: CGPoint(x: center.x, y: center.y + reach))
                context.strokePath()

            case .calls:
                context.saveGState()
                context.translateBy(x: canvas.midX, y: canvas.midY)
                context.rotate(by: -0.32 * motion + 0.22 * rebound + 0.12 * anticipation)
                let scale = 1 - 0.17 * motion
                context.scaleBy(x: scale, y: scale)
                animation.image.draw(in: canvas.offsetBy(dx: -canvas.midX, dy: -canvas.midY))
                context.restoreGState()

                context.setLineCap(.round)
                let arcStart = -CGFloat.pi / 2
                for index in 0..<2 {
                    let phase = (progress - 0.13 - CGFloat(index) * 0.10) / 0.27
                    let sweep = smoothStep(phase)
                    guard sweep > 0 else { continue }
                    let waveOpacity = sweep * (1 - smoothStep((phase - 0.7) / 0.88))
                    context.setStrokeColor(UIColor.black.withAlphaComponent(waveOpacity).cgColor)
                    context.setLineWidth(1.45)
                    context.addArc(
                        center: CGPoint(x: 14.8, y: 10.2),
                        radius: 3.3 + CGFloat(index) * 2.85 + 1.2 * sweep,
                        startAngle: arcStart,
                        endAngle: arcStart + sweep * 1.44,
                        clockwise: false,
                    )
                    context.strokePath()
                }

            case .settings:
                let spin = -0.13 * anticipation + 0.92 * smoothStep((progress - 0.13) / 0.40)
                let returnToRest = smoothStep((progress - 0.54) / 0.46)
                let center = CGPoint(x: canvas.midX, y: canvas.midY)
                context.saveGState()
                context.translateBy(x: center.x, y: center.y)
                context.rotate(by: spin * (1 - returnToRest) + 0.09 * rebound)
                let scale = 1 - 0.25 * motion + 0.035 * anticipation
                context.scaleBy(x: scale, y: scale)
                animation.image.draw(in: canvas.offsetBy(dx: -center.x, dy: -center.y))
                context.restoreGState()

                context.setLineCap(.round)
                context.setLineWidth(1.1)
                for index in 0..<3 {
                    let sweep = smoothStep((progress - 0.17 - CGFloat(index) * 0.055) / 0.27)
                    guard sweep > 0 else { continue }
                    let start = -CGFloat.pi / 2 + CGFloat(index) * 2 * .pi / 3 + 0.35 * sweep
                    context.setStrokeColor(UIColor.black.withAlphaComponent(detailOpacity * sweep).cgColor)
                    context.addArc(
                        center: center,
                        radius: 9.8 + 1.4 * sweep,
                        startAngle: start,
                        endAngle: start + 0.58 * sweep,
                        clockwise: false,
                    )
                    context.strokePath()
                }
            }
        }.withRenderingMode(.alwaysTemplate)
    }

    private func smoothStep(_ value: CGFloat) -> CGFloat {
        let progress = min(1, max(0, value))
        return progress * progress * (3 - 2 * progress)
    }
}
