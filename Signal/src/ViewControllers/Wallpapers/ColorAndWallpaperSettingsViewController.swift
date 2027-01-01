//
// Copyright 2021 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

public import SignalServiceKit
public import SignalUI

public class ColorAndWallpaperSettingsViewController: OWSViewController, PreviewWallpaperDelegate {
    let thread: TSThread?
    public init(thread: TSThread? = nil) {
        self.thread = thread
        super.init()
        hidesBottomBarWhenPushed = true

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appearanceChanged(_:)),
            name: WallpaperStore.wallpaperDidChangeNotification,
            object: nil,
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appearanceChanged(_:)),
            name: ChatColorSettingStore.chatColorsDidChangeNotification,
            object: nil,
        )
    }

    var showsAllWallpapers: Bool { false }
    var isPersonalization: Bool { false }
    var photoPickerCard: UIButton? { nil }

    let scroll = UIScrollView()
    let sections = UIStackView()
    private let grid = UIStackView()
    private let colorStrip = UIScrollView()
    private let colorRow = UIStackView()
    private var swatches: [(ChatColorSetting, ChatColorTile)] = []
    private var customChoices: [ChatColorSetting] = []
    private var pendingColorReveal: UIButton?
    private var isDimmed = false
    private var hasWallpaper = false
    private var savingWallpaper = false

    override public func viewDidLoad() {
        super.viewDidLoad()
        title = OWSLocalizedString("COLOR_AND_WALLPAPER_SETTINGS_TITLE", comment: "Title for the color & wallpaper settings view.")
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = .Signal.groupedBackground
        sections.axis = .vertical
        sections.spacing = 8
        sections.translatesAutoresizingMaskIntoConstraints = false
        installWallpaperSections()

        grid.axis = .vertical
        grid.spacing = 12
        let paper = OWSLocalizedString("CHAT_TOOL_WALLPAPER", comment: "Chat wallpaper menu.")
        if showsAllWallpapers {
            title = paper
        } else {
            addHeading(paper, link: CommonStrings.seeAllButton) { [weak self] in
                self?.showWallpapers()
            }
        }
        sections.addArrangedSubview(grid)
        sections.setCustomSpacing(24, after: grid)
        if !showsAllWallpapers && !isPersonalization {
            let color = OWSLocalizedString("CHAT_TOOL_COLOR", comment: "Chat color menu.")
            addHeading(color, symbol: "slider.horizontal.3") { [weak self] in self?.showColors() }
            configureColors()
        }
        refreshAppearance()
    }

    func installWallpaperSections() {
        view.addSubview(scroll)
        scroll.autoPinEdgesToSuperviewEdges()
        scroll.alwaysBounceVertical = true
        scroll.contentInsetAdjustmentBehavior = .automatic
        setContentScrollView(scroll, for: .top)
        if #available(iOS 26, *) { scroll.topEdgeEffect.style = .soft }

        let content = scroll.contentLayoutGuide
        let safe = view.safeAreaLayoutGuide
        let wrapper = UIView()
        wrapper.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(wrapper)
        wrapper.addSubview(sections)
        let preferred = sections.widthAnchor.constraint(equalTo: safe.widthAnchor, constant: -32)
        preferred.priority = .defaultHigh
        NSLayoutConstraint.activate([
            wrapper.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            wrapper.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            wrapper.topAnchor.constraint(equalTo: content.topAnchor),
            wrapper.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            wrapper.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            sections.topAnchor.constraint(equalTo: wrapper.topAnchor, constant: 8),
            sections.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor, constant: -28),
            sections.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            sections.widthAnchor.constraint(lessThanOrEqualToConstant: 540),
            sections.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, constant: -32),
            preferred,
        ])
    }

    func showPreview(_ mode: PreviewWallpaperViewController.Mode) {
        guard presentedViewController == nil else { return }
        let preview = PreviewWallpaperViewController(mode: mode, thread: thread, delegate: self)
        presentFullScreen(UINavigationController(rootViewController: preview), animated: true)
    }

    func previewWallpaperDidCancel(_ vc: PreviewWallpaperViewController) {
        vc.dismiss(animated: true)
    }

    func previewWallpaperDidComplete(_ vc: PreviewWallpaperViewController) {
        vc.dismiss(animated: true) { [weak self] in
            guard let self, self.showsAllWallpapers, self.navigationController?.topViewController === self else { return }
            self.navigationController?.popViewController(animated: true)
        }
    }

    private func showWallpapers() {
        navigationController?.pushViewController(SetWallpaperViewController(thread: thread), animated: true)
    }

    func addHeading(_ text: String, symbol: String? = nil, link: String? = nil, action: (() -> Void)? = nil) {
        let label = UILabel()
        label.font = .preferredFont(forTextStyle: .title3).semibold()
        label.adjustsFontForContentSizeCategory = true
        label.text = text
        label.textColor = .Signal.label
        label.numberOfLines = 0
        label.accessibilityTraits = .header
        let row = UIStackView(arrangedSubviews: [label])
        row.alignment = .center
        row.spacing = 8
        if let action {
            let button = UIButton(type: .system)
            var config: UIButton.Configuration
            if #available(iOS 26, *), link != nil {
                config = .glass()
            } else {
                config = .tinted()
                config.baseBackgroundColor = .secondaryLabel
            }
            config.cornerStyle = .capsule
            config.baseForegroundColor = .label
            config.imagePadding = 4
            config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            if let link {
                config.title = link
                config.image = UIImage(systemName: "chevron.forward")
                config.imagePlacement = .trailing
                config.contentInsets = .init(top: 6, leading: 12, bottom: 6, trailing: 12)
                config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { input in
                    var result = input
                    result.font = .preferredFont(forTextStyle: .subheadline)
                    return result
                }
            } else if let symbol {
                config.image = UIImage(systemName: symbol)
                config.contentInsets = .zero
                button.accessibilityLabel = text
                button.widthAnchor.constraint(equalToConstant: 44).isActive = true
            }
            button.configuration = config
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            button.addAction(UIAction { _ in action() }, for: .primaryActionTriggered)
            row.addArrangedSubview(button)
            if link != nil { button.widthAnchor.constraint(lessThanOrEqualTo: row.widthAnchor, multiplier: 0.56).isActive = true }
        }
        sections.addArrangedSubview(row)
        sections.setCustomSpacing(12, after: row)
    }

    private func configureColors() {
        colorStrip.showsHorizontalScrollIndicator = false
        colorStrip.scrollsToTop = false
        colorStrip.contentInsetAdjustmentBehavior = .never
        colorStrip.backgroundColor = .Signal.secondaryGroupedBackground
        colorStrip.layer.cornerCurve = .continuous
        colorStrip.layer.cornerRadius = 20
        colorStrip.isDirectionalLockEnabled = true
        colorStrip.contentInset = UIEdgeInsets(hMargin: 12, vMargin: 0)
        colorStrip.heightAnchor.constraint(equalToConstant: 76).isActive = true
        sections.addArrangedSubview(colorStrip)
        sections.setCustomSpacing(24, after: colorStrip)
        colorRow.alignment = .center
        colorRow.spacing = 8
        colorRow.translatesAutoresizingMaskIntoConstraints = false
        colorStrip.addSubview(colorRow)
        let content = colorStrip.contentLayoutGuide
        NSLayoutConstraint.activate([
            colorRow.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            colorRow.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            colorRow.topAnchor.constraint(equalTo: content.topAnchor),
            colorRow.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            colorRow.heightAnchor.constraint(equalTo: colorStrip.frameLayoutGuide.heightAnchor),
        ])
    }

    private func updateColors(custom: [ChatColorSetting]) {
        customChoices = custom
        colorRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        swatches.removeAll()
        var choices: [ChatColorSetting] = [.auto]
        choices.append(contentsOf: custom)
        choices.append(contentsOf: PaletteChatColor.allCases.map { ChatColorSetting.builtIn($0) })
        for choice in choices {
            let button = ChatColorTile(frame: .zero)
            button.autoSetDimensions(to: CGSize(width: 60, height: 52))
            button.layer.cornerCurve = .continuous
            button.layer.cornerRadius = 16
            button.layer.borderColor = UIColor.systemBlue.resolvedColor(with: traitCollection).cgColor
            if let setting = choice.constantColor {
                let tile = UIView()
                tile.clipsToBounds = true
                tile.layer.cornerRadius = 12
                tile.layer.cornerCurve = .continuous
                tile.isUserInteractionEnabled = false
                button.addSubview(tile)
                tile.autoPinEdgesToSuperviewEdges(with: UIEdgeInsets(hMargin: 4, vMargin: 4))
                let swatch = ColorOrGradientSwatchView(setting: setting, shapeMode: .rectangle)
                swatch.isUserInteractionEnabled = false
                swatch.isAccessibilityElement = false
                tile.addSubview(swatch)
                swatch.autoPinEdgesToSuperviewEdges()
                let mark = button.selectionMark
                mark.preferredSymbolConfiguration = UIImage.SymbolConfiguration(paletteColors: [.black, .white])
                mark.isUserInteractionEnabled = false
                button.addSubview(mark)
                mark.autoCenterInSuperview()
                button.accessibilityLabel = setting.asValue.asChatUIElementTintColor().accessibilityName
            } else {
                button.setImage(UIImage(systemName: "wand.and.stars"), for: .normal)
                button.backgroundColor = .Signal.groupedBackground
                button.accessibilityLabel = OWSLocalizedString("CHAT_MENU_AUTO", comment: "Automatic chat color.")
            }
            button.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                UISelectionFeedbackGenerator().selectionChanged()
                SSKEnvironment.shared.databaseStorageRef.asyncWrite { [thread = self.thread] tx in
                    DependenciesBridge.shared.chatColorSettingStore.setChatColorSetting(choice, for: thread, tx: tx)
                }
            }, for: .primaryActionTriggered)
            colorRow.addArrangedSubview(button)
            swatches.append((choice, button))
        }
    }

    func showColors() {
        guard presentedViewController == nil else { return }
        let picker = SSKEnvironment.shared.databaseStorageRef.read { tx in
            ChatColorViewController.load(thread: thread, tx: tx)
        }
        picker.navigationItem.largeTitleDisplayMode = .never
        navigationController?.pushViewController(picker, animated: true)
    }

    override public func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard let button = pendingColorReveal, colorStrip.bounds.width > 0, button.bounds.width > 0 else { return }
        pendingColorReveal = nil
        colorStrip.scrollRectToVisible(button.convert(button.bounds, to: colorStrip), animated: false)
    }

    override public func themeDidChange() {
        super.themeDidChange()
        if isViewLoaded { refreshAppearance() }
    }

    @objc
    private func appearanceChanged(_ notification: Notification) {
        guard isViewLoaded, notification.object == nil || (notification.object as? String) == thread?.uniqueId else { return }
        refreshAppearance()
    }

    private func refreshAppearance() {
        let store = DependenciesBridge.shared
        let (choice, previews, custom) = SSKEnvironment.shared.databaseStorageRef.read { tx in
            let current = store.wallpaperStore.fetchWallpaperForRendering(for: thread?.uniqueId, tx: tx)
            hasWallpaper = current != nil
            isDimmed = store.wallpaperStore.fetchDimInDarkModeForRendering(for: thread?.uniqueId, tx: tx)
            var featured: [Wallpaper?] = [
                .ceruleanGradient, .roseGradient, .aquamarineGradient,
                .bisqueGradient, .violet, .woodsmokeGradient,
                .blueGradient, .coralGradient, .tropicalGradient,
            ]
            if showsAllWallpapers {
                featured = Wallpaper.defaultWallpapers.map { Optional.some($0) }
                if current == .photo { featured.append(.photo) }
            } else if let current, !featured.contains(current) {
                featured[0] = current
            }
            let cards = featured.map { paper in
                let color = store.chatColorSettingStore.resolvedChatColor(for: thread, previewWallpaper: paper, tx: tx)
                let builder: WallpaperViewBuilder?
                if paper == current {
                    builder = Wallpaper.viewBuilder(for: thread, tx: tx)
                } else if let paper {
                    builder = Wallpaper.viewBuilder(for: paper, customPhoto: { nil }, shouldDimInDarkTheme: isDimmed)
                } else {
                    builder = nil
                }
                return (paper, builder, color, paper == current)
            }
            let custom: [ChatColorSetting] = (showsAllWallpapers || isPersonalization) ? [] : store.chatColorSettingStore.fetchCustomValues(tx: tx).map {
                ChatColorSetting.custom($0.key, $0.value)
            }
            return (store.chatColorSettingStore.chatColorSetting(for: thread, tx: tx), cards, custom)
        }
        if !isPersonalization && !showsAllWallpapers {
            navigationItem.rightBarButtonItem = makeOptionsMenu()
        }
        grid.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let photoCard = photoPickerCard
        let offset = photoCard == nil ? 0 : 1
        for start in stride(from: 0, to: previews.count + offset, by: 3) {
            let row = UIStackView()
            row.spacing = 12
            row.distribution = .fillEqually
            grid.addArrangedSubview(row)
            if start == 0, let photoCard {
                photoCard.removeFromSuperview()
                row.addArrangedSubview(photoCard)
            }
            for (paper, builder, color, selected) in previews.dropFirst(max(0, start - offset)).prefix(3 - row.arrangedSubviews.count) {
                let card = ChatStyleCard(builder: builder, color: color, selected: selected, dim: isDimmed)
                if paper == .photo {
                    card.accessibilityLabel = OWSLocalizedString("CHAT_MENU_PHOTO", comment: "Photo wallpaper.")
                } else if paper == nil {
                    card.accessibilityLabel = OWSLocalizedString("CHAT_MENU_NONE", comment: "No wallpaper.")
                } else {
                    card.accessibilityLabel = paper?.asColorOrGradientSetting?.asValue.asChatUIElementTintColor().accessibilityName
                }
                card.addAction(UIAction { [weak self] _ in
                    guard let self else { return }
                    if self.showsAllWallpapers || self.isPersonalization {
                        if case .customPhoto(let image, _)? = builder {
                            self.showPreview(.photo(selectedPhoto: image))
                        } else if let paper, paper != .photo {
                            self.showPreview(.preset(selectedWallpaper: paper))
                        }
                    } else if let paper, !selected {
                        self.chooseWallpaper(paper)
                    } else {
                        self.showWallpapers()
                    }
                }, for: .primaryActionTriggered)
                row.addArrangedSubview(card)
            }
            while row.arrangedSubviews.count < 3 { row.addArrangedSubview(UIView()) }
        }
        guard !showsAllWallpapers, !isPersonalization else { return }
        let previous = swatches.first(where: { $0.1.accessibilityTraits.contains(.selected) })?.0
        let changed = swatches.isEmpty || customChoices != custom ||
            customChoices.map(\.constantColor) != custom.map(\.constantColor)
        if changed { updateColors(custom: custom) }
        for (setting, button) in swatches {
            if setting == choice && (changed || choice != previous) { pendingColorReveal = button }
            button.layer.borderColor = UIColor.systemBlue.resolvedColor(with: traitCollection).cgColor
            button.layer.borderWidth = choice == setting ? 2 : 0
            button.selectionMark.isHidden = choice != setting
            button.accessibilityTraits = choice == setting ? [.button, .selected] : .button
        }
    }

    private func chooseWallpaper(_ wallpaper: Wallpaper) {
        guard !savingWallpaper, wallpaper != .photo else { return }
        savingWallpaper = true
        grid.isUserInteractionEnabled = false
        Task { [weak self] in
            guard let self else { return }
            defer {
                self.savingWallpaper = false
                self.grid.isUserInteractionEnabled = true
            }
            do {
                try await DependenciesBridge.shared.wallpaperStore.setBuiltIn(wallpaper, for: self.thread)
                UISelectionFeedbackGenerator().selectionChanged()
            } catch {
                OWSActionSheets.showErrorAlert(message: error.localizedDescription)
            }
        }
    }

    private func makeOptionsMenu() -> UIBarButtonItem {
        let colorTitle = thread == nil
            ? OWSLocalizedString("WALLPAPER_SETTINGS_RESET_DEFAULT_CHAT_COLORS", comment: "Reset global chat colors.")
            : OWSLocalizedString("WALLPAPER_SETTINGS_RESET_CONVERSATION_CHAT_COLOR", comment: "Reset conversation color.")
        let wallpaperTitle = thread == nil
            ? OWSLocalizedString("WALLPAPER_SETTINGS_RESET_GLOBAL_WALLPAPER", comment: "Reset global wallpaper.")
            : OWSLocalizedString("WALLPAPER_SETTINGS_RESET_CONVERSATION_WALLPAPER", comment: "Reset conversation wallpaper.")
        var actions: [UIAction] = []
        if hasWallpaper {
            let dim = isDimmed
            actions.append(UIAction(
                title: OWSLocalizedString("WALLPAPER_SETTINGS_DIM_WALLPAPER", comment: "Dim wallpaper in dark mode."),
                image: UIImage(systemName: "moon"),
                state: dim ? .on : .off,
            ) { [weak self] _ in self?.updateWallpaperDimming(!dim) })
        }
        actions.append(contentsOf: [
            UIAction(title: colorTitle, image: UIImage(systemName: "paintpalette"), attributes: .destructive) { [weak self] _ in
                guard let self else { return }
                if self.thread == nil { self.didPressResetGlobalChatColors() } else { self.didPressResetConversationChatColor() }
            },
            UIAction(title: wallpaperTitle, image: UIImage(systemName: "photo"), attributes: .destructive) { [weak self] _ in
                guard let self else { return }
                if self.thread == nil { self.didPressResetGlobalWallpapers() } else { self.didPressResetConversationWallpaper() }
            },
        ])
        let item = UIBarButtonItem.contextMenuButton(actions: actions)
        item.accessibilityLabel = OWSLocalizedString("CHAT_TOOL_OPTIONS", comment: "Additional chat appearance options.")
        return item
    }

    private func updateWallpaperDimming(_ dim: Bool) {
        let threadId = thread?.uniqueId
        SSKEnvironment.shared.databaseStorageRef.asyncWrite { tx in
            DependenciesBridge.shared.wallpaperStore.setDimInDarkMode(dim, for: threadId, tx: tx)
        }
    }

    // MARK: - Reset Wallpapers

    func didPressResetConversationWallpaper() {
        owsAssertDebug(thread != nil)

        OWSActionSheets.showConfirmationAlert(
            title: OWSLocalizedString(
                "WALLPAPER_SETTINGS_CLEAR_WALLPAPER_CHAT_CONFIRMATION",
                comment: "Confirmation dialog when clearing the wallpaper for a specific chat.",
            ),
            proceedTitle: OWSLocalizedString(
                "WALLPAPER_SETTINGS_CLEAR_WALLPAPER",
                comment: "Clear wallpaper action in wallpaper settings view.",
            ),
            proceedStyle: .destructive,
        ) { _ in
            self.resetWallpaper()
        }
    }

    func didPressResetGlobalWallpapers() {
        let actionSheet = ActionSheetController(
            title: OWSLocalizedString(
                "WALLPAPER_SETTINGS_RESET_WALLPAPERS_CONFIRMATION_TITLE",
                comment: "Title of confirmation dialog when resetting the global wallpaper settings.",
            ),
            message: OWSLocalizedString(
                "WALLPAPER_SETTINGS_RESET_WALLPAPERS_CONFIRMATION_MESSAGE",
                comment: "Message of confirmation dialog when resetting the global wallpaper settings.",
            ),
        )

        actionSheet.addAction(ActionSheetAction(
            title: OWSLocalizedString(
                "WALLPAPER_SETTINGS_RESET_DEFAULT_WALLPAPER",
                comment: "Label for 'reset default wallpaper' action in the global wallpaper settings.",
            ),
        ) { [weak self] _ in
            self?.resetWallpaper()
        })

        actionSheet.addAction(ActionSheetAction(
            title: OWSLocalizedString(
                "WALLPAPER_SETTINGS_RESET_ALL_WALLPAPERS",
                comment: "Label for 'reset all wallpapers' action in the global wallpaper settings.",
            ),
        ) { [weak self] _ in
            self?.resetAllWallpapers()
        })

        actionSheet.addAction(OWSActionSheets.cancelAction)

        presentActionSheet(actionSheet)
    }

    func resetWallpaper() {
        let thread = self.thread
        Task {
            do {
                let wallpaperStore = DependenciesBridge.shared.wallpaperStore
                let onInsert = { [wallpaperStore] (tx: DBWriteTransaction) -> Void in
                    wallpaperStore.reset(for: thread, tx: tx)
                }

                if let thread {
                    try await DependenciesBridge.shared.wallpaperImageStore.setWallpaperImage(nil, for: thread, onInsert: onInsert)
                } else {
                    try await DependenciesBridge.shared.wallpaperImageStore.setGlobalThreadWallpaperImage(nil, onInsert: onInsert)
                }
            } catch {
                owsFailDebug("Failed to clear wallpaper with error: \(error)")
                await MainActor.run {
                    OWSActionSheets.showErrorAlert(
                        message: OWSLocalizedString(
                            "WALLPAPER_SETTINGS_FAILED_TO_CLEAR",
                            comment: "An error indicating to the user that we failed to clear the wallpaper.",
                        ),
                    )
                }
            }
        }
    }

    private func resetAllWallpapers() {
        let db = DependenciesBridge.shared.db
        let wallpaperStore = DependenciesBridge.shared.wallpaperStore
        let wallpaperImageStore = DependenciesBridge.shared.wallpaperImageStore
        db.write { tx in
            wallpaperStore.resetAll(tx: tx)
            wallpaperImageStore.resetAllWallpaperImages(tx: tx)
        }
    }

    // MARK: - Reset Chat Colors

    func didPressResetConversationChatColor() {
        owsAssertDebug(thread != nil)

        OWSActionSheets.showConfirmationAlert(
            title: OWSLocalizedString(
                "WALLPAPER_SETTINGS_CLEAR_CHAT_COLOR_CHAT_CONFIRMATION",
                comment: "Confirmation dialog when clearing the chat color for a specific chat.",
            ),
            proceedTitle: OWSLocalizedString(
                "WALLPAPER_SETTINGS_CLEAR_CHAT_COLOR",
                comment: "Clear chat color action in wallpaper settings view.",
            ),
            proceedStyle: .destructive,
        ) { _ in
            self.resetChatColor()
        }
    }

    func didPressResetGlobalChatColors() {
        let actionSheet = ActionSheetController(
            title: OWSLocalizedString(
                "WALLPAPER_SETTINGS_RESET_CHAT_COLORS_CONFIRMATION_TITLE",
                comment: "Title of confirmation dialog when resetting the global wallpaper settings.",
            ),
            message: OWSLocalizedString(
                "WALLPAPER_SETTINGS_RESET_CHAT_COLORS_CONFIRMATION_MESSAGE",
                comment: "Message of confirmation dialog when resetting the global wallpaper settings.",
            ),
        )

        actionSheet.addAction(ActionSheetAction(
            title: OWSLocalizedString(
                "WALLPAPER_SETTINGS_RESET_DEFAULT_CHAT_COLOR",
                comment: "Label for 'reset default chat color' action in the global wallpaper settings.",
            ),
        ) { [weak self] _ in
            self?.resetChatColor()
        })

        actionSheet.addAction(ActionSheetAction(
            title: OWSLocalizedString(
                "WALLPAPER_SETTINGS_RESET_ALL_CHAT_COLORS",
                comment: "Label for 'reset all chat colors' action in the global wallpaper settings.",
            ),
        ) { [weak self] _ in
            self?.resetAllChatColors()
        })

        actionSheet.addAction(OWSActionSheets.cancelAction)

        presentActionSheet(actionSheet)
    }

    func resetChatColor() {
        SSKEnvironment.shared.databaseStorageRef.asyncWrite { [thread] tx in
            DependenciesBridge.shared.chatColorSettingStore.setChatColorSetting(
                .auto,
                for: thread,
                tx: tx,
            )
        }
    }

    private func resetAllChatColors() {
        SSKEnvironment.shared.databaseStorageRef.asyncWrite { tx in
            DependenciesBridge.shared.chatColorSettingStore.resetAllSettings(tx: tx)
        }
    }
}

private final class ChatColorTile: UIButton {
    let selectionMark = UIImageView(image: UIImage(systemName: "checkmark.circle.fill"))
}

class AppearanceChoiceButton: UIButton {
    private let mark = UIImageView(image: UIImage(systemName: "checkmark.circle.fill"))
    private let insetRing = CALayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        clipsToBounds = true
        layer.cornerRadius = 16
        layer.cornerCurve = .continuous
        insetRing.cornerCurve = .continuous
        insetRing.cornerRadius = 14
        insetRing.borderWidth = 2
        insetRing.zPosition = 1
        layer.addSublayer(insetRing)
        mark.layer.zPosition = 2
        mark.backgroundColor = .white
        mark.layer.cornerRadius = 10
        mark.clipsToBounds = true
        mark.preferredSymbolConfiguration = UIImage.SymbolConfiguration(paletteColors: [.white, .systemBlue])
        mark.contentMode = .scaleAspectFit
        mark.isAccessibilityElement = false
        addSubview(mark)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isSelected: Bool {
        didSet { setNeedsLayout() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        accessibilityTraits = isSelected ? [.button, .selected] : .button
        layer.borderWidth = isSelected ? 2 : (traitCollection.accessibilityContrast == .high ? 1 : 0.5)
        layer.borderColor = (isSelected ? UIColor.systemBlue : UIColor.separator).resolvedColor(with: traitCollection).cgColor
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        mark.frame = CGRect(x: rtl ? 8 : bounds.width - 28, y: 8, width: 20, height: 20)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let contrast = traitCollection.userInterfaceStyle == .dark ? UIColor.black : UIColor.white
        insetRing.borderColor = contrast.withAlphaComponent(0.85).cgColor
        insetRing.cornerRadius = max(0, layer.cornerRadius - 2)
        insetRing.frame = bounds.insetBy(dx: 2, dy: 2)
        insetRing.isHidden = !isSelected
        CATransaction.commit()
        mark.isHidden = !isSelected
        bringSubviewToFront(mark)
    }

    override var isHighlighted: Bool {
        didSet { layer.opacity = isHighlighted ? 0.84 : 1 }
    }
}

final class ChatStyleCard: AppearanceChoiceButton {
    private let incoming = UIView()
    private let reply = UIView()
    private let followUp = UIView()

    static func applyIncomingFill(to bubble: UIView, wallpaper: Bool, dim: Bool) {
        let fill = ConversationStyle.bubbleChatColorIncoming(
            hasWallpaper: wallpaper,
            shouldDimWallpaperInDarkMode: dim,
            isDarkThemeEnabled: Theme.isDarkThemeEnabled,
        )
        switch fill {
        case .blur(let effect):
            let material = UIVisualEffectView(effect: effect)
            bubble.addSubview(material)
            material.autoPinEdgesToSuperviewEdges()
            bubble.layer.borderColor = UIColor.white.withAlphaComponent(0.24).cgColor
            bubble.layer.borderWidth = 0.5
        case .solidColor(let color):
            bubble.backgroundColor = color
        default:
            bubble.backgroundColor = .Signal.background
        }
    }

    init(builder: WallpaperViewBuilder?, color: ColorOrGradientSetting, selected: Bool, dim: Bool) {
        super.init(frame: .zero)
        isSelected = selected
        backgroundColor = .Signal.background
        heightAnchor.constraint(equalTo: widthAnchor, multiplier: 1.34).isActive = true
        if let background = builder?.build().asPreviewView() {
            background.isUserInteractionEnabled = false
            addSubview(background)
            background.autoPinEdgesToSuperviewEdges()
        }
        Self.applyIncomingFill(to: incoming, wallpaper: builder != nil, dim: dim)
        for bubble in [incoming, reply, followUp] {
            bubble.isUserInteractionEnabled = false
            bubble.clipsToBounds = true
            bubble.layer.cornerCurve = .continuous
            addSubview(bubble)
        }
        for bubble in [reply, followUp] {
            let fill = ColorOrGradientSwatchView(setting: color, shapeMode: .rectangle)
            fill.isAccessibilityElement = false
            bubble.addSubview(fill)
            fill.autoPinEdgesToSuperviewEdges()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Scale a 390 pt chat using the conversation gutter and grouped corner radii.
        let scale = bounds.width / 390
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let top = (bounds.height - 172 * scale) * 0.58
        func place(_ bubble: UIView, width: CGFloat, height: CGFloat, y: CGFloat, incoming: Bool) {
            let x = incoming != rtl ? 16 : 390 - 16 - width
            bubble.frame = CGRect(x: x * scale, y: top + y * scale, width: width * scale, height: height * scale)
            bubble.layer.cornerRadius = 18 * scale
        }
        place(incoming, width: 212, height: 60, y: 0, incoming: true)
        place(reply, width: 244, height: 60, y: 68, incoming: false)
        place(followUp, width: 136, height: 40, y: 132, incoming: false)
        reply.layer.maskedCorners = rtl ? [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMaxXMaxYCorner]
            : [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner]
        followUp.layer.maskedCorners = rtl ? [.layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            : [.layerMinXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
    }
}
