//
// Copyright 2021 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import SignalServiceKit
import SignalUI

@MainActor
protocol PreviewWallpaperDelegate: AnyObject {
    func previewWallpaperDidCancel(_ vc: PreviewWallpaperViewController)
    func previewWallpaperDidComplete(_ vc: PreviewWallpaperViewController)
}

class PreviewWallpaperViewController: OWSViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
    enum Mode {
        case preset(selectedWallpaper: Wallpaper)
        case photo(selectedPhoto: UIImage)
    }

    private(set) var mode: Mode { didSet { modeDidChange() }}

    private var standalonePage: WallpaperPage?

    private let thread: TSThread?

    weak var delegate: PreviewWallpaperDelegate?

    private lazy var blurButton = BlurButton { [weak self] shouldBlur in self?.standalonePage?.shouldBlur = shouldBlur }

    private lazy var pageViewController: UIPageViewController = {
        let viewController = UIPageViewController(
            transitionStyle: .scroll,
            navigationOrientation: .horizontal,
            options: [:],
        )
        viewController.dataSource = self
        viewController.delegate = self
        return viewController
    }()

    private let dimPanel = UIVisualEffectView()
    private let dimSwitch = UISwitch()
    private var initialDimming = false
    private var sampleColor: ColorOrGradientSetting?
    private let sample = UIStackView()

    init(mode: Mode, thread: TSThread? = nil, delegate: PreviewWallpaperDelegate) {
        self.mode = mode
        self.thread = thread
        self.delegate = delegate

        super.init()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        return UIDevice.current.isIPad ? .all : .portrait
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = .Signal.background

        if #unavailable(iOS 26), let navigationBar = navigationController?.navigationBar {
            // Make navigation bar have a translucent background.
            let appearance = UINavigationBarAppearance()
            appearance.configureWithDefaultBackground()
            navigationBar.standardAppearance = appearance
            navigationBar.compactAppearance = appearance
            navigationBar.scrollEdgeAppearance = appearance
        }

        navigationItem.title = OWSLocalizedString(
            "WALLPAPER_PREVIEW_TITLE",
            comment: "Title for the wallpaper preview view.",
        )
        navigationItem.leftBarButtonItem = .cancelButton { [weak self] in
            guard let self else { return }
            self.delegate?.previewWallpaperDidCancel(self)
        }
        navigationItem.rightBarButtonItem = .doneButton { [weak self] in
            self?.setCurrentWallpaperAndDismiss()
        }

        sample.isUserInteractionEnabled = false
        sample.axis = .vertical
        sample.spacing = 8
        sample.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(sample)

        installDimmingControl()
        blurButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(blurButton)

        NSLayoutConstraint.activate([
            sample.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 20),
            sample.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            sample.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),

            blurButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            blurButton.bottomAnchor.constraint(equalTo: dimPanel.topAnchor, constant: -12),
        ])

        modeDidChange()
    }

    private func installDimmingControl() {
        dimSwitch.isOn = SSKEnvironment.shared.databaseStorageRef.read { tx in
            DependenciesBridge.shared.wallpaperStore.fetchDimInDarkModeForRendering(for: thread?.uniqueId, tx: tx)
        }
        initialDimming = dimSwitch.isOn
        let effect: UIVisualEffect
        if #available(iOS 26, *) {
            effect = UIGlassEffect(style: .regular)
        } else {
            effect = UIBlurEffect(style: .systemMaterial)
        }
        dimPanel.effect = effect
        dimPanel.layer.cornerRadius = 24
        dimPanel.layer.cornerCurve = .continuous
        dimPanel.clipsToBounds = true
        dimPanel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(dimPanel)
        let label = UILabel()
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.text = OWSLocalizedString("WALLPAPER_SETTINGS_DIM_WALLPAPER", comment: "Dim wallpaper in dark mode")
        label.isAccessibilityElement = false
        dimSwitch.accessibilityLabel = label.text
        dimSwitch.setContentCompressionResistancePriority(.required, for: .horizontal)
        dimSwitch.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            switch self.mode {
            case .photo: self.standalonePage?.refreshDimming()
            case .preset: self.currentPage?.refreshDimming()
            }
            if let color = self.sampleColor { self.updateSample(color: color) }
        }, for: .valueChanged)
        let row = UIStackView(arrangedSubviews: [label, dimSwitch])
        row.alignment = .center
        row.spacing = 12
        row.translatesAutoresizingMaskIntoConstraints = false
        dimPanel.contentView.addSubview(row)
        let safe = view.safeAreaLayoutGuide
        let width = dimPanel.widthAnchor.constraint(equalTo: safe.widthAnchor, constant: -32)
        width.priority = .defaultHigh
        NSLayoutConstraint.activate([
            dimPanel.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            dimPanel.widthAnchor.constraint(lessThanOrEqualToConstant: 500),
            dimPanel.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, constant: -32),
            width,
            dimPanel.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -12),
            row.leadingAnchor.constraint(equalTo: dimPanel.contentView.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: dimPanel.contentView.trailingAnchor, constant: -16),
            row.topAnchor.constraint(equalTo: dimPanel.contentView.topAnchor, constant: 12),
            row.bottomAnchor.constraint(equalTo: dimPanel.contentView.bottomAnchor, constant: -12),
        ])
    }

    private func setCurrentWallpaperAndDismiss() {
        let croppedAndScaledPhoto: UIImage?
        let preset: Wallpaper?
        switch self.mode {
        case .photo:
            guard let standalonePage else {
                return owsFailDebug("Missing standalone page for photo")
            }
            guard let snapshot = standalonePage.generateSnapshotImage() else {
                OWSActionSheets.showErrorAlert(message: OWSLocalizedString("CHAT_APPEARANCE_WALLPAPER_ERROR", comment: "Wallpaper snapshot failed."))
                return
            }
            croppedAndScaledPhoto = snapshot
            preset = nil

        case .preset(let selectedWallpaper):
            croppedAndScaledPhoto = nil
            preset = selectedWallpaper
        }
        navigationItem.rightBarButtonItem?.isEnabled = false
        navigationItem.leftBarButtonItem?.isEnabled = false
        view.isUserInteractionEnabled = false
        let dim: Bool? = dimSwitch.isOn == initialDimming ? nil : dimSwitch.isOn
        Task { [weak self, thread] in
            do {
                if let croppedAndScaledPhoto {
                    try await DependenciesBridge.shared.wallpaperStore.setPhoto(croppedAndScaledPhoto, for: thread, dimInDarkMode: dim)
                } else if let preset {
                    try await DependenciesBridge.shared.wallpaperStore.setBuiltIn(preset, for: thread, dimInDarkMode: dim)
                }
            } catch {
                Logger.warn("Failed to set wallpaper: \(error)")
                self?.navigationItem.rightBarButtonItem?.isEnabled = true
                self?.navigationItem.leftBarButtonItem?.isEnabled = true
                self?.view.isUserInteractionEnabled = true
                OWSActionSheets.showErrorAlert(message: error.localizedDescription)
                return
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.delegate?.previewWallpaperDidComplete(self)
            }
        }
    }

    private func modeDidChange() {
        let resolvedWallpaper: Wallpaper
        switch mode {
        case .photo(let selectedPhoto):
            owsAssertDebug(self.standalonePage == nil)
            resolvedWallpaper = .photo

            let standalonePage = WallpaperPage(wallpaper: resolvedWallpaper, dimSwitch: dimSwitch, photo: selectedPhoto)
            addChild(standalonePage)
            view.insertSubview(standalonePage.view, at: 0)
            standalonePage.view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                standalonePage.view.topAnchor.constraint(equalTo: view.topAnchor),
                standalonePage.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                standalonePage.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                standalonePage.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            ])

            standalonePage.didMove(toParent: self)
            if #available(iOS 26, *), let scroll = standalonePage.scrollView {
                scroll.bottomEdgeEffect.style = .soft
                let interaction = UIScrollEdgeElementContainerInteraction()
                interaction.edge = .bottom
                interaction.scrollView = scroll
                blurButton.addInteraction(interaction)
            }
            blurButton.isEnabled = false
            standalonePage.onBlurReady = { [weak self] in self?.blurButton.isEnabled = true }
            blurButton.isHidden = false
            self.standalonePage = standalonePage

        case .preset(let selectedWallpaper):
            resolvedWallpaper = selectedWallpaper
            if pageViewController.view.superview == nil {
                addChild(pageViewController)
                view.insertSubview(pageViewController.view, at: 0)
                pageViewController.view.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    pageViewController.view.topAnchor.constraint(equalTo: view.topAnchor),
                    pageViewController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                    pageViewController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                    pageViewController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                ])

                pageViewController.didMove(toParent: self)
            }
            if currentPage?.wallpaper != selectedWallpaper {
                currentPage = WallpaperPage(wallpaper: selectedWallpaper, dimSwitch: dimSwitch)
            }

            blurButton.isHidden = true
        }

        let chatColor = SSKEnvironment.shared.databaseStorageRef.read { tx in
            DependenciesBridge.shared.chatColorSettingStore.resolvedChatColor(
                for: thread,
                previewWallpaper: resolvedWallpaper,
                tx: tx,
            )
        }

        sampleColor = chatColor
        updateSample(color: chatColor)

        if #available(iOS 26, *) {
            navigationItem.rightBarButtonItem?.tintColor = chatColor.asValue.asChatUIElementTintColor()
        }
    }

    private func updateSample(color: ColorOrGradientSetting) {
        let outgoingText: String = {
            guard let thread else {
                return OWSLocalizedString(
                    "WALLPAPER_PREVIEW_OUTGOING_MESSAGE_ALL_CHATS",
                    comment: "The outgoing bubble text when setting a wallpaper for all chats.",
                )
            }

            let formatString = OWSLocalizedString(
                "WALLPAPER_PREVIEW_OUTGOING_MESSAGE_FORMAT",
                comment: "The outgoing bubble text when setting a wallpaper for specific chat. Embeds {{chat name}}",
            )
            let displayName = SSKEnvironment.shared.databaseStorageRef.read { tx in SSKEnvironment.shared.contactManagerRef.displayName(for: thread, transaction: tx) }
            return String.nonPluralLocalizedStringWithFormat(formatString, displayName)
        }()

        let incomingText: String
        switch mode {
        case .photo:
            incomingText = OWSLocalizedString(
                "WALLPAPER_PREVIEW_INCOMING_MESSAGE_PHOTO",
                comment: "The incoming bubble text when setting a photo",
            )
        case .preset:
            incomingText = OWSLocalizedString(
                "WALLPAPER_PREVIEW_INCOMING_MESSAGE_PRESET",
                comment: "The incoming bubble text when setting a preset",
            )
        }

        let dim = dimSwitch.isOn
        sample.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (text, outgoing) in [(incomingText, false), (outgoingText, true)] {
            let row = UIView()
            let bubble = UIView()
            bubble.clipsToBounds = true
            bubble.layer.cornerRadius = 18
            bubble.layer.cornerCurve = .continuous
            if outgoing {
                let fill = ColorOrGradientSwatchView(setting: color, shapeMode: .rectangle)
                fill.isAccessibilityElement = false
                bubble.addSubview(fill)
                fill.autoPinEdgesToSuperviewEdges()
            } else {
                ChatStyleCard.applyIncomingFill(to: bubble, wallpaper: true, dim: dim)
            }
            let label = UILabel()
            label.numberOfLines = 3
            label.font = .dynamicTypeBodyClamped
            label.adjustsFontForContentSizeCategory = true
            label.textColor = outgoing ? .white : .Signal.label
            label.text = text
            bubble.addSubview(label)
            label.autoPinEdgesToSuperviewEdges(with: UIEdgeInsets(hMargin: 12, vMargin: 8))
            sample.addArrangedSubview(row)
            bubble.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(bubble)
            NSLayoutConstraint.activate([
                bubble.topAnchor.constraint(equalTo: row.topAnchor),
                bubble.bottomAnchor.constraint(equalTo: row.bottomAnchor),
                bubble.widthAnchor.constraint(lessThanOrEqualTo: row.widthAnchor, multiplier: 0.82),
                outgoing ? bubble.trailingAnchor.constraint(equalTo: row.trailingAnchor)
                    : bubble.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            ])
        }
    }

    // MARK: - UIPageViewController

    func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerBefore viewController: UIViewController,
    ) -> UIViewController? {
        guard let page = viewController as? WallpaperPage, page.wallpaper != .photo else { return nil }
        return WallpaperPage(
            wallpaper: wallpaper(before: page.wallpaper),
            dimSwitch: dimSwitch,
        )
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerAfter viewController: UIViewController,
    ) -> UIViewController? {
        guard let page = viewController as? WallpaperPage, page.wallpaper != .photo else { return nil }
        return WallpaperPage(
            wallpaper: wallpaper(after: page.wallpaper),
            dimSwitch: dimSwitch,
        )
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        didFinishAnimating finished: Bool,
        previousViewControllers: [UIViewController],
        transitionCompleted completed: Bool,
    ) {
        guard completed, let currentPage else { return }
        mode = .preset(selectedWallpaper: currentPage.wallpaper)
    }

    fileprivate var currentPage: WallpaperPage? {
        get { pageViewController.viewControllers?.first as? WallpaperPage }
        set {
            let viewControllers: [UIViewController]
            if let newValue {
                viewControllers = [newValue]
            } else {
                viewControllers = []
            }
            pageViewController.setViewControllers(viewControllers, direction: .forward, animated: false)
        }
    }

    private func wallpaper(after: Wallpaper) -> Wallpaper {
        guard let index = Wallpaper.defaultWallpapers.firstIndex(where: { $0 == after }) else {
            owsFailDebug("Unexpectedly missing index for wallpaper \(after)")
            return Wallpaper.defaultWallpapers.first!
        }

        if index == Wallpaper.defaultWallpapers.count - 1 {
            return Wallpaper.defaultWallpapers.first!
        } else {
            return Wallpaper.defaultWallpapers[index + 1]
        }
    }

    private func wallpaper(before: Wallpaper) -> Wallpaper {
        guard let index = Wallpaper.defaultWallpapers.firstIndex(where: { $0 == before }) else {
            owsFailDebug("Unexpectedly missing index for wallpaper \(before)")
            return Wallpaper.defaultWallpapers.first!
        }

        if index == 0 {
            return Wallpaper.defaultWallpapers.last!
        } else {
            return Wallpaper.defaultWallpapers[index - 1]
        }
    }

}

private class WallpaperPage: UIViewController, UIScrollViewDelegate {

    let wallpaper: Wallpaper
    private weak var dimSwitch: UISwitch?
    private let photo: UIImage?

    init(
        wallpaper: Wallpaper,
        dimSwitch: UISwitch,
        photo: UIImage? = nil,
    ) {
        self.wallpaper = wallpaper
        self.dimSwitch = dimSwitch
        self.photo = photo

        super.init(nibName: nil, bundle: nil)

        if photo != nil { prepareBlurredPhoto() }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var onBlurReady: (() -> Void)? {
        didSet { if blurredPhoto != nil { onBlurReady?() } }
    }
    private var blurredPhoto: UIImage?
    var shouldBlur = false { didSet { updatePhoto() } }

    private var wallpaperViewHeightPriorityConstraints: [NSLayoutConstraint] = []
    private var wallpaperViewWidthPriorityConstraints: [NSLayoutConstraint] = []
    private var wallpaperViewHeightAndWidthPriorityConstraints: [NSLayoutConstraint] = []

    private var wallpaperView: WallpaperView?
    private var wallpaperPreviewView: UIView?

    fileprivate private(set) var scrollView: UIScrollView?
    private var previousReferenceSize: CGSize = .zero

    override func loadView() {
        let rootView = UIView()
        rootView.backgroundColor = .black
        view = rootView

        let wallpaperView = Wallpaper.viewBuilder(
            for: wallpaper,
            customPhoto: { photo },
            shouldDimInDarkTheme: true,
        )?.build()
        guard let wallpaperView else {
            owsFailDebug("Failed to create photo wallpaper view")
            return
        }

        let wallpaperPreviewView = wallpaperView.asPreviewView()
        wallpaperPreviewView.translatesAutoresizingMaskIntoConstraints = false

        // If this is a photo, embed it in a scrollView for pinch & zoom
        if case .photo = wallpaper, let photo {
            let scrollView = UIScrollView()
            scrollView.minimumZoomScale = 1.0
            scrollView.maximumZoomScale = 6.0
            scrollView.contentInsetAdjustmentBehavior = .never
            scrollView.delegate = self
            scrollView.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(scrollView)

            scrollView.addSubview(wallpaperPreviewView)
            self.scrollView = scrollView

            NSLayoutConstraint.activate([
                scrollView.frameLayoutGuide.topAnchor.constraint(equalTo: view.topAnchor),
                scrollView.frameLayoutGuide.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                scrollView.frameLayoutGuide.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                scrollView.frameLayoutGuide.bottomAnchor.constraint(equalTo: view.bottomAnchor),

                wallpaperPreviewView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
                wallpaperPreviewView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
                wallpaperPreviewView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
                wallpaperPreviewView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            ])

            wallpaperViewWidthPriorityConstraints = [
                wallpaperPreviewView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
                wallpaperPreviewView.heightAnchor.constraint(
                    equalTo: scrollView.frameLayoutGuide.widthAnchor,
                    multiplier: 1 / photo.size.aspectRatio,
                ),
            ]

            wallpaperViewHeightPriorityConstraints = [
                wallpaperPreviewView.widthAnchor.constraint(
                    equalTo: scrollView.frameLayoutGuide.heightAnchor,
                    multiplier: photo.size.aspectRatio,
                ),
                wallpaperPreviewView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
            ]

            wallpaperViewHeightAndWidthPriorityConstraints = [
                wallpaperPreviewView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
                wallpaperPreviewView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
            ]

            updateWallpaperConstraints(reference: view.bounds.size)
        } else {
            view.addSubview(wallpaperPreviewView)
            NSLayoutConstraint.activate([
                wallpaperPreviewView.topAnchor.constraint(equalTo: view.topAnchor),
                wallpaperPreviewView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                wallpaperPreviewView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                wallpaperPreviewView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            ])
        }

        self.wallpaperView = wallpaperView
        self.wallpaperPreviewView = wallpaperPreviewView
        refreshDimming()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshDimming()
    }

    func refreshDimming() {
        let dim = dimSwitch?.isOn ?? true
        wallpaperView?.dimmingView?.isHidden = !dim
        if let swatch = wallpaperView?.contentView as? ColorOrGradientSwatchView {
            swatch.setPreviewThemeMode(dim ? .auto : .alwaysLight)
        }
    }

    private func updatePhoto() {
        guard let wallpaperImageView = wallpaperView?.contentView as? UIImageView else { return }

        UIView.transition(
            with: wallpaperImageView,
            duration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.2,
            options: [.transitionCrossDissolve, .beginFromCurrentState],
        ) {
            wallpaperImageView.image = self.shouldBlur ? self.blurredPhoto : self.photo
        }
    }

    private func prepareBlurredPhoto() {
        Task { [weak self, photo] in
            do {
                let blurredPhoto = try await photo?.withGaussianBlurAsync(
                    radius: 10,
                    resizeToMaxPixelDimension: 1024,
                )
                self?.blurredPhoto = blurredPhoto
                if blurredPhoto != nil { self?.onBlurReady?() }
                if self?.shouldBlur == true { self?.updatePhoto() }
            } catch {
                owsFailDebug("Failed to blur image \(error)")
            }
        }
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)

        guard scrollView != nil else { return }

        coordinator.animate { _ in
            self.updateWallpaperConstraints(reference: size)
        } completion: { _ in }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()

        guard scrollView != nil else { return }

        let referenceSize = view.bounds.size
        guard referenceSize != previousReferenceSize else { return }
        previousReferenceSize = referenceSize
        updateWallpaperConstraints(reference: referenceSize)
    }

    func updateWallpaperConstraints(reference: CGSize) {
        guard scrollView != nil, reference.width > 0, reference.height > 0,
              let imageSize = photo?.size, imageSize.width > 0, imageSize.height > 0 else { return }

        NSLayoutConstraint.deactivate(wallpaperViewWidthPriorityConstraints)
        NSLayoutConstraint.deactivate(wallpaperViewHeightPriorityConstraints)
        NSLayoutConstraint.deactivate(wallpaperViewHeightAndWidthPriorityConstraints)

        let imageSizeMatchingReferenceHeight = CGSize(
            width: reference.height * imageSize.aspectRatio,
            height: reference.height,
        )

        let imageSizeMatchingReferenceWidth = CGSize(
            width: reference.width,
            height: reference.width / imageSize.aspectRatio,
        )

        if imageSizeMatchingReferenceHeight.width >= reference.width {
            NSLayoutConstraint.activate(wallpaperViewHeightPriorityConstraints)
        } else if imageSizeMatchingReferenceWidth.height >= reference.height {
            NSLayoutConstraint.activate(wallpaperViewWidthPriorityConstraints)
        } else {
            NSLayoutConstraint.activate(wallpaperViewHeightAndWidthPriorityConstraints)
        }
    }

    func generateSnapshotImage() -> UIImage? {
        guard case .photo = wallpaper, let scrollView else {
            return view.renderAsImage()
        }

        guard let source = shouldBlur ? blurredPhoto : photo,
              !scrollView.bounds.isEmpty, scrollView.contentSize.width > 0,
              scrollView.contentSize.height > 0 else { return nil }
        let viewForSnapshotting = UIView(frame: CGRect(origin: .zero, size: scrollView.bounds.size))
        viewForSnapshotting.clipsToBounds = true
        let imageView = UIImageView(image: source)
        viewForSnapshotting.addSubview(imageView)
        imageView.frame = CGRect(
            x: -scrollView.contentOffset.x,
            y: -scrollView.contentOffset.y,
            width: scrollView.contentSize.width,
            height: scrollView.contentSize.height,
        )
        return viewForSnapshotting.renderAsImage()
    }

    // MARK: - UIScrollViewDelegate

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        return wallpaperPreviewView
    }
}

private class BlurButton: UIButton {

    private let action: (Bool) -> Void

    init(action: @escaping (Bool) -> Void) {
        self.action = action

        super.init(frame: .zero)

        addAction(
            UIAction { [weak self] _ in
                self?.didTap()
            },
            for: .primaryActionTriggered,
        )

        var configuration: UIButton.Configuration
        if #available(iOS 26, *) {
            configuration = .glass()
        } else {
            configuration = .filled()
            configuration.baseBackgroundColor = UIColor.black.withAlphaComponent(0.65)
            configuration.baseForegroundColor = .white
        }
        configuration.title = OWSLocalizedString(
            "WALLPAPER_PREVIEW_BLUR_BUTTON",
            comment: "Blur button on wallpaper preview.",
        )
        configuration.image = UIImage(systemName: "circle")
        configuration.imagePlacement = .leading
        configuration.imageColorTransformer = UIConfigurationColorTransformer { _ in
            .Signal.accent
        }
        configuration.imagePadding = 8
        configuration.contentInsets = .init(top: 12, leading: 14, bottom: 12, trailing: 16)
        configuration.cornerStyle = .capsule
        self.configuration = configuration

        isSelected = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isSelected: Bool {
        didSet {
            let image = isSelected
                ? UIImage(systemName: "checkmark.circle.fill")
                : UIImage(systemName: "circle")
            UIView.transition(
                with: self,
                duration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.15,
                options: .transitionCrossDissolve,
            ) {
                self.configuration?.image = image
            } completion: { _ in }
        }
    }

    private func didTap() {
        isSelected = !isSelected
        action(isSelected)
    }
}
