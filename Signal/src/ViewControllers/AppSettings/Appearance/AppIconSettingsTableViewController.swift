//
// Copyright 2023 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import SignalServiceKit
import SignalUI

protocol AppIconSettingsTableViewControllerDelegate: AnyObject {
    func didChangeIcon()
}

final class AppIconSettingsTableViewController: OWSViewController, UIScrollViewDelegate {
    weak var iconDelegate: AppIconSettingsTableViewControllerDelegate?

    // Keep the primary icon between alternatives, with a preview on both sides.
    private var icons: [AppIcon] = [
        .bubbles, .yellow, .news, .notes, .weather, .waves,
        .default, .frost, .solstice, .cranberry, .white, .color, .night, .nightVariant, .chat,
    ]
    private let background = CAGradientLayer()
    private let halo = CAGradientLayer()
    private let carousel = UIScrollView()
    private let thumbnails = UIScrollView()
    private let nameLabel = UILabel()
    private let applyButton = UIButton(type: .system)
    private var largeButtons = [UIButton]()
    private var smallButtons = [UIButton]()
    private var selectedIndex = 0
    private var appliedIcon = UIApplication.shared.currentAppIcon
    private var isApplying = false
    private var largeStep: CGFloat = 0
    private let smallStep: CGFloat = 58
    private var synchronizing = false
    private var lastSize: CGSize = .zero
    private var lastInsets: UIEdgeInsets = .zero

    override init() {
        super.init()
        hidesBottomBarWhenPushed = true
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        title = OWSLocalizedString("SETTINGS_APP_ICON_TITLE", comment: "App icon selection title.")
        let info = UIBarButtonItem.button(image: UIImage(systemName: "info.circle") ?? UIImage()) { [weak self] in
            let learnMore = AppIconLearnMoreTableViewController()
            self?.presentFormSheet(OWSNavigationController(rootViewController: learnMore), animated: true)
        }
        info.accessibilityLabel = CommonStrings.learnMore
        navigationItem.rightBarButtonItem = info

        if view.effectiveUserInterfaceLayoutDirection == .rightToLeft { icons.reverse() }
        selectedIndex = icons.firstIndex(of: appliedIcon) ?? 0
        view.layer.addSublayer(background)
        halo.type = .radial
        halo.startPoint = CGPoint(x: 0.5, y: 0.5)
        halo.endPoint = CGPoint(x: 1, y: 1)
        view.layer.addSublayer(halo)

        for scroller in [carousel, thumbnails] {
            scroller.delegate = self
            scroller.decelerationRate = .fast
            scroller.contentInsetAdjustmentBehavior = .never
            scroller.showsHorizontalScrollIndicator = false
            scroller.alwaysBounceHorizontal = true
            scroller.scrollsToTop = false
            scroller.isDirectionalLockEnabled = true
            view.addSubview(scroller)
        }
        for (index, icon) in icons.enumerated() {
            let image = UIImage(resource: icon.previewImageResource).withRenderingMode(.alwaysOriginal)
            for isLarge in [true, false] {
                let button = UIButton(type: .custom)
                button.accessibilityLabel = icon.displayName
                button.isAccessibilityElement = !isLarge
                let artwork = IconArtworkView(image: image)
                artwork.contentMode = .scaleAspectFit
                artwork.isUserInteractionEnabled = false
                artwork.isAccessibilityElement = false
                button.addSubview(artwork)
                artwork.autoPinEdgesToSuperviewEdges(with: UIEdgeInsets(hMargin: isLarge ? 0 : 5, vMargin: isLarge ? 0 : 5))
                button.addAction(UIAction { [weak self] _ in self?.centerIcon(at: index) }, for: .primaryActionTriggered)
                if isLarge {
                    button.layer.shadowColor = UIColor.black.cgColor
                    button.layer.shadowRadius = 12
                    button.layer.shadowOpacity = 0.16
                    button.layer.shadowOffset = CGSize(width: 0, height: 6)
                    carousel.addSubview(button)
                    largeButtons.append(button)
                } else {
                    button.layer.cornerRadius = 15
                    button.layer.cornerCurve = .continuous
                    thumbnails.addSubview(button)
                    smallButtons.append(button)
                }
            }
        }
        nameLabel.textAlignment = .center
        nameLabel.textColor = .Signal.label
        nameLabel.adjustsFontSizeToFitWidth = true
        nameLabel.minimumScaleFactor = 0.75
        nameLabel.accessibilityTraits = .header
        nameLabel.accessibilityHint = OWSLocalizedString("ICON_PICKER_HINT", comment: "Swipe to preview. Only Apply changes the app icon.")
        view.addSubview(nameLabel)
        installSwipeHint()
        view.addSubview(applyButton)
        applyButton.addTarget(self, action: #selector(applyIcon), for: .touchUpInside)
        updateTheme()
    }

    private static let swipeLearnedKey = "AppIconGallery.didSwipe.v1"
    private let swipeHint = UIView()
    private let hand = UIImageView(image: UIImage(systemName: "hand.point.up.left.fill"))
    private let selectionFeedback = UISelectionFeedbackGenerator()
    private var tapDestination: Int?
    private var didApply = false

    private func installSwipeHint() {
        guard !CurrentAppContext().appUserDefaults().bool(forKey: Self.swipeLearnedKey) else { return }
        swipeHint.isUserInteractionEnabled = false
        swipeHint.accessibilityElementsHidden = true
        swipeHint.bounds = CGRect(x: 0, y: 0, width: 116, height: 42)
        for (x, symbol) in [(0, "chevron.left"), (100, "chevron.right")] {
            let arrow = UIImageView(image: UIImage(systemName: symbol))
            arrow.frame = CGRect(x: CGFloat(x), y: 12, width: 16, height: 18)
            arrow.contentMode = .scaleAspectFit
            arrow.tintColor = .Signal.secondaryLabel
            swipeHint.addSubview(arrow)
        }
        hand.frame = CGRect(x: 42, y: 5, width: 32, height: 32)
        hand.contentMode = .scaleAspectFit
        hand.tintColor = .Signal.label
        swipeHint.addSubview(hand)
        view.addSubview(swipeHint)
        NotificationCenter.default.addObserver(self, selector: #selector(animateSwipeHint),
                                               name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        animateSwipeHint()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        hand.layer.removeAnimation(forKey: "swipe")
    }

    @objc
    private func animateSwipeHint() {
        hand.layer.removeAnimation(forKey: "swipe")
        guard swipeHint.superview != nil, !UIAccessibility.isReduceMotionEnabled else { return }
        let swipe = CAKeyframeAnimation(keyPath: "transform.translation.x")
        swipe.values = [0, 22, -22, 0, 0]
        swipe.keyTimes = [0, 0.18, 0.52, 0.72, 1]
        swipe.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 4)
        swipe.duration = 2.1
        swipe.repeatCount = .infinity
        hand.layer.add(swipe, forKey: "swipe")
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        tapDestination = nil
        selectionFeedback.prepare()
        guard swipeHint.superview != nil else { return }
        CurrentAppContext().appUserDefaults().set(true, forKey: Self.swipeLearnedKey)
        hand.layer.removeAnimation(forKey: "swipe")
        let hint = swipeHint
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.18) {
            hint.alpha = 0
        } completion: { _ in
            hint.removeFromSuperview()
        }
    }

    override func themeDidChange() {
        super.themeDidChange()
        if isViewLoaded { updateTheme() }
    }

    override func contentSizeCategoryDidChange() {
        super.contentSizeCategoryDidChange()
        lastSize = .zero
        viewIfLoaded?.setNeedsLayout()
    }

    private func updateTheme() {
        view.backgroundColor = .Signal.background
        for button in smallButtons {
            button.layer.borderColor = UIColor.Signal.label.resolvedColor(with: traitCollection).cgColor
        }
        updateSelection(animated: false)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // The parent already handles safe areas. Vertical scrolling must not
        // recenter the horizontal carousel as the gallery passes under the bar.
        let embedded = parent is AppearanceSettingsTableViewController
        let insets: UIEdgeInsets = embedded ? .zero : view.safeAreaInsets
        guard view.bounds.size != lastSize || insets != lastInsets else { return }
        let safe = embedded ? view.bounds : view.safeAreaLayoutGuide.layoutFrame
        guard safe.width > 0, safe.height > 0 else { return }
        lastSize = view.bounds.size
        lastInsets = insets
        synchronizing = true
        defer { synchronizing = false }

        let compact = safe.height < 440
        let actionWidth = min(500, max(1, safe.width - 32))
        let actionHeight: CGFloat = compact ? 46 : 54
        applyButton.frame = CGRect(x: safe.midX - actionWidth / 2, y: safe.maxY - actionHeight - 10, width: actionWidth, height: actionHeight)
        thumbnails.frame = CGRect(x: safe.minX, y: applyButton.frame.minY - (compact ? 60 : 74), width: safe.width, height: 56)
        let available = max(1, thumbnails.frame.minY - safe.minY)
        let textWidth = min(420, max(1, safe.width - 48))
        nameLabel.font = compact ? .dynamicTypeHeadlineClamped : .dynamicTypeTitle2Clamped.bold()
        let titleHeight = ceil(nameLabel.font.lineHeight)
        let spacing: CGFloat = compact ? 4 : 22
        let labelBlock = spacing + titleHeight
        let diameter = max(44, min(182, safe.width * 0.35, available - labelBlock - (compact ? 8 : 40)))
        let center = safe.minY + max(diameter / 2, min(available * 0.495, available - labelBlock - diameter / 2 - 4))
        let stageHeight = diameter + 2 * min(spacing, max(0, center - safe.minY - diameter / 2))
        carousel.frame = CGRect(x: safe.minX, y: center - stageHeight / 2, width: safe.width, height: stageHeight)
        nameLabel.frame = CGRect(x: safe.midX - textWidth / 2, y: center + diameter / 2 + spacing, width: textWidth, height: titleHeight)
        if swipeHint.superview != nil {
            let room = thumbnails.frame.minY - nameLabel.frame.maxY
            // In compact landscape the horizontal margin beside the title is free.
            let besideTitle = room < 48 && safe.width >= 460
            swipeHint.isHidden = room < 48 && !besideTitle
            swipeHint.center = besideTitle
                ? CGPoint(x: safe.maxX - 72, y: nameLabel.frame.midY)
                : CGPoint(x: safe.midX, y: nameLabel.frame.maxY + min(48, room / 2))
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        background.frame = view.bounds
        let glowSize = diameter * 5.1
        halo.frame = CGRect(x: safe.midX - glowSize / 2, y: center - glowSize / 2, width: glowSize, height: glowSize)
        CATransaction.commit()
        largeStep = min(safe.width * 0.382, diameter * 1.32)
        for (index, button) in largeButtons.enumerated() {
            button.bounds = CGRect(origin: .zero, size: .square(diameter))
            button.center = CGPoint(x: safe.width / 2 + CGFloat(index) * largeStep, y: stageHeight / 2)
            let small = smallButtons[index]
            small.bounds = CGRect(origin: .zero, size: .square(50))
            small.center = CGPoint(x: safe.width / 2 + CGFloat(index) * smallStep, y: 28)
        }
        for scroller in [carousel, thumbnails] {
            let step = scroller === carousel ? largeStep : smallStep
            scroller.contentSize = CGSize(width: safe.width + CGFloat(icons.count - 1) * step, height: scroller.bounds.height)
            scroller.contentOffset = CGPoint(x: CGFloat(selectedIndex) * step, y: 0)
        }
        updateScale()
    }

    private func centerIcon(at index: Int) {
        guard !isApplying, largeStep > 0 else { return }
        guard index != selectedIndex else { return }
        selectionFeedback.prepare()
        tapDestination = index
        let point = CGPoint(x: CGFloat(index) * largeStep, y: 0)
        carousel.setContentOffset(point, animated: !UIAccessibility.isReduceMotionEnabled)
        if carousel.contentOffset == point { scrollViewDidScroll(carousel) }
    }

    func scrollViewWillEndDragging(
        _ scrollView: UIScrollView,
        withVelocity velocity: CGPoint,
        targetContentOffset: UnsafeMutablePointer<CGPoint>,
    ) {
        let step = scrollView === carousel ? largeStep : smallStep
        guard step > 0 else { return }
        let page = (targetContentOffset.pointee.x / step).rounded()
        targetContentOffset.pointee.x = min(max(0, page), CGFloat(icons.count - 1)) * step
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard !decelerate else { return }
        let step = scrollView === carousel ? largeStep : smallStep
        let point = CGPoint(x: CGFloat(selectedIndex) * step, y: 0)
        scrollView.setContentOffset(point, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !synchronizing, !isApplying, largeStep > 0 else { return }
        synchronizing = true
        defer { synchronizing = false }
        let isHero = scrollView === carousel
        let position = min(CGFloat(icons.count - 1), max(0, scrollView.contentOffset.x / (isHero ? largeStep : smallStep)))
        let other = isHero ? thumbnails : carousel
        other.contentOffset = CGPoint(x: position * (isHero ? smallStep : largeStep), y: 0)
        updateScale()
        let index = Int(position.rounded())
        if selectedIndex != index {
            selectedIndex = index
            if tapDestination == nil || tapDestination == index {
                if tapDestination != nil || scrollView.isDragging || scrollView.isDecelerating {
                    selectionFeedback.selectionChanged()
                    selectionFeedback.prepare()
                }
                tapDestination = nil
            }
            updateSelection(animated: !UIAccessibility.isReduceMotionEnabled)
        }
    }

    private func updateScale() {
        guard largeStep > 0 else { return }
        for (index, button) in largeButtons.enumerated() {
            let distance = min(1, abs(CGFloat(index) - carousel.contentOffset.x / largeStep))
            let focus = 1 - distance * distance * (3 - 2 * distance)
            let scale = 0.62 + 0.38 * focus
            button.transform = CGAffineTransform(scaleX: scale, y: scale)
            button.alpha = 0.46 + 0.54 * focus
        }
    }

    private func updateSelection(animated: Bool) {
        let icon = icons[selectedIndex]
        nameLabel.text = icon.displayName
        for (index, button) in smallButtons.enumerated() {
            button.layer.borderWidth = index == selectedIndex ? 2 : 0
            button.accessibilityTraits = index == selectedIndex ? [.button, .selected] : .button
        }
        let (tint, glow) = icon.palette
        func setGradient(_ layer: CAGradientLayer, colors: [CGColor]) {
            if animated, let current = layer.presentation()?.colors ?? layer.colors {
                let transition = CABasicAnimation(keyPath: "colors")
                transition.fromValue = current
                transition.toValue = colors
                transition.duration = 0.32
                transition.timingFunction = CAMediaTimingFunction(name: .easeOut)
                layer.add(transition, forKey: "iconPalette")
            }
            layer.colors = colors
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Match the light appearance on both backgrounds. Flatten the slope at
        // the edge of the glow before it can reach the square layer's bounds.
        let stops = (0...32).map { CGFloat($0) / 32 }
        func wash(_ color: UIColor, opacity: CGFloat, radius: CGFloat) -> [CGColor] {
            stops.map { location in
                let t = min(1, location / radius)
                let fade = (1 - t) * (1 - t) * (1 + 2 * t)
                return color.withAlphaComponent(opacity * fade).cgColor
            }
        }
        setGradient(background, colors: wash(tint, opacity: 0.32, radius: 0.94))
        setGradient(halo, colors: wash(glow, opacity: 0.53, radius: 0.68))
        CATransaction.commit()
        updateApplyButton()
    }

    private func updateApplyButton() {
        let current = appliedIcon == icons[selectedIndex]
        let confirmed = current && didApply
        var config: UIButton.Configuration
        if #available(iOS 26, *) {
            config = current ? .glass() : .prominentGlass()
        } else {
            config = current ? .gray() : .filled()
        }
        config.cornerStyle = .capsule
        config.title = confirmed
            ? OWSLocalizedString("ICON_PICKER_APPLIED", comment: "App icon change confirmed by iOS.")
            : OWSLocalizedString("ICON_PICKER_APPLY", comment: "Apply this app icon.")
        if confirmed {
            config.image = UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
            config.imagePadding = 6
        }
        config.showsActivityIndicator = isApplying
        let foreground: UIColor = current ? .secondaryLabel : .white
        config.baseForegroundColor = foreground
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var result = attributes
            result.foregroundColor = foreground
            result.font = .dynamicTypeHeadlineClamped
            return result
        }
        if !current { config.baseBackgroundColor = .systemBlue }
        applyButton.tintColor = current ? .secondaryLabel : .systemBlue
        config.contentInsets = .init(top: 12, leading: 20, bottom: 12, trailing: 20)
        applyButton.isEnabled = !current && !isApplying
        applyButton.configuration = config
        carousel.isUserInteractionEnabled = !isApplying
        thumbnails.isUserInteractionEnabled = !isApplying
    }

    @objc
    private func applyIcon() {
        let icon = icons[selectedIndex]
        guard !isApplying, appliedIcon != icon else { return }
        guard UIApplication.shared.supportsAlternateIcons else {
            OWSActionSheets.showErrorAlert(message: OWSLocalizedString("ICON_PICKER_UNAVAILABLE", comment: "App icons are unsupported."))
            return
        }
        isApplying = true
        updateApplyButton()
        UIApplication.shared.setAlternateIconName(icon.alternateIconName) { [weak self] error in
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.isApplying = false
                self.appliedIcon = UIApplication.shared.currentAppIcon
                self.didApply = error == nil && self.appliedIcon == icon
                self.updateApplyButton()
                if let error {
                    OWSActionSheets.showErrorAlert(message: error.localizedDescription)
                } else {
                    self.iconDelegate?.didChangeIcon()
                }
            }
        }
    }
}

private final class IconArtworkView: UIImageView {
    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerCurve = .continuous
        layer.cornerRadius = bounds.width * 0.225
        layer.minificationFilter = .trilinear
        clipsToBounds = true
    }
}

private extension AppIcon {
    var displayName: String {
        switch self {
        case .frost: OWSLocalizedString("ICON_PICKER_NAME_FROST", comment: "Winter icon with a snowflake.")
        case .solstice: OWSLocalizedString("ICON_PICKER_NAME_SOLSTICE", comment: "Winter icon with northern lights.")
        case .cranberry: OWSLocalizedString("ICON_PICKER_NAME_CRANBERRY", comment: "Winter icon with a festive hat.")
        case .default: OWSLocalizedString("ICON_PICKER_NAME_DEFAULT", comment: "App icon name.")
        case .white: OWSLocalizedString("ICON_PICKER_NAME_WHITE", comment: "App icon name.")
        case .color: OWSLocalizedString("ICON_PICKER_NAME_COLOR", comment: "App icon name.")
        case .night: OWSLocalizedString("ICON_PICKER_NAME_NIGHT", comment: "App icon name.")
        case .nightVariant: OWSLocalizedString("ICON_PICKER_NAME_NIGHTVARIANT", comment: "App icon name.")
        case .chat: OWSLocalizedString("ICON_PICKER_NAME_CHAT", comment: "App icon name.")
        case .bubbles: OWSLocalizedString("ICON_PICKER_NAME_BUBBLES", comment: "App icon name.")
        case .yellow: OWSLocalizedString("ICON_PICKER_NAME_YELLOW", comment: "App icon name.")
        case .news: OWSLocalizedString("ICON_PICKER_NAME_NEWS", comment: "App icon name.")
        case .notes: OWSLocalizedString("ICON_PICKER_NAME_NOTES", comment: "App icon name.")
        case .weather: OWSLocalizedString("ICON_PICKER_NAME_WEATHER", comment: "App icon name.")
        case .waves: OWSLocalizedString("ICON_PICKER_NAME_WAVES", comment: "App icon name.")
        }
    }

    // The upper wash and the glow follow the two characteristic tones of each asset.
    var palette: (UIColor, UIColor) {
        let colors: (UInt32, UInt32) = switch self {
        case .frost: (0x1358C9, 0x5DE4FF)
        case .solstice: (0x434FBA, 0x52FFE1)
        case .cranberry: (0xB02254, 0xFF9181)
        case .default: (0x3945FC, 0x7988FF)
        case .white: (0x91A0DC, 0x93A4FF)
        case .color: (0xED76DA, 0xFFB438)
        case .night: (0x3448A3, 0x6087FF)
        case .nightVariant: (0xAC518E, 0x9BCB49)
        case .chat: (0x008FEF, 0x44CEFF)
        case .bubbles: (0xF7823D, 0x44BFF4)
        case .yellow: (0xFF9921, 0xFFCE47)
        case .news: (0x46AA4A, 0xAFDB57)
        case .notes: (0xFFBD36, 0x51E4D0)
        case .weather: (0x6450BF, 0xB99AFF)
        case .waves: (0x2377F8, 0x04BAFF)
        }
        return (UIColor(rgbHex: colors.0), UIColor(rgbHex: colors.1))
    }
}
