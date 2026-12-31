//
// Copyright 2019 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import SignalServiceKit
import SignalUI

final class AppearanceSettingsTableViewController: ColorAndWallpaperSettingsViewController {
    private let modes: [ThemeDataStore.Appearance] = [.system, .light, .dark]
    private let themeStrip = UIScrollView()
    private var revealTheme = true
    private var themeCards: [AppearanceChoiceButton] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = OWSLocalizedString("SETTINGS_APPEARANCE_TITLE", comment: "The title for the appearance settings.")

        let iconTitle = OWSLocalizedString("SETTINGS_APPEARANCE_APP_ICON", comment: "The title for the app icon section in the appearance settings.")
        addHeading(iconTitle, symbol: "info.circle") { [weak self] in
            self?.presentFormSheet(OWSNavigationController(rootViewController: AppIconLearnMoreTableViewController()), animated: true)
        }
        let gallery = AppIconSettingsTableViewController()
        addChild(gallery)
        gallery.view.clipsToBounds = true
        gallery.view.layer.cornerRadius = 20
        gallery.view.layer.cornerCurve = .continuous
        sections.addArrangedSubview(gallery.view)
        gallery.view.heightAnchor.constraint(equalToConstant: 360).isActive = true
        gallery.didMove(toParent: self)
        sections.setCustomSpacing(24, after: gallery.view)

        let themeTitle = OWSLocalizedString("SETTINGS_APPEARANCE_THEME_TITLE", comment: "The title for the theme section in the appearance settings.")
        addHeading(themeTitle)
        themeStrip.showsHorizontalScrollIndicator = false
        themeStrip.contentInsetAdjustmentBehavior = .never
        themeStrip.scrollsToTop = false
        themeStrip.isDirectionalLockEnabled = true
        sections.addArrangedSubview(themeStrip)
        let row = UIStackView()
        row.spacing = 12
        row.translatesAutoresizingMaskIntoConstraints = false
        themeStrip.addSubview(row)
        let content = themeStrip.contentLayoutGuide
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            row.topAnchor.constraint(equalTo: content.topAnchor),
            row.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            row.heightAnchor.constraint(equalTo: themeStrip.frameLayoutGuide.heightAnchor),
        ])
        for mode in modes {
            let card = AppearanceChoiceButton(frame: .zero)
            let style: UIUserInterfaceStyle
            switch mode {
            case .system: style = .unspecified
            case .light: style = .light
            case .dark: style = .dark
            }
            card.overrideUserInterfaceStyle = style
            card.backgroundColor = .Signal.secondaryGroupedBackground
            let name = ThemeSettingsTableViewController.nameForThemeMode(mode)
            card.accessibilityLabel = name
            card.addAction(UIAction { [weak self] _ in self?.changeTheme(mode) }, for: .primaryActionTriggered)
            themeCards.append(card)
            row.addArrangedSubview(card)
            let preferred = card.widthAnchor.constraint(equalTo: themeStrip.frameLayoutGuide.widthAnchor, multiplier: 0.44)
            preferred.priority = .defaultHigh
            let preview = ThemeChatPreview(split: mode == .system)
            preview.isUserInteractionEnabled = false
            preview.translatesAutoresizingMaskIntoConstraints = false
            let label = UILabel()
            label.font = .preferredFont(forTextStyle: .subheadline).semibold()
            label.adjustsFontForContentSizeCategory = true
            label.textColor = .Signal.label
            label.textAlignment = .center
            label.text = name
            label.numberOfLines = 0
            label.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(preview)
            card.addSubview(label)
            NSLayoutConstraint.activate([
                preferred,
                card.widthAnchor.constraint(lessThanOrEqualToConstant: 184),
                preview.topAnchor.constraint(equalTo: card.topAnchor),
                preview.leadingAnchor.constraint(equalTo: card.leadingAnchor),
                preview.trailingAnchor.constraint(equalTo: card.trailingAnchor),
                preview.heightAnchor.constraint(equalTo: card.widthAnchor, multiplier: 1.16),
                label.topAnchor.constraint(equalTo: preview.bottomAnchor, constant: 12),
                label.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 8),
                label.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),
                label.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
                label.heightAnchor.constraint(greaterThanOrEqualToConstant: 22),
            ])
        }
        row.distribution = .fillEqually
        syncThemeCards()
        sections.setCustomSpacing(24, after: themeStrip)
        let snow = UISwitch()
        snow.isOn = WinterSnow.enabled
        snow.addAction(UIAction { [weak snow] _ in
            guard let snow else { return }
            WinterSnow.enabled = snow.isOn
        }, for: .valueChanged)
        let label = UILabel()
        label.text = OWSLocalizedString("APPEARANCE_SNOW", comment: "Switch for snowfall in chats and menus.")
        label.font = .preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.isAccessibilityElement = false
        snow.accessibilityLabel = label.text
        snow.setContentCompressionResistancePriority(.required, for: .horizontal)
        let icon = UIImageView(image: UIImage(systemName: "snowflake"))
        icon.tintColor = .systemBlue
        icon.contentMode = .scaleAspectFit
        icon.widthAnchor.constraint(equalToConstant: 24).isActive = true
        let control = UIStackView(arrangedSubviews: [icon, label, snow])
        control.isLayoutMarginsRelativeArrangement = true
        control.directionalLayoutMargins = .init(top: 13, leading: 16, bottom: 13, trailing: 16)
        control.spacing = 12
        control.alignment = .center
        control.backgroundColor = .secondarySystemGroupedBackground
        control.layer.cornerCurve = .continuous
        control.layer.cornerRadius = 18
        sections.addArrangedSubview(control)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard revealTheme, let card = themeCards.first(where: { $0.isSelected }), card.bounds.width > 0 else { return }
        revealTheme = false
        themeStrip.scrollRectToVisible(card.convert(card.bounds, to: themeStrip), animated: false)
    }

    private func syncThemeCards() {
        let current = Theme.getOrFetchCurrentMode()
        for (card, mode) in zip(themeCards, modes) {
            card.isSelected = mode == current
        }
    }

    override func themeDidChange() {
        super.themeDidChange()
        if isViewLoaded { syncThemeCards() }
    }

    private func changeTheme(_ mode: ThemeDataStore.Appearance) {
        guard mode != Theme.getOrFetchCurrentMode() else { return }
        if let index = modes.firstIndex(of: mode) {
            let card = themeCards[index]
            themeStrip.scrollRectToVisible(card.convert(card.bounds, to: themeStrip), animated: !UIAccessibility.isReduceMotionEnabled)
        }
        if let window = view.window, !UIAccessibility.isReduceMotionEnabled {
            UIView.transition(with: window, duration: 0.25, options: .transitionCrossDissolve, animations: {
                Theme.setCurrentMode(mode)
                self.syncThemeCards()
            })
        } else {
            Theme.setCurrentMode(mode)
            syncThemeCards()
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
            let base = UIColor(white: dark ? 0.09 : 0.97, alpha: 1)
            let surface = UIColor(white: dark ? 0.21 : 1, alpha: 1)
            let muted = UIColor(white: dark ? 0.5 : 0.72, alpha: 1)
            let blue = UIColor.systemBlue.resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
            func pill(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: UIColor) {
                color.setFill()
                let frame = CGRect(x: (rtl ? 1 - x - width : x) * w, y: y * h, width: width * w, height: height * h)
                UIBezierPath(roundedRect: frame, cornerRadius: min(w * 0.065, frame.height / 2)).fill()
            }
            base.setFill()
            context.fill(bounds)
            pill(0.08, 0.07, 0.12, 0.104, muted)
            pill(0.24, 0.10, 0.34, 0.04, muted)
            pill(0.08, 0.27, 0.56, 0.13, surface)
            pill(0.30, 0.44, 0.62, 0.12, blue)
            pill(0.58, 0.58, 0.34, 0.10, blue)
            pill(0.08, 0.72, 0.43, 0.08, surface)
            pill(0.08, 0.86, 0.84, 0.10, surface)
            pill(0.82, 0.88, 0.07, 0.06, blue)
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
