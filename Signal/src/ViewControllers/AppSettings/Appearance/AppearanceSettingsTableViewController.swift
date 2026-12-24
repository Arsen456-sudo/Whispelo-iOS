//
// Copyright 2019 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import SignalServiceKit
import SignalUI

final class AppearanceSettingsTableViewController: ColorAndWallpaperSettingsViewController {
    private let modes: [ThemeDataStore.Appearance] = [.system, .light, .dark]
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
        let row = UIStackView()
        row.distribution = .fillEqually
        row.spacing = 12
        sections.addArrangedSubview(row)
        for mode in modes {
            let card = AppearanceChoiceButton(frame: .zero)
            let symbol: String
            let ink: UIColor
            switch mode {
            case .system:
                symbol = "circle.lefthalf.filled"
                card.backgroundColor = .Signal.secondaryGroupedBackground
                ink = .Signal.label
            case .light:
                symbol = "sun.max"
                card.backgroundColor = .white
                ink = .black
            case .dark:
                symbol = "moon"
                card.backgroundColor = UIColor(white: 0.11, alpha: 1)
                ink = .white
            }
            let name = ThemeSettingsTableViewController.nameForThemeMode(mode)
            let image = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 24, weight: .medium)))
            image.contentMode = .center
            image.tintColor = ink
            let label = UILabel()
            label.font = .preferredFont(forTextStyle: .subheadline)
            label.adjustsFontForContentSizeCategory = true
            label.textColor = ink
            label.textAlignment = .center
            label.text = name
            label.numberOfLines = 0
            let stack = UIStackView(arrangedSubviews: [image, label])
            stack.axis = .vertical
            stack.spacing = 8
            stack.isUserInteractionEnabled = false
            stack.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 28),
                stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 8),
                stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8),
                stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16),
                image.heightAnchor.constraint(equalToConstant: 28),
            ])
            card.accessibilityLabel = name
            card.addAction(UIAction { [weak self] _ in self?.changeTheme(mode) }, for: .primaryActionTriggered)
            themeCards.append(card)
            row.addArrangedSubview(card)
        }
        syncThemeCards()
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
