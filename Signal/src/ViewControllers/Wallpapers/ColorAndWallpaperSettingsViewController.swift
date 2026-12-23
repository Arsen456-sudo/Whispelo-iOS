//
// Copyright 2021 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

public import SignalServiceKit
public import SignalUI

public class ColorAndWallpaperSettingsViewController: OWSViewController {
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

    private var wallpaperViewBuilder: WallpaperViewBuilder?

    private enum Tool { case color, wallpaper }

    private let wallpaperHost = UIView()
    private let conversation = UIScrollView()
    private let controls = UIStackView()
    private let colorButton = AppearanceMenuButton(frame: .zero)
    private let wallpaperButton = AppearanceMenuButton(frame: .zero)
    private var messages: MockConversationView?
    private var isDimmed = false
    private var previousViewport = CGSize.zero
    private var needsBottomAlignment = true

    override public func viewDidLoad() {
        super.viewDidLoad()
        title = OWSLocalizedString("COLOR_AND_WALLPAPER_SETTINGS_TITLE", comment: "Title for the color & wallpaper settings view.")
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = .Signal.background
        wallpaperHost.isUserInteractionEnabled = false
        view.addSubview(wallpaperHost)
        wallpaperHost.autoPinEdgesToSuperviewEdges()

        conversation.contentInsetAdjustmentBehavior = .never
        conversation.alwaysBounceVertical = true
        conversation.showsVerticalScrollIndicator = false
        view.addSubview(conversation)
        conversation.autoPinEdgesToSuperviewEdges()
        setContentScrollView(conversation, for: .top)
        setContentScrollView(conversation, for: .bottom)
        configureControls()
        refreshAppearance()
    }

    private func configureControls() {
        controls.distribution = .fillEqually
        controls.spacing = 12
        controls.addArrangedSubview(colorButton)
        controls.addArrangedSubview(wallpaperButton)
        colorButton.addAction(UIAction { [weak self] _ in self?.showMenu(.color) }, for: .primaryActionTriggered)
        wallpaperButton.addAction(UIAction { [weak self] _ in self?.showMenu(.wallpaper) }, for: .primaryActionTriggered)
        controls.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controls)
        let safe = view.safeAreaLayoutGuide
        let fullWidth = controls.widthAnchor.constraint(equalTo: safe.widthAnchor, constant: -32)
        fullWidth.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            controls.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            controls.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -10),
            controls.heightAnchor.constraint(greaterThanOrEqualToConstant: 64),
            controls.widthAnchor.constraint(lessThanOrEqualToConstant: 560),
            controls.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, constant: -32),
            fullWidth,
        ])
        if #available(iOS 26, *) {
            conversation.topEdgeEffect.style = .soft
            conversation.bottomEdgeEffect.style = .soft
            let interaction = UIScrollEdgeElementContainerInteraction()
            interaction.edge = .bottom
            interaction.scrollView = conversation
            controls.addInteraction(interaction)
        }
    }

    private func showMenu(_ tool: Tool) {
        guard presentedViewController == nil else { return }
        let picker: UIViewController = SSKEnvironment.shared.databaseStorageRef.read { tx in
            switch tool {
            case .color: return ChatColorViewController.load(thread: thread, tx: tx)
            case .wallpaper: return SetWallpaperViewController.load(thread: thread, tx: tx)
            }
        }
        picker.navigationItem.largeTitleDisplayMode = .never
        picker.navigationItem.rightBarButtonItem = .doneButton(dismissingFrom: picker)
        let navigation = OWSNavigationController(rootViewController: picker)
        navigation.modalPresentationStyle = .pageSheet
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.largestUndimmedDetentIdentifier = .medium
            sheet.prefersGrabberVisible = true
            sheet.prefersEdgeAttachedInCompactHeight = true
            sheet.prefersScrollingExpandsWhenScrolledToEdge = false
        }
        present(navigation, animated: true)
    }

    override public func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard let messages else { return }
        let safe = view.safeAreaInsets
        let width = conversation.bounds.width - safe.left - safe.right
        let bottom = view.bounds.maxY - controls.frame.minY + 16
        let top = safe.top + 12
        guard width > 0, conversation.bounds.height > top + bottom else { return }

        // Content height is the sum of the measured conversation cells. Never
        // constrain the message stack to the visible height of the scroll view.
        let oldBottom = conversation.contentSize.height - conversation.bounds.height + conversation.contentInset.bottom
        let followBottom = needsBottomAlignment || conversation.contentOffset.y >= oldBottom - 1
        if messages.bounds.width != width { messages.bounds.size.width = width }
        let height = messages.measuredContentHeight
        guard height > 0 else { return }
        let size = CGSize(width: conversation.bounds.width, height: height)
        let insets = UIEdgeInsets(top: top, left: 0, bottom: bottom, right: 0)
        let frame = CGRect(x: safe.left, y: 0, width: width, height: height)
        guard needsBottomAlignment || messages.frame != frame || conversation.contentSize != size ||
              conversation.contentInset != insets || previousViewport != conversation.bounds.size else { return }
        previousViewport = conversation.bounds.size
        needsBottomAlignment = false
        messages.frame = frame
        conversation.contentSize = size
        conversation.contentInset = insets
        guard !conversation.isDragging, !conversation.isDecelerating else { return }
        let end = max(-top, height - conversation.bounds.height + bottom)
        let offset = followBottom ? end : min(end, max(-top, conversation.contentOffset.y))
        conversation.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
    }

    override public func themeDidChange() {
        super.themeDidChange()
        if isViewLoaded { refreshAppearance() }
    }

    override public func contentSizeCategoryDidChange() {
        super.contentSizeCategoryDidChange()
        if isViewLoaded { refreshAppearance() }
    }

    @objc
    private func appearanceChanged(_ notification: Notification) {
        guard isViewLoaded, notification.object == nil || (notification.object as? String) == thread?.uniqueId else { return }
        refreshAppearance(reloadWallpaper: notification.name == WallpaperStore.wallpaperDidChangeNotification)
    }

    private func refreshAppearance(reloadWallpaper: Bool = true) {
        let store = DependenciesBridge.shared
        let color = SSKEnvironment.shared.databaseStorageRef.read { tx in
            if reloadWallpaper {
                wallpaperViewBuilder = Wallpaper.viewBuilder(for: thread, tx: tx)
                isDimmed = store.wallpaperStore.fetchDimInDarkModeForRendering(for: thread?.uniqueId, tx: tx)
            }
            return store.chatColorSettingStore.resolvedChatColor(for: thread, tx: tx)
        }
        if reloadWallpaper || messages == nil {
            wallpaperHost.subviews.forEach { $0.removeFromSuperview() }
            if let wallpaper = wallpaperViewBuilder?.build().asPreviewView() {
                wallpaperHost.addSubview(wallpaper)
                wallpaper.autoPinEdgesToSuperviewEdges()
            }
            navigationItem.rightBarButtonItem = makeOptionsMenu()
            messages?.removeFromSuperview()
            let model = MockConversationView.MockModel(items: [
                .date,
                .incoming(text: OWSLocalizedString("CHAT_DEMO_WINTER_1", comment: "Sample message in the chat preview.")),
                .outgoing(text: OWSLocalizedString("CHAT_DEMO_WINTER_2", comment: "Sample message in the chat preview.")),
                .incoming(text: OWSLocalizedString("CHAT_DEMO_WINTER_3", comment: "Sample message in the chat preview.")),
                .outgoing(text: OWSLocalizedString("CHAT_DEMO_WINTER_4", comment: "Sample message in the chat preview.")),
                .incoming(text: OWSLocalizedString("CHAT_DEMO_WINTER_5", comment: "Sample message in the chat preview.")),
                .outgoing(text: OWSLocalizedString("CHAT_DEMO_WINTER_6", comment: "Sample message in the chat preview.")),
                .incoming(text: OWSLocalizedString("CHAT_DEMO_WINTER_7", comment: "Sample message in the chat preview.")),
                .outgoing(text: OWSLocalizedString("CHAT_DEMO_WINTER_8", comment: "Sample message in the chat preview.")),
                .incoming(text: OWSLocalizedString("CHAT_DEMO_WINTER_9", comment: "Sample message in the chat preview.")),
                .outgoing(text: OWSLocalizedString("CHAT_DEMO_WINTER_10", comment: "Sample message in the chat preview.")),
                .incoming(text: OWSLocalizedString("CHAT_DEMO_WINTER_11", comment: "Sample message in the chat preview.")),
                .outgoing(text: OWSLocalizedString("CHAT_DEMO_WINTER_12", comment: "Sample message in the chat preview.")),
                .incoming(text: OWSLocalizedString("CHAT_DEMO_WINTER_13", comment: "Sample message in the chat preview.")),
                .outgoing(text: OWSLocalizedString("CHAT_DEMO_WINTER_14", comment: "Sample message in the chat preview.")),
                .incoming(text: OWSLocalizedString("CHAT_DEMO_WINTER_15", comment: "Sample message in the chat preview.")),
                .outgoing(text: OWSLocalizedString("CHAT_DEMO_WINTER_16", comment: "Sample message in the chat preview.")),
                .incoming(text: OWSLocalizedString("CHAT_PREVIEW_HELLO", comment: "First sample message in a chat preview.")),
                .outgoing(text: OWSLocalizedString("CHAT_PREVIEW_REPLY", comment: "Example reply in a chat preview.")),
                .incoming(text: OWSLocalizedString("CHAT_APPEARANCE_SAMPLE_IN", comment: "Example incoming message in the chat preview.")),
                .outgoing(text: OWSLocalizedString("CHAT_APPEARANCE_SAMPLE_OUT", comment: "Example reply in the chat preview.")),
                .incoming(text: OWSLocalizedString("CHAT_PREVIEW_MEETING", comment: "Sample meeting place in the chat preview.")),
                .outgoing(text: OWSLocalizedString("CHAT_PREVIEW_END", comment: "Last sample message in the chat preview.")),
            ])
            let preview = MockConversationView(model: model, hasWallpaper: wallpaperViewBuilder != nil,
                                               customChatColor: color, wallpaperThreadId: thread?.uniqueId)
            preview.delegate = self
            preview.isUserInteractionEnabled = false
            if messages == nil { needsBottomAlignment = true }
            messages = preview
            conversation.addSubview(preview)
        } else {
            messages?.customChatColor = color
        }
        updateControls(color: color)
        view.setNeedsLayout()
    }

    private func updateControls(color: ColorOrGradientSetting) {
        let (choice, wallpaper) = SSKEnvironment.shared.databaseStorageRef.read { tx in
            let store = DependenciesBridge.shared
            return (store.chatColorSettingStore.chatColorSetting(for: thread, tx: tx),
                    store.wallpaperStore.fetchWallpaperForRendering(for: thread?.uniqueId, tx: tx))
        }
        let colorName: String
        switch choice {
        case .auto: colorName = OWSLocalizedString("CHAT_MENU_AUTO", comment: "Automatic chat color.")
        case .custom: colorName = OWSLocalizedString("CUSTOM_CHAT_COLOR_SETTINGS_TITLE", comment: "Custom color.")
        case .builtIn: colorName = color.asValue.asChatUIElementTintColor().accessibilityName
        }
        let paperName: String
        if wallpaper == .photo {
            paperName = OWSLocalizedString("CHAT_MENU_PHOTO", comment: "Photo wallpaper.")
        } else if wallpaper != nil {
            paperName = OWSLocalizedString("CHAT_MENU_BUILTIN", comment: "Built-in wallpaper.")
        } else {
            paperName = OWSLocalizedString("CHAT_MENU_NONE", comment: "No wallpaper.")
        }
        let swatch = ColorOrGradientSwatchView(setting: color, shapeMode: .circle)
        colorButton.configure(
            title: OWSLocalizedString("CHAT_TOOL_COLOR", comment: "Chat color menu."),
            subtitle: colorName, sample: swatch, round: true,
        )
        wallpaperButton.configure(
            title: OWSLocalizedString("CHAT_TOOL_WALLPAPER", comment: "Chat wallpaper menu."),
            subtitle: paperName, sample: wallpaperViewBuilder?.build().asPreviewView(), round: false,
        )
    }

    private func makeOptionsMenu() -> UIBarButtonItem {
        let colorTitle = thread == nil
            ? OWSLocalizedString("WALLPAPER_SETTINGS_RESET_DEFAULT_CHAT_COLORS", comment: "Reset global chat colors.")
            : OWSLocalizedString("WALLPAPER_SETTINGS_RESET_CONVERSATION_CHAT_COLOR", comment: "Reset conversation color.")
        let wallpaperTitle = thread == nil
            ? OWSLocalizedString("WALLPAPER_SETTINGS_RESET_GLOBAL_WALLPAPER", comment: "Reset global wallpaper.")
            : OWSLocalizedString("WALLPAPER_SETTINGS_RESET_CONVERSATION_WALLPAPER", comment: "Reset conversation wallpaper.")
        var actions: [UIAction] = []
        if wallpaperViewBuilder != nil {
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

extension ColorAndWallpaperSettingsViewController: MockConversationDelegate {
    var mockConversationViewWidth: CGFloat { view.safeAreaLayoutGuide.layoutFrame.width }
}

private final class AppearanceMenuButton: UIButton {
    private let tile = UIView()
    private let label = UILabel()
    private let detail = UILabel()
    private let arrow = UIImageView(image: UIImage(systemName: "chevron.up"))

    override init(frame: CGRect) {
        super.init(frame: frame)
        var style: UIButton.Configuration
        if #available(iOS 26, *) {
            style = .glass()
        } else {
            style = .gray()
            style.baseBackgroundColor = .secondarySystemBackground
        }
        style.cornerStyle = .capsule
        configuration = style
        tile.layer.cornerCurve = .continuous
        tile.clipsToBounds = true
        tile.autoSetDimensions(to: .square(32))
        tile.setContentHuggingHigh()
        tile.setCompressionResistanceHigh()
        label.textColor = .Signal.label
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.76
        detail.textColor = .Signal.secondaryLabel
        detail.lineBreakMode = .byTruncatingTail
        let text = UIStackView(arrangedSubviews: [label, detail])
        text.axis = .vertical
        text.spacing = 1
        arrow.tintColor = .Signal.secondaryLabel
        arrow.contentMode = .scaleAspectFit
        arrow.autoSetDimensions(to: CGSize(width: 11, height: 14))
        let row = UIStackView(arrangedSubviews: [tile, text, arrow])
        row.alignment = .center
        row.spacing = 8
        row.isUserInteractionEnabled = false
        row.accessibilityElementsHidden = true
        addSubview(row)
        row.autoPinEdgesToSuperviewEdges(with: UIEdgeInsets(hMargin: 14, vMargin: 10))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        let compact = bounds.width < 163
        if arrow.isHidden != compact { arrow.isHidden = compact }
        super.layoutSubviews()
    }

    func configure(title: String, subtitle: String, sample: UIView?, round: Bool) {
        accessibilityLabel = title
        accessibilityValue = subtitle
        label.font = .dynamicTypeSubheadlineClamped.semibold()
        detail.font = .dynamicTypeCaption1Clamped
        label.text = title
        detail.text = subtitle
        tile.subviews.forEach { $0.removeFromSuperview() }
        tile.backgroundColor = .Signal.primaryFill
        tile.layer.cornerRadius = round ? 16 : 9
        if let sample {
            sample.setCompressionResistanceLow()
            sample.setContentHuggingLow()
            tile.addSubview(sample)
            sample.autoPinEdgesToSuperviewEdges()
        } else {
            let symbol = UIImageView(image: UIImage(systemName: "photo"))
            symbol.contentMode = .scaleAspectFit
            symbol.tintColor = .Signal.label
            tile.addSubview(symbol)
            symbol.autoPinEdgesToSuperviewEdges(with: UIEdgeInsets(hMargin: 5, vMargin: 5))
        }
    }
}
