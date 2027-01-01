//
// Copyright 2019 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import SignalServiceKit
import SignalUI

final class AppearanceSettingsTableViewController: ColorAndWallpaperSettingsViewController, UITableViewDataSource, UITableViewDelegate {
    override var isPersonalization: Bool { true }

    private enum Item {
        case color, icon, theme, snow, resetColor, resetWallpaper

        var title: String {
            switch self {
            case .color: return OWSLocalizedString("CHAT_COLOR_SETTINGS_TITLE", comment: "Message color")
            case .icon: return OWSLocalizedString("SETTINGS_APPEARANCE_APP_ICON", comment: "App icon")
            case .theme: return OWSLocalizedString("SETTINGS_APPEARANCE_THEME_TITLE", comment: "App theme")
            case .snow: return OWSLocalizedString("APPEARANCE_SNOW", comment: "Snowfall")
            case .resetColor: return OWSLocalizedString("WALLPAPER_SETTINGS_RESET_DEFAULT_CHAT_COLORS", comment: "Reset colors")
            case .resetWallpaper: return OWSLocalizedString("WALLPAPER_SETTINGS_RESET_GLOBAL_WALLPAPER", comment: "Reset wallpapers")
            }
        }

        var symbol: String? {
            switch self {
            case .color: return "paintpalette"
            case .icon: return "app.badge"
            case .theme: return "circle.lefthalf.filled"
            case .snow: return "snowflake"
            case .resetColor, .resetWallpaper: return nil
            }
        }
    }

    private let groups: [[Item]] = [[.color, .icon, .theme], [.snow, .resetColor, .resetWallpaper]]
    private let menu = PersonalizationMenu(frame: .zero, style: .insetGrouped)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = OWSLocalizedString("SETTINGS_APPEARANCE_TITLE", comment: "Personalization")
        menu.isScrollEnabled = false
        menu.scrollsToTop = false
        menu.contentInsetAdjustmentBehavior = .never
        menu.backgroundColor = .clear
        menu.sectionHeaderTopPadding = 0
        menu.rowHeight = UITableView.automaticDimension
        menu.estimatedRowHeight = 52
        menu.dataSource = self
        menu.delegate = self
        // Let UIKit supply the grouped table's horizontal margins.
        let container = UIView()
        container.addSubview(menu)
        menu.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            menu.topAnchor.constraint(equalTo: container.topAnchor),
            menu.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            menu.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: -16),
            menu.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: 16),
        ])
        sections.addArrangedSubview(container)
    }

    func numberOfSections(in tableView: UITableView) -> Int { groups.count }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        groups[section].count
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        section == 0 ? .leastNormalMagnitude : 20
    }

    func tableView(_ tableView: UITableView, heightForFooterInSection section: Int) -> CGFloat {
        .leastNormalMagnitude
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = groups[indexPath.section][indexPath.row]
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        var content = cell.defaultContentConfiguration()
        content.text = item.title
        content.textProperties.numberOfLines = 0
        content.directionalLayoutMargins.top = 14
        content.directionalLayoutMargins.bottom = 14
        if let symbol = item.symbol {
            content.image = UIImage(systemName: symbol)
            content.imageProperties.tintColor = .systemBlue
        }
        switch item {
        case .color, .theme, .icon:
            cell.accessoryType = .disclosureIndicator
        case .snow:
            let toggle = UISwitch()
            toggle.isOn = WinterSnow.enabled
            toggle.accessibilityLabel = item.title
            toggle.addAction(UIAction { [weak toggle] _ in
                if let toggle { WinterSnow.enabled = toggle.isOn }
            }, for: .valueChanged)
            cell.accessoryView = toggle
            cell.selectionStyle = .none
        case .resetColor, .resetWallpaper:
            content.textProperties.color = .systemRed
        }
        cell.contentConfiguration = content
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch groups[indexPath.section][indexPath.row] {
        case .color: showColors()
        case .icon: navigationController?.pushViewController(AppIconSettingsTableViewController(), animated: true)
        case .theme: navigationController?.pushViewController(ThemeSettingsTableViewController(), animated: true)
        case .snow: break
        case .resetColor: didPressResetGlobalChatColors()
        case .resetWallpaper: didPressResetGlobalWallpapers()
        }
    }
}

private final class PersonalizationMenu: UITableView {
    override var contentSize: CGSize {
        didSet {
            if oldValue.height != contentSize.height { invalidateIntrinsicContentSize() }
        }
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: max(contentSize.height, 1))
    }
}
