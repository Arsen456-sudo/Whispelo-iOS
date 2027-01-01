//
// Copyright 2019 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import SignalServiceKit
import SignalUI

final class AppearanceSettingsTableViewController: ColorAndWallpaperSettingsViewController, UITableViewDataSource, UITableViewDelegate {
    override var isPersonalization: Bool { true }

    private enum Item {
        case chats, color, icon, theme, snow, resetColor, resetWallpaper

        var title: String {
            switch self {
            case .chats: return OWSLocalizedString("SETTINGS_CHATS", comment: "Chat style")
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
            case .chats: return "bubble.left.and.bubble.right"
            case .color: return "paintpalette"
            case .icon: return "app.badge"
            case .theme: return "circle.lefthalf.filled"
            case .snow: return "snowflake"
            case .resetColor, .resetWallpaper: return nil
            }
        }
    }

    private var groups: [[Item]] {
        thread == nil
            ? [[.chats, .color, .icon, .theme], [.snow, .resetColor, .resetWallpaper]]
            : [[.color], [.resetColor, .resetWallpaper]]
    }
    private let menu = UITableView(frame: .zero, style: .insetGrouped)

    override func viewDidLoad() {
        super.viewDidLoad()
        guard thread == nil else { return }
        title = OWSLocalizedString("SETTINGS_APPEARANCE_TITLE", comment: "Personalization")
    }

    override func installWallpaperSections() {
        view.addSubview(menu)
        menu.autoPinEdgesToSuperviewEdges()
        menu.dataSource = self
        menu.delegate = self
        setContentScrollView(menu, for: .top)
        if #available(iOS 26, *) {
            menu.topEdgeEffect.style = .soft
            menu.bottomEdgeEffect.style = .soft
        }
        let header = UIView()
        header.addSubview(sections)
        NSLayoutConstraint.activate([
            sections.topAnchor.constraint(equalTo: header.topAnchor, constant: 8),
            sections.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -20),
            sections.leadingAnchor.constraint(equalTo: header.layoutMarginsGuide.leadingAnchor),
            sections.trailingAnchor.constraint(equalTo: header.layoutMarginsGuide.trailingAnchor),
        ])
        menu.tableHeaderView = header
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard let header = menu.tableHeaderView, menu.bounds.width > 0 else { return }
        header.directionalLayoutMargins = menu.directionalLayoutMargins
        let width = menu.bounds.width
        let height = header.systemLayoutSizeFitting(
            CGSize(width: width, height: 0),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel,
        ).height.rounded(.up)
        let size = CGSize(width: width, height: height)
        guard header.frame.size != size else { return }
        header.frame.size = size
        menu.tableHeaderView = header
    }

    func numberOfSections(in tableView: UITableView) -> Int { groups.count }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        groups[section].count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = groups[indexPath.section][indexPath.row]
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        var content = cell.defaultContentConfiguration()
        content.text = item.title
        content.textProperties.numberOfLines = 0
        if let symbol = item.symbol {
            let color: UIColor
            switch item {
            case .chats: color = .systemGreen
            case .color: color = .systemPink
            case .icon: color = .systemIndigo
            case .theme: color = .systemPurple
            case .snow: color = .systemBlue
            default: color = .systemGray
            }
            let tile = UIGraphicsImageRenderer(size: CGSize(width: 30, height: 30)).image { _ in
                color.setFill()
                let path = UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 30, height: 30), cornerRadius: 8)
                path.fill()
                let config = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
                if let image = UIImage(systemName: symbol, withConfiguration: config)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                    image.draw(at: CGPoint(x: 15 - image.size.width / 2, y: 15 - image.size.height / 2))
                }
            }
            content.image = tile.withRenderingMode(.alwaysOriginal)
        }
        if thread != nil {
            if item == .resetColor {
                content.text = OWSLocalizedString("WALLPAPER_SETTINGS_RESET_CONVERSATION_CHAT_COLOR", comment: "Reset conversation color")
            } else if item == .resetWallpaper {
                content.text = OWSLocalizedString("WALLPAPER_SETTINGS_RESET_CONVERSATION_WALLPAPER", comment: "Reset conversation wallpaper")
            }
        }
        switch item {
        case .chats, .color, .theme, .icon:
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
        case .chats: navigationController?.pushViewController(ChatStyleSettingsController(style: .insetGrouped), animated: true)
        case .color: showColors()
        case .icon: navigationController?.pushViewController(AppIconSettingsTableViewController(), animated: true)
        case .theme: navigationController?.pushViewController(ThemeSettingsTableViewController(), animated: true)
        case .snow: break
        case .resetColor:
            if thread == nil { didPressResetGlobalChatColors() } else { didPressResetConversationChatColor() }
        case .resetWallpaper:
            if thread == nil { didPressResetGlobalWallpapers() } else { didPressResetConversationWallpaper() }
        }
    }
}
