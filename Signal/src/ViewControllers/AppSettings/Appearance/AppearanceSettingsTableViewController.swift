//
// Copyright 2019 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import SignalServiceKit
import SignalUI

final class AppearanceSettingsTableViewController: ColorAndWallpaperSettingsViewController {
    private let modes: [ThemeDataStore.Appearance] = [.system, .light, .dark]
    private let themeControl = UISegmentedControl()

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
        gallery.view.layer.cornerRadius = 24
        gallery.view.layer.cornerCurve = .continuous
        sections.addArrangedSubview(gallery.view)
        gallery.view.heightAnchor.constraint(equalToConstant: 312).isActive = true
        gallery.didMove(toParent: self)
        sections.setCustomSpacing(24, after: gallery.view)

        let themeTitle = OWSLocalizedString("SETTINGS_APPEARANCE_THEME_TITLE", comment: "The title for the theme section in the appearance settings.")
        addHeading(themeTitle)
        themeControl.accessibilityLabel = themeTitle
        for (index, mode) in modes.enumerated() {
            themeControl.insertSegment(withTitle: ThemeSettingsTableViewController.nameForThemeMode(mode), at: index, animated: false)
        }
        themeControl.selectedSegmentIndex = modes.firstIndex(of: Theme.getOrFetchCurrentMode()) ?? 0
        themeControl.addAction(UIAction { [weak self] _ in self?.changeTheme() }, for: .valueChanged)
        sections.addArrangedSubview(themeControl)
        themeControl.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    }

    override func themeDidChange() {
        super.themeDidChange()
        guard themeControl.numberOfSegments == modes.count else { return }
        themeControl.selectedSegmentIndex = modes.firstIndex(of: Theme.getOrFetchCurrentMode()) ?? 0
    }

    private func changeTheme() {
        let index = themeControl.selectedSegmentIndex
        guard modes.indices.contains(index) else { return }
        let mode = modes[index]
        guard mode != Theme.getOrFetchCurrentMode() else { return }
        if let window = view.window, !UIAccessibility.isReduceMotionEnabled {
            UIView.transition(with: window, duration: 0.25, options: .transitionCrossDissolve, animations: {
                Theme.setCurrentMode(mode)
            })
        } else {
            Theme.setCurrentMode(mode)
        }
    }
}
