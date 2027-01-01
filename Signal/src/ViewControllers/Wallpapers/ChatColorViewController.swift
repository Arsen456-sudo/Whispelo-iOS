//
// Copyright 2021 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import SignalServiceKit
import SignalUI

class ChatColorViewController: OWSTableViewController2 {

    private let thread: TSThread?
    private var currentSetting: ChatColorSetting

    static func load(thread: TSThread?, tx: DBReadTransaction) -> ChatColorViewController {
        let store = DependenciesBridge.shared.chatColorSettingStore
        return ChatColorViewController(
            thread: thread,
            initialSetting: store.chatColorSetting(for: thread, tx: tx),
        )
    }

    init(thread: TSThread?, initialSetting: ChatColorSetting) {
        self.thread = thread
        self.currentSetting = initialSetting

        super.init()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(chatColorsDidChange),
            name: ChatColorSettingStore.chatColorsDidChangeNotification,
            object: nil,
        )
    }

    @objc
    private func chatColorsDidChange(_ notification: Notification) {
        guard notification.object == nil || (notification.object as? String) == thread?.uniqueId else { return }
        let store = DependenciesBridge.shared.chatColorSettingStore
        SSKEnvironment.shared.databaseStorageRef.read { tx in
            currentSetting = store.chatColorSetting(for: thread, tx: tx)
        }
        guard isViewLoaded else { return }
        updateTableContents()
    }

    override func themeDidChange() {
        super.themeDidChange()
        guard isViewLoaded else { return }
        updateTableContents()
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        title = OWSLocalizedString("CHAT_COLOR_SETTINGS_TITLE", comment: "Title for the chat color settings view.")

        updateTableContents()
    }

    private func updateTableContents() {
        let contents = OWSTableContents()
        let actions = OWSTableSection()
        actions.customHeaderHeight = 12
        actions.add(OWSTableItem(customCellBlock: { [weak self] in
            OWSTableItem.buildCell(
                icon: .settingsAppearance,
                itemName: OWSLocalizedString("CHAT_MENU_AUTO", comment: "Automatic chat color."),
                subtitle: OWSLocalizedString("CHAT_COLORS_AUTO_TOOLTIP", comment: "Explain the automatic chat color."),
                accessoryType: self?.currentSetting == .auto ? .checkmark : .none,
            )
        }, actionBlock: { [weak self] in self?.setNewValue(.auto) }))
        actions.add(.disclosureItem(
            icon: .buttonCompose,
            withText: OWSLocalizedString("CHAT_MENU_NEW", comment: "Create a custom chat color."),
        ) { [weak self] in self?.showCustomColorView(valueMode: .createNew) })
        contents.add(actions)

        let custom = SSKEnvironment.shared.databaseStorageRef.read { tx in
            DependenciesBridge.shared.chatColorSettingStore.fetchCustomValues(tx: tx)
        }
        var solids = [ChatColorSetting]()
        var gradients = [ChatColorSetting]()
        for color in PaletteChatColor.allCases {
            switch color.colorSetting {
            case .solidColor, .themedColor: solids.append(.builtIn(color))
            case .gradient, .themedGradient: gradients.append(.builtIn(color))
            }
        }

        func group(_ title: String, _ colors: [ChatColorSetting]) {
            guard !colors.isEmpty else { return }
            let section = OWSTableSection()
            section.headerTitle = title
            section.add(OWSTableItem(customCellBlock: { [weak self] in
                let cell = OWSTableItem.newCell()
                cell.selectionStyle = .none
                guard let self else { return cell }
                let grid = self.colorGrid(colors)
                cell.contentView.addSubview(grid)
                grid.autoPinEdgesToSuperviewMargins()
                return cell
            }))
            contents.add(section)
        }
        group(OWSLocalizedString("CHAT_MENU_CUSTOM", comment: "Custom colors section."), custom.map { .custom($0.key, $0.value) })
        group(OWSLocalizedString("CHAT_MENU_SOLIDS", comment: "Solid colors section."), solids)
        group(OWSLocalizedString("CHAT_MENU_GRADIENTS", comment: "Gradient section."), gradients)
        self.contents = contents
    }

    private func colorGrid(_ colors: [ChatColorSetting]) -> UIView {
        let columns = 3
        let grid = UIStackView()
        grid.axis = .vertical
        grid.spacing = 12
        for start in stride(from: 0, to: colors.count, by: columns) {
            let row = UIStackView()
            row.distribution = .fillEqually
            row.spacing = 12
            for index in start..<(start + columns) {
                if index < colors.count {
                    row.addArrangedSubview(colorButton(colors[index]))
                } else {
                    row.addArrangedSubview(UIView())
                }
            }
            grid.addArrangedSubview(row)
            let size = row.heightAnchor.constraint(equalTo: row.arrangedSubviews[0].widthAnchor)
            size.priority = .defaultHigh
            size.isActive = true
            row.heightAnchor.constraint(lessThanOrEqualToConstant: 116).isActive = true
        }
        return grid
    }

    private func colorButton(_ choice: ChatColorSetting) -> UIButton {
        let button = UIButton(type: .custom)
        guard let color = choice.constantColor else { return button }
        let selected = choice == currentSetting
        button.accessibilityLabel = color.asValue.asChatUIElementTintColor().accessibilityName
        button.accessibilityTraits = selected ? [.button, .selected] : .button
        let ring = SwatchRing()
        ring.isUserInteractionEnabled = false
        ring.accessibilityElementsHidden = true
        ring.layer.borderWidth = selected ? 2 : 0
        ring.layer.borderColor = UIColor.Signal.label.resolvedColor(with: traitCollection).cgColor
        button.addSubview(ring)
        ring.heightAnchor.constraint(equalTo: button.heightAnchor).isActive = true
        ring.widthAnchor.constraint(equalTo: ring.heightAnchor).isActive = true
        ring.autoCenterInSuperview()

        let sample = ColorOrGradientSwatchView(setting: color, shapeMode: .circle)
        ring.addSubview(sample)
        sample.autoPinEdgesToSuperviewEdges(with: UIEdgeInsets(top: 5, left: 5, bottom: 5, right: 5))
        if case .custom(let key, let value) = choice {
            let edit = UIAction(title: CommonStrings.editButton, image: UIImage(systemName: "pencil")) { [weak self] _ in
                self?.showCustomColorView(valueMode: .editExisting(key: key, value: value))
            }
            let duplicate = UIAction(title: OWSLocalizedString("BUTTON_DUPLICATE", comment: "Duplicate color."),
                                     image: UIImage(systemName: "plus.square.on.square")) { [weak self] _ in self?.duplicateValue(value) }
            let delete = UIAction(title: CommonStrings.deleteButton, image: UIImage(systemName: "trash"),
                                  attributes: .destructive) { [weak self] _ in self?.deleteCustomColor(key: key) }
            button.menu = UIMenu(children: [edit, duplicate, delete])
        }
        if selected {
            let isCustom: Bool = if case .custom = choice { true } else { false }
            let mark = UIImageView(image: UIImage(systemName: isCustom ? "pencil" : "checkmark"))
            mark.tintColor = .white
            mark.contentMode = .scaleAspectFit
            sample.addSubview(mark)
            mark.autoSetDimensions(to: .square(21))
            mark.autoCenterInSuperview()
        }
        button.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if self.currentSetting == choice, case .custom(let key, let value) = choice {
                self.showCustomColorView(valueMode: .editExisting(key: key, value: value))
            } else if self.currentSetting != choice {
                self.setNewValue(choice)
            }
        }, for: .primaryActionTriggered)
        return button
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in self?.updateTableContents() }
    }

    private func showCustomColorView(valueMode: CustomColorViewController.ValueMode) {
        if let sheet = navigationController?.sheetPresentationController {
            sheet.animateChanges { sheet.selectedDetentIdentifier = .large }
        }
        let viewController = CustomColorViewController(
            thread: thread,
            valueMode: valueMode,
            completion: { [weak self] (newValue: CustomChatColor) in
                guard let self else { return }
                let colorKey: CustomChatColor.Key
                switch valueMode {
                case .createNew:
                    colorKey = .generateRandom()
                case .editExisting(let key, value: _):
                    colorKey = key
                }
                SSKEnvironment.shared.databaseStorageRef.write { tx in
                    DependenciesBridge.shared.chatColorSettingStore.upsertCustomValue(
                        newValue,
                        for: colorKey,
                        tx: tx,
                    )
                }
                self.setNewValue(.custom(colorKey, newValue))
            },
        )
        self.navigationController?.pushViewController(viewController, animated: true)
    }

    private func deleteCustomColor(key: CustomChatColor.Key) {
        func deleteValue() {
            SSKEnvironment.shared.databaseStorageRef.write { tx in
                DependenciesBridge.shared.chatColorSettingStore.deleteCustomValue(
                    for: key,
                    tx: tx,
                )
            }
        }

        let usageCount = SSKEnvironment.shared.databaseStorageRef.read { tx in
            return DependenciesBridge.shared.chatColorSettingStore.usageCount(
                of: key,
                tx: tx,
            )
        }
        guard usageCount > 0 else {
            deleteValue()
            return
        }

        let message = String.localizedStringWithFormat(
            OWSLocalizedString(
                "CHAT_COLOR_SETTINGS_DELETE_ALERT_MESSAGE_%d",
                tableName: "PluralAware",
                comment: "Message for the 'delete chat color confirm alert' in the chat color settings view. Embeds: {{ the number of conversations that use this chat color }}.",
            ),
            usageCount,
        )
        let actionSheet = ActionSheetController(
            title: OWSLocalizedString(
                "CHAT_COLOR_SETTINGS_DELETE_ALERT_TITLE",
                comment: "Title for the 'delete chat color confirm alert' in the chat color settings view.",
            ),
            message: message,
        )

        actionSheet.addAction(ActionSheetAction(
            title: CommonStrings.deleteButton,
        ) { _ in
            deleteValue()
        })

        actionSheet.addAction(OWSActionSheets.cancelAction)
        presentActionSheet(actionSheet)
    }

    private func duplicateValue(_ oldValue: CustomChatColor) {
        let newValue = CustomChatColor(
            colorSetting: oldValue.colorSetting,
            creationTimestamp: NSDate.ows_millisecondTimeStamp(),
        )
        SSKEnvironment.shared.databaseStorageRef.write { tx in
            DependenciesBridge.shared.chatColorSettingStore.upsertCustomValue(
                newValue,
                for: .generateRandom(),
                tx: tx,
            )
        }
    }

    private func setNewValue(_ newValue: ChatColorSetting) {
        SSKEnvironment.shared.databaseStorageRef.write { tx in
            DependenciesBridge.shared.chatColorSettingStore.setChatColorSetting(
                newValue,
                for: thread,
                tx: tx,
            )
        }
        currentSetting = newValue
    }
}

private final class SwatchRing: UIView {
    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.width / 2
    }
}
