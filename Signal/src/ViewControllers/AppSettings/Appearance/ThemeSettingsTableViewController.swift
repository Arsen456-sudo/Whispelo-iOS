//
// Copyright 2021 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import SignalServiceKit
import SignalUI

final class ThemeSettingsTableViewController: OWSViewController, UIScrollViewDelegate {
    private var modes: [ThemeDataStore.Appearance] = [.light, .system, .dark]
    private let strip = UIScrollView()
    private let apply = UIButton(type: .system)
    private let dots = UIPageControl()
    private var cards = [AppearanceChoiceButton]()
    private var focused = 0
    private var step: CGFloat = 0
    private var previousFrame = CGRect.zero
    private var layingOut = false

    override func viewDidLoad() {
        super.viewDidLoad()
        title = OWSLocalizedString("SETTINGS_APPEARANCE_THEME_TITLE", comment: "App theme")
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = .Signal.groupedBackground
        if view.effectiveUserInterfaceLayoutDirection == .rightToLeft { modes.reverse() }
        focused = modes.firstIndex(of: Theme.getOrFetchCurrentMode()) ?? 1
        strip.delegate = self
        strip.decelerationRate = .fast
        strip.contentInsetAdjustmentBehavior = .never
        strip.showsHorizontalScrollIndicator = false
        strip.scrollsToTop = false
        view.addSubview(strip)

        for (index, mode) in modes.enumerated() {
            let card = AppearanceChoiceButton(frame: .zero)
            card.layer.cornerRadius = 42
            let effect: UIVisualEffect
            if #available(iOS 26, *) {
                let glass = UIGlassEffect(style: .regular)
                glass.isInteractive = true
                effect = glass
            } else {
                effect = UIBlurEffect(style: .systemMaterial)
            }
            let panel = UIVisualEffectView(effect: effect)
            panel.isUserInteractionEnabled = false
            panel.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            panel.frame = card.bounds
            card.addSubview(panel)
            let preview = ThemeChatPreview(split: mode == .system)
            preview.overrideUserInterfaceStyle = mode == .dark ? .dark : .light
            preview.layer.cornerCurve = .continuous
            preview.layer.cornerRadius = 34
            preview.clipsToBounds = true
            preview.translatesAutoresizingMaskIntoConstraints = false
            let label = UILabel()
            label.font = .dynamicTypeHeadlineClamped
            label.textColor = .label
            label.text = Self.nameForThemeMode(mode)
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.72
            label.translatesAutoresizingMaskIntoConstraints = false
            panel.contentView.addSubview(preview)
            panel.contentView.addSubview(label)
            NSLayoutConstraint.activate([
                preview.topAnchor.constraint(equalTo: panel.contentView.topAnchor, constant: 8),
                preview.leadingAnchor.constraint(equalTo: panel.contentView.leadingAnchor, constant: 8),
                preview.trailingAnchor.constraint(equalTo: panel.contentView.trailingAnchor, constant: -8),
                label.topAnchor.constraint(equalTo: preview.bottomAnchor, constant: 10),
                label.leadingAnchor.constraint(equalTo: preview.leadingAnchor),
                label.trailingAnchor.constraint(equalTo: preview.trailingAnchor),
                label.bottomAnchor.constraint(equalTo: panel.contentView.bottomAnchor, constant: -12),
            ])
            card.accessibilityLabel = label.text
            card.addAction(UIAction { [weak self] _ in self?.center(index) }, for: .primaryActionTriggered)
            cards.append(card)
            strip.addSubview(card)
        }
        dots.numberOfPages = modes.count
        dots.semanticContentAttribute = .forceLeftToRight
        dots.currentPageIndicatorTintColor = .label
        dots.pageIndicatorTintColor = .tertiaryLabel
        dots.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.center(self.dots.currentPage)
        }, for: .valueChanged)
        view.addSubview(dots)
        var config: UIButton.Configuration
        if #available(iOS 26, *) {
            config = .prominentGlass()
        } else {
            config = .filled()
        }
        config.title = OWSLocalizedString("ICON_PICKER_APPLY", comment: "Apply")
        config.titleAlignment = .center
        config.cornerStyle = .capsule
        config.baseBackgroundColor = .systemBlue
        apply.configuration = config
        apply.contentHorizontalAlignment = .center
        apply.addAction(UIAction { [weak self] _ in self?.applyTheme() }, for: .primaryActionTriggered)
        view.addSubview(apply)
        syncSelection()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.safeAreaLayoutGuide.layoutFrame
        guard safe != previousFrame, safe.width > 0, safe.height > 0 else { return }
        previousFrame = safe
        layingOut = true
        let compact = safe.height < 430
        let width = min(500, max(1, safe.width - 32))
        apply.frame = CGRect(x: safe.midX - width / 2, y: safe.maxY - (compact ? 52 : 68), width: width, height: compact ? 44 : 52)
        let area = max(1, apply.frame.minY - safe.minY - 44)
        let height = min(490, area * 0.92, safe.width * 1.06)
        let cardWidth = min(safe.width * 0.68, max(110, height * 0.68))
        step = cardWidth + 14
        strip.frame = CGRect(x: safe.minX, y: safe.minY + (area - height) / 2, width: safe.width, height: height)
        dots.frame = CGRect(x: safe.minX, y: strip.frame.maxY, width: safe.width, height: 44)
        strip.contentSize = CGSize(width: safe.width + step * CGFloat(modes.count - 1), height: height)
        for (index, card) in cards.enumerated() {
            let radius = min(46, cardWidth * 0.21)
            card.layer.cornerRadius = radius
            card.bounds = CGRect(x: 0, y: 0, width: cardWidth, height: height)
            card.center = CGPoint(x: safe.width / 2 + CGFloat(index) * step, y: height / 2)
        }
        strip.contentOffset = CGPoint(x: CGFloat(focused) * step, y: 0)
        layingOut = false
        scrollViewDidScroll(strip)
    }

    private func center(_ index: Int) {
        strip.setContentOffset(CGPoint(x: CGFloat(index) * step, y: 0), animated: !UIAccessibility.isReduceMotionEnabled)
    }

    private func nearest(_ x: CGFloat) -> Int {
        max(0, min(modes.count - 1, Int((x / step).rounded())))
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        guard step > 0 else { return }
        targetContentOffset.pointee.x = CGFloat(nearest(targetContentOffset.pointee.x)) * step
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !layingOut, step > 0 else { return }
        let position = strip.contentOffset.x / step
        for (i, card) in cards.enumerated() {
            let distance = min(1, abs(CGFloat(i) - position))
            let scale = UIAccessibility.isReduceMotionEnabled ? 1 : 1 - distance * 0.14
            card.transform = CGAffineTransform(scaleX: scale, y: scale)
            card.alpha = 1 - 0.36 * distance
        }
        let index = nearest(strip.contentOffset.x)
        if index != focused {
            focused = index
            UISelectionFeedbackGenerator().selectionChanged()
            syncSelection()
        }
    }

    private func syncSelection() {
        let current = Theme.getOrFetchCurrentMode()
        dots.currentPage = focused
        for (card, mode) in zip(cards, modes) { card.isSelected = mode == current }
        // Keep a single UIKit title and background through every scroll update.
        apply.isEnabled = current != modes[focused]
    }

    private func applyTheme() {
        let mode = modes[focused]
        guard mode != Theme.getOrFetchCurrentMode() else { return }
        center(focused)
        if let window = view.window, !UIAccessibility.isReduceMotionEnabled {
            UIView.transition(with: window, duration: 0.25, options: .transitionCrossDissolve) {
                Theme.setCurrentMode(mode)
                self.syncSelection()
            }
        } else {
            Theme.setCurrentMode(mode)
            syncSelection()
        }
    }

    static func nameForThemeMode(_ mode: ThemeDataStore.Appearance) -> String {
        switch mode {
        case .dark:
            return OWSLocalizedString(
                "APPEARANCE_SETTINGS_DARK_THEME_NAME",
                comment: "Name indicating that the dark theme is enabled.",
            )
        case .light:
            return OWSLocalizedString(
                "APPEARANCE_SETTINGS_LIGHT_THEME_NAME",
                comment: "Name indicating that the light theme is enabled.",
            )
        case .system:
            return OWSLocalizedString(
                "APPEARANCE_SETTINGS_SYSTEM_THEME_NAME",
                comment: "Name indicating that the system theme is enabled.",
            )
        }
    }
}

// Draw both halves from the same chat geometry so System shows both appearances.
private final class ThemeChatPreview: UIView {
    private let split: Bool

    init(split: Bool) {
        self.split = split
        super.init(frame: .zero)
        contentMode = .redraw
        isOpaque = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let w = bounds.width
        let h = bounds.height
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        func drawChat(dark: Bool) {
            let base = dark ? UIColor(rgbHex: 0x10152D) : UIColor(rgbHex: 0xD8EBFF)
            let surface = UIColor(white: dark ? 0.21 : 1, alpha: 1)
            let blue = UIColor.systemBlue.resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
            func pill(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: UIColor) {
                color.setFill()
                let frame = CGRect(x: (rtl ? 1 - x - width : x) * w, y: y * h, width: width * w, height: height * h)
                UIBezierPath(roundedRect: frame, cornerRadius: min(w * 0.065, frame.height / 2)).fill()
            }
            base.setFill()
            context.fill(bounds)
            let sky = dark ? UIColor(rgbHex: 0x384677) : UIColor(rgbHex: 0xFFF1D6)
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [base.cgColor, sky.cgColor] as CFArray,
                locations: [0, 1],
            ) {
                context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: w * 0.4, y: h), options: [.drawsAfterEndLocation])
            }
            let symbol = dark ? "moon.stars.fill" : "sun.max.fill"
            let tint = dark ? UIColor(rgbHex: 0xE2E8FF) : UIColor(rgbHex: 0xF29A23)
            let size = min(w * 0.22, h * 0.15)
            let centerX = split ? (dark ? 0.75 : 0.25) * w : w / 2
            UIImage(systemName: symbol)?.withTintColor(tint, renderingMode: .alwaysOriginal)
                .draw(in: CGRect(x: centerX - size / 2, y: h * 0.135 - size / 2, width: size, height: size))
            if dark {
                UIColor.white.withAlphaComponent(0.65).setFill()
                for point in [CGPoint(x: 0.15, y: 0.07), CGPoint(x: 0.36, y: 0.19),
                              CGPoint(x: 0.57, y: 0.09), CGPoint(x: 0.89, y: 0.18)] {
                    context.fillEllipse(in: CGRect(x: point.x * w, y: point.y * h, width: 3, height: 3))
                }
            }
            pill(0.08, 0.27, 0.56, 0.13, surface)
            pill(0.30, 0.44, 0.62, 0.12, blue)
            pill(0.58, 0.58, 0.34, 0.10, blue)
            pill(0.08, 0.72, 0.43, 0.08, surface)
            pill(0.08, 0.86, 0.84, 0.10, surface)
            pill(0.82, 0.88, 0.07, 0.06, blue)
            for (x, y, length) in [(0.13, 0.315, 0.38), (0.13, 0.352, 0.24), (0.13, 0.754, 0.29)] {
                pill(CGFloat(x), CGFloat(y), CGFloat(length), 0.013, dark ? .systemGray : .systemGray3)
            }
            pill(0.36, 0.49, 0.42, 0.015, .white.withAlphaComponent(0.75))
            pill(0.63, 0.62, 0.2, 0.015, .white.withAlphaComponent(0.75))
        }
        drawChat(dark: !split && traitCollection.userInterfaceStyle == .dark)
        if split {
            context.saveGState()
            context.clip(to: CGRect(x: w / 2, y: 0, width: w / 2, height: h))
            drawChat(dark: true)
            context.restoreGState()
        }
    }
}
