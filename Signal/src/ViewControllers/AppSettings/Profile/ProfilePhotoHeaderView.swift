//
// SPDX-License-Identifier: AGPL-3.0-only
//

import CoreImage
import SignalServiceKit
import SignalUI
import UIKit

enum ExperimentalProfileDesign {
    private static let preferenceKey = "experimentalProfileDesignEnabled"
    static let cropSize = CGSize(width: 1024, height: 1152)

    static var isEnabled: Bool {
        get { CurrentAppContext().appUserDefaults().bool(forKey: preferenceKey) }
        set { CurrentAppContext().appUserDefaults().set(newValue, forKey: preferenceKey) }
    }
}

// The table owns the moving content. Its backgroundView stays fixed while the
// reveal mask follows the top of the identity block, including interactive pops.
final class ProfilePhotoHeaderView: UIView {
    private let backdrop = ProfilePhotoBackdropView(frame: .zero)
    private let photoButton = UIButton(type: .custom)
    private let footer = UIView()
    private let pinnedTitle = UILabel()
    private var identity: UIView?
    private var measuredIdentitySize = CGSize.zero
    private weak var nameAnchor: UIView?
    private var photoHeight: CGFloat = 0
    private var identityTop: CGFloat = 0
    private var loadedThreadPhoto = false
    private var threadPhotoData: Data?
    private var isPinned = false
    var tracksIdentityRows = false
    private var identityBoundary: CGFloat = 0
    private var initialPosePending = true
    private var restingOffset: CGFloat = 0

    func snap(_ scroll: UIScrollView, velocity: CGFloat, target: UnsafeMutablePointer<CGPoint>) {
        let top = scroll.adjustedContentInset.top
        let current = scroll.contentOffset.y + top
        let proposed = target.pointee.y + top
        let end = max(restingOffset, identityTop - (window?.safeAreaInsets.top ?? 0))
        guard restingOffset > 0, current > 0 else { return }
        let limit = max(0, scroll.contentSize.height + scroll.adjustedContentInset.bottom + top - scroll.bounds.height)
        // Require actual finger travel to reveal the cover. A fast fling alone cannot open it.
        if backdrop.isCompact && proposed < restingOffset {
            target.pointee.y = min(limit, restingOffset) - top
        } else if !backdrop.isCompact && current < restingOffset && proposed <= current {
            target.pointee.y = -top
        } else if current > restingOffset && current < end && proposed >= restingOffset && abs(velocity) < 0.85 {
            target.pointee.y = min(limit, (current - restingOffset) > 0.55 * (end - restingOffset) ? end : restingOffset) - top
        } else if proposed > restingOffset && proposed < end {
            target.pointee.y = min(limit, proposed > (end + restingOffset) / 2 ? end : restingOffset) - top
        } else if proposed > 0 && proposed < restingOffset {
            target.pointee.y = min(limit, proposed > restingOffset * 0.44 ? restingOffset : 0) - top
        }
    }

    var photoView: UIImageView { backdrop.photoView }

    func install(in owner: OWSTableViewController2, onPhoto: @escaping () -> Void) {
        let table = owner.tableView
        owner.backgroundStyle = .clear
        owner.view.backgroundColor = .Signal.groupedBackground
        owner.overrideCellBackgroundColor = UIColor.Signal.secondaryGroupedBackground.withAlphaComponent(0.52)
        table.backgroundColor = .clear
        table.backgroundView = backdrop
        // Keep text legible without tinting the photograph to match the app theme.
        backdrop.onContrastChange = { [weak table] style in
            table?.overrideUserInterfaceStyle = style
        }
        table.contentInsetAdjustmentBehavior = .never
        table.alwaysBounceVertical = true
        table.sectionHeaderTopPadding = 0
        owner.setContentScrollView(table, for: .top)
        owner.navigationItem.largeTitleDisplayMode = .never
        pinnedTitle.font = .preferredFont(forTextStyle: .headline)
        pinnedTitle.adjustsFontForContentSizeCategory = true
        pinnedTitle.textAlignment = .center
        pinnedTitle.textColor = .Signal.label
        pinnedTitle.accessibilityTraits.insert(.header)
        pinnedTitle.alpha = 0
        pinnedTitle.accessibilityElementsHidden = true
        owner.navigationItem.titleView = pinnedTitle
        if #available(iOS 26, *) {
            table.topEdgeEffect.style = .soft
            table.topEdgeEffect.isHidden = true
        }
        photoButton.accessibilityLabel = OWSLocalizedString("CONTACT_SHARE_AVATAR_ROW_LABEL", comment: "Label for a contact photo.")
        photoButton.addAction(UIAction { _ in onPhoto() }, for: .primaryActionTriggered)
        addSubview(photoButton)
    }

    func setPhoto(_ image: UIImage?, surroundings: UIImage? = nil) {
        backdrop.setPhoto(image, surroundings: surroundings)
    }

    func setDecoration(_ badge: HolidayBadge?) {
        guard backdrop.decoration.badge != badge else { return }
        backdrop.setDecoration(badge)
        superview?.setNeedsLayout()
    }

    func updatePhoto(for thread: TSThread, force: Bool = false) {
        let selected = HolidayBadge.accountID(for: thread).flatMap { id in
            DependenciesBridge.shared.db.read { WhispCloud.snapshot($0, id: id)?.selected }
        }
        setDecoration(selected)
        let result = SSKEnvironment.shared.databaseStorageRef.read { tx -> (Data?, UIImage?)? in
            let manager = SSKEnvironment.shared.contactManagerImplRef
            let data: Data?
            if let contact = thread as? TSContactThread, !manager.shouldBlurContactAvatar(address: contact.contactAddress, tx: tx) {
                data = manager.avatarImageData(forAddress: contact.contactAddress, transaction: tx)
            } else if let group = thread as? TSGroupThread, !manager.shouldBlurGroupAvatar(groupId: group.groupId, tx: tx) {
                data = group.groupModel.avatarDataState.dataIfPresent
            } else {
                data = nil
            }
            guard force || !loadedThreadPhoto || threadPhotoData != data else { return nil }
            // AvatarBuilder handles privacy blur and generated avatars when raw data is unavailable.
            let image = data.flatMap { UIImage(data: $0) } ?? SSKEnvironment.shared.avatarBuilderRef.avatarImage(
                forThread: thread, diameterPixels: 1024, localUserDisplayMode: .asUser, transaction: tx,
            )
            return (data, image)
        }
        guard let (data, image) = result else { return }
        loadedThreadPhoto = true
        threadPhotoData = data
        setPhoto(image)
    }

    func setIdentity(_ content: UIView, name: String?, anchor: UIView? = nil) {
        identity?.removeFromSuperview()
        identity = content
        content.insetsLayoutMarginsFromSafeArea = false
        content.setContentCompressionResistancePriority(.required, for: .vertical)
        for child in (content as? UIStackView)?.arrangedSubviews ?? [] {
            if child is UILabel || child is UIButton {
                child.setContentCompressionResistancePriority(.required, for: .vertical)
            }
        }
        measuredIdentitySize = .zero
        nameAnchor = anchor ?? (content as? UIStackView)?.arrangedSubviews.first ?? content
        pinnedTitle.text = name
        addSubview(content)
        superview?.setNeedsLayout()
    }

    func showOverview(_ stack: UIStackView, name: String?) {
        photoButton.isHidden = true
        setIdentity(stack, name: name)
    }

    static func nameStack(_ name: String?, badge: UIImage?) -> UIStackView {
        let nameLabel = UILabel()
        nameLabel.font = UIFont.dynamicTypeFont(ofStandardSize: 26, weight: .semibold)
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.textColor = .Signal.label
        nameLabel.textAlignment = .center
        nameLabel.numberOfLines = 0
        nameLabel.text = name
        nameLabel.accessibilityTraits.insert(.header)
        let nameRow = UIStackView(arrangedSubviews: [nameLabel])
        nameRow.alignment = .center
        nameRow.spacing = 8
        if let badge {
            let emblem = UIImageView(image: badge)
            emblem.contentMode = .scaleAspectFit
            emblem.autoSetDimensions(to: CGSize(square: 22))
            nameRow.addArrangedSubview(emblem)
        }
        let stack = UIStackView(arrangedSubviews: [nameRow])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 4
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = .init(top: 0, leading: 20, bottom: 0, trailing: 20)
        return stack
    }

    func setLocalIdentity(name: String?, username: String?, badge: UIImage?, selectPhoto: @escaping () -> Void, editPhoto: @escaping () -> Void) {
        let stack = Self.nameStack(name, badge: badge)
        if let username, !username.isEmpty {
            let handle = UILabel()
            handle.font = .preferredFont(forTextStyle: .subheadline)
            handle.adjustsFontForContentSizeCategory = true
            handle.textColor = .Signal.secondaryLabel
            handle.text = username
            handle.numberOfLines = 0
            handle.textAlignment = .center
            stack.addArrangedSubview(handle)
        }
        var config: UIButton.Configuration
        if #available(iOS 26, *) {
            config = .glass()
        } else {
            config = .gray()
        }
        config.image = Theme.iconImage(.buttonCamera)
        config.imagePadding = 8
        config.cornerStyle = .capsule
        config.baseForegroundColor = .Signal.label
        config.title = OWSLocalizedString("CHANGE_AVATAR_BUTTON_LABEL", comment: "Button label to allow user to change avatar")
        config.titleAlignment = .center
        config.titleLineBreakMode = .byWordWrapping
        config.contentInsets = .init(top: 10, leading: 18, bottom: 10, trailing: 18)
        let edit = UIButton(configuration: config)
        let gallery = UIAction(
            title: OWSLocalizedString("SET_WALLPAPER_CHOOSE_PHOTO", comment: "Choose a photo from the library."),
            image: UIImage(systemName: "photo.on.rectangle"),
        ) { _ in selectPhoto() }
        let options = UIAction(
            title: OWSLocalizedString("AVATAR_SETTINGS_VIEW_SELECT_AN_AVATAR", comment: "Choose an avatar."),
            image: UIImage(systemName: "person.crop.square"),
        ) { _ in editPhoto() }
        edit.menu = UIMenu(children: [gallery, options])
        edit.showsMenuAsPrimaryAction = true
        edit.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        if let last = stack.arrangedSubviews.last { stack.setCustomSpacing(16, after: last) }
        stack.addArrangedSubview(edit)
        photoButton.accessibilityLabel = config.title
        setIdentity(stack, name: name)
    }

    func layout(in owner: OWSTableViewController2) {
        let table = owner.tableView
        let size = table.bounds.size
        guard let identity, size.width > 0, size.height > 0 else { return }
        let insets = owner.view.safeAreaInsets
        let width = max(1, size.width - insets.left - insets.right)
        if measuredIdentitySize.width != width {
            let fitted = identity.systemLayoutSizeFitting(
                CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel,
            )
            measuredIdentitySize = CGSize(width: width, height: fitted.height.rounded(.up))
        }
        let contentHeight = measuredIdentitySize.height
        // Keep the header's measured size stable throughout the scroll gesture.
        photoHeight = min(size.width * 1.08, size.height * 0.64).rounded()
        identityTop = photoHeight - min(58, photoHeight * 0.15)
        restingOffset = max(0, identityTop - insets.top - min(138, width * 0.35) - 28)
        let headerSize = CGSize(width: size.width, height: identityTop + contentHeight)
        let rowsHeight = max(0, table.contentSize.height - (table.tableHeaderView?.bounds.height ?? 0) - (table.tableFooterView?.bounds.height ?? 0))
        let footerSize = CGSize(width: size.width, height: max(insets.bottom, ceil(size.height - rowsHeight - contentHeight - insets.top + 48)))
        UIView.performWithoutAnimation {
            if table.tableHeaderView !== self || self.frame.size != headerSize {
                self.frame.size = headerSize
                table.tableHeaderView = self
            }
            if table.tableFooterView !== footer || footer.frame.size != footerSize {
                footer.frame.size = footerSize
                table.tableFooterView = footer
            }
            identity.frame = CGRect(x: insets.left, y: identityTop, width: width, height: contentHeight)
            identity.layoutIfNeeded()
            if initialPosePending, window != nil, insets.top > 0 {
                initialPosePending = false
                if backdrop.decoration.badge != nil {
                    table.contentOffset.y = restingOffset - table.adjustedContentInset.top
                }
            }
        }
        if tracksIdentityRows, table.numberOfSections > 0, table.numberOfRows(inSection: 0) > 0 {
            identityBoundary = table.rectForRow(at: IndexPath(row: 0, section: 0)).maxY
        }
        updateScroll(in: owner)
    }

    func updateScroll(in owner: OWSTableViewController2) {
        let table = owner.tableView
        guard table.tableHeaderView === self, let nameAnchor, photoHeight > 0 else { return }
        let offset = table.contentOffset.y + table.adjustedContentInset.top
        backdrop.reveal(height: photoHeight, identityTop: identityTop, offset: offset, boundary: identityBoundary)
        if backdrop.isCompact {
            let frame = backdrop.photoView.frame
            photoButton.frame = frame.offsetBy(dx: 0, dy: offset)
        } else {
            photoButton.frame = CGRect(x: 0, y: 0, width: table.bounds.width, height: identityTop)
        }
        let barCenter = owner.navigationController?.navigationBar.convert(
            owner.navigationController?.navigationBar.bounds ?? .zero, to: owner.view
        ).midY ?? owner.view.safeAreaInsets.top
        let distance = nameAnchor.convert(nameAnchor.bounds, to: owner.view).midY - barCenter
        let shouldPin = distance <= (isPinned ? 2 : 0)
        let progress: CGFloat = UIAccessibility.isReduceMotionEnabled
            ? (shouldPin ? 0 : 1)
            : max(0, min(1, distance / 26))
        nameAnchor.alpha = progress
        nameAnchor.accessibilityElementsHidden = shouldPin
        pinnedTitle.alpha = 1 - progress
        pinnedTitle.accessibilityElementsHidden = !shouldPin
        if shouldPin != isPinned {
            isPinned = shouldPin
            if #available(iOS 26, *) { table.topEdgeEffect.isHidden = !shouldPin }
        }
    }
}

private final class ProfilePhotoBackdropView: UIView {
    let photoView = UIImageView()
    private let diffuse = UIImageView()
    private let softened = UIImageView()
    var onContrastChange: ((UIUserInterfaceStyle) -> Void)?
    private let clearMask = CAGradientLayer()
    private let softMask = CAGradientLayer()
    private let bridge = CAShapeLayer()
    private let mergeBlur = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
    private let mergeShade = CAGradientLayer()
    private var rowBoundary: CGFloat = 0
    private let veil = CAGradientLayer()
    private let statusFade = CAGradientLayer()
    private var renderTask: Task<Void, Never>?
    private var revealHeight: CGFloat = 0
    private var offset: CGFloat = 0
    private var maskLength: CGFloat = 0
    private var identityTop: CGFloat = 0
    private(set) var isCompact = false
    let decoration = BadgeScene(frame: .zero)
    private var photoStyle: UIUserInterfaceStyle = .unspecified
    private var hasGeometry = false

    func setDecoration(_ badge: HolidayBadge?) {
        decoration.show(badge)
        onContrastChange?(badge == nil ? photoStyle : .dark)
        setNeedsLayout()
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        backgroundColor = .Signal.groupedBackground
        diffuse.contentMode = .scaleToFill
        addSubview(diffuse)
        addSubview(decoration)
        for imageView in [softened, photoView] {
            imageView.clipsToBounds = true
            imageView.contentMode = .scaleAspectFill
            addSubview(imageView)
        }
        photoView.layer.mask = clearMask
        softened.layer.mask = softMask
        layer.addSublayer(statusFade)
        mergeBlur.isUserInteractionEnabled = false
        mergeBlur.isHidden = true
        photoView.addSubview(mergeBlur)
        mergeShade.colors = [UIColor.black.cgColor, UIColor.black.withAlphaComponent(0.82).cgColor, UIColor.clear.cgColor]
        mergeShade.isHidden = true
        photoView.layer.addSublayer(mergeShade)
        bridge.fillColor = UIColor.black.cgColor
        layer.addSublayer(bridge)
        veil.colors = [UIColor.black.cgColor, UIColor.black.withAlphaComponent(0.5).cgColor, UIColor.clear.cgColor]
        decoration.layer.mask = veil
        let stops: [CGFloat] = [1, 0.98, 0.91, 0.72, 0.42, 0.16, 0.035, 0]
        for mask in [clearMask, softMask] {
            mask.colors = stops.map { UIColor.black.withAlphaComponent($0).cgColor }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setPhoto(_ image: UIImage?, surroundings: UIImage?) {
        renderTask?.cancel()
        photoView.image = image
        softened.image = nil
        diffuse.image = nil
        backgroundColor = image == nil ? .Signal.groupedBackground : .black
        if image == nil && decoration.badge == nil { onContrastChange?(.unspecified) }
        setNeedsLayout()
        guard let image else { return }
        renderTask = Task { [weak self] in
            guard let result = await ProfileBackdropRenderer.render(image, surroundings: surroundings),
                  !Task.isCancelled, let self else { return }
            self.diffuse.image = result.image
            self.softened.image = result.softened
            self.photoStyle = result.isDark ? .dark : .light
            if self.decoration.badge == nil { self.onContrastChange?(self.photoStyle) }
            self.setNeedsLayout()
        }
    }

    func reveal(height: CGFloat, identityTop: CGFloat, offset: CGFloat, boundary: CGFloat) {
        guard height != revealHeight || identityTop != self.identityTop || offset != self.offset || boundary != rowBoundary else { return }
        rowBoundary = boundary
        self.revealHeight = height
        self.identityTop = identityTop
        self.offset = offset
        updateGeometry()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateGeometry()
    }

    private func updateGeometry() {
        guard bounds.width > 0, revealHeight > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let pull = max(0, -offset)
        let scale = 1 + pull / revealHeight
        let width = bounds.width * scale
        let drift = min(max(0, offset), revealHeight)
        diffuse.frame = CGRect(x: (bounds.width - width) / 2, y: -drift, width: width, height: bounds.height * scale + drift)
        let surface: UIColor = traitCollection.userInterfaceStyle == .dark ? .black : .white
        statusFade.frame = CGRect(x: 0, y: 0, width: bounds.width, height: min(136, revealHeight * 0.5))
        statusFade.colors = [surface.withAlphaComponent(0.38).cgColor, surface.withAlphaComponent(0).cgColor]

        func smooth(_ value: CGFloat) -> CGFloat {
            let t = max(0, min(1, value))
            return t * t * (3 - 2 * t)
        }
        let reduced = UIAccessibility.isReduceMotionEnabled
        let length = revealHeight + pull
        let imageFrame = CGRect(x: (bounds.width - width) / 2, y: -max(0, offset), width: width, height: length)
        let top = window?.safeAreaInsets.top ?? 0
        let island = !reduced && traitCollection.userInterfaceIdiom == .phone && top >= 59
            && bounds.height > bounds.width && abs((window?.bounds.width ?? 0) - bounds.width) < 2
        let edge = island ? top - 11 : top
        let bottom = identityTop - offset - 12
        let base = min(138, bounds.width * 0.35)
        let decorated = decoration.badge != nil
        let previous = isCompact
        let rest = max(0, identityTop - top - base - 28)
        let snap = min(82, max(12, rest * 0.4))
        let openThreshold = min(snap * 0.4, rest * 0.12)
        isCompact = offset > (previous ? openThreshold : snap) || (decorated && rest == 0 && offset >= 0)
        let morph: CGFloat = isCompact ? 1 : 0
        let approach = smooth((offset - rest) / max(1, identityTop - top - rest))
        let joining = island && isCompact && approach > 0
        let linear = min(1, max(0, (offset - rest) / max(1, identityTop - top - rest)))
        let diameter = joining ? base + (32 - base) * linear : base * (1 - 0.58 * approach)
        let radius = diameter / 2
        let x = bounds.midX
        let circle = CGRect(x: x - radius, y: bottom - diameter, width: diameter, height: diameter)
        photoView.frame = isCompact ? circle : imageFrame
        photoView.layer.cornerRadius = isCompact ? radius : 0
        let join = joining ? smooth((approach - 0.08) / 0.75) : 0
        mergeBlur.isHidden = join == 0
        mergeShade.isHidden = join == 0
        bridge.isHidden = join == 0
        if join > 0 {
            mergeBlur.frame = photoView.bounds
            mergeBlur.alpha = min(1, 1.15 * join)
            mergeShade.frame = photoView.bounds
            mergeShade.locations = [0, NSNumber(value: Double(join * 0.84)), 1]
            mergeShade.opacity = Float(min(1, join * 1.8))

            // Use the circle's tangent for both sides of the neck.
            let angle = CGFloat.pi * (0.14 + 0.22 * join)
            let dx = radius * sin(angle)
            let y = circle.midY - radius * cos(angle)
            let shoulder = min(50, dx + 12 + 15 * join)
            let reach = min(radius * 0.55, max(0, y - edge) * 0.7)
            let capsuleY = edge - 5
            let path = UIBezierPath()
            path.move(to: CGPoint(x: x - shoulder, y: capsuleY))
            path.addCurve(to: CGPoint(x: x - dx, y: y),
                          controlPoint1: CGPoint(x: x - shoulder * 0.42, y: capsuleY),
                          controlPoint2: CGPoint(x: x - dx + reach * cos(angle), y: y - reach * sin(angle)))
            path.addArc(withCenter: CGPoint(x: x, y: circle.midY), radius: radius,
                        startAngle: -.pi / 2 - angle, endAngle: -.pi / 2 + angle, clockwise: true)
            path.addCurve(to: CGPoint(x: x + shoulder, y: capsuleY),
                          controlPoint1: CGPoint(x: x + dx - reach * cos(angle), y: y - reach * sin(angle)),
                          controlPoint2: CGPoint(x: x + shoulder * 0.42, y: capsuleY))
            path.close()
            bridge.path = path.cgPath
            bridge.opacity = Float(smooth(join * 2) * (1 - smooth((linear - 0.84) / 0.16)))
        }
        softened.frame = imageFrame
        softened.alpha = 1 - morph
        softened.isHidden = isCompact
        statusFade.opacity = Float(1 - morph)
        photoView.alpha = isCompact ? 1 - smooth((linear - 0.84) / 0.16) : 1
        diffuse.isHidden = decorated && isCompact
        backgroundColor = decorated && isCompact ? .black : .Signal.groupedBackground
        decoration.frame = bounds
        veil.frame = decoration.bounds
        if decorated {
            let boundary = rowBoundary > 0 ? rowBoundary : revealHeight + rest
            let height = max(1, boundary - offset)
            let feather = min(100, height * 0.36)
            veil.locations = [height - feather, height - feather * 0.46, height].map {
                NSNumber(value: Double(min(1, max(0, $0 / bounds.height))))
            }
            decoration.compress(height: height, baseline: max(1, boundary - rest),
                                toward: CGPoint(x: x, y: circle.midY),
                                from: CGPoint(x: x, y: identityTop - rest - 12 - base / 2),
                                progress: linear)
        }
        let oldAlpha = decoration.alpha
        decoration.alpha = decorated ? morph : 0
        if hasGeometry, !reduced, window != nil {
            if oldAlpha != decoration.alpha {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = decoration.layer.presentation()?.opacity ?? Float(oldAlpha)
                fade.toValue = decoration.alpha
                fade.duration = 0.24
                decoration.layer.add(fade, forKey: "theme")
            }
            if previous != isCompact {
                let spring = CASpringAnimation(keyPath: "transform.scale")
                spring.fromValue = isCompact ? 1.38 : 1.08
                spring.toValue = 1
                spring.mass = 0.7
                spring.stiffness = 370
                spring.damping = 19
                spring.duration = spring.settlingDuration
                photoView.layer.add(spring, forKey: "snap")
            }
        }
        hasGeometry = true
        if morph >= 1 {
            photoView.layer.mask = nil
            return
        }
        if photoView.layer.mask !== clearMask { photoView.layer.mask = clearMask }
        let feather = min(180, revealHeight * 0.44)
        if maskLength != length {
            maskLength = length
            let locations = (0...7).map { index in
                NSNumber(value: Double(1 - feather / length * (1 - CGFloat(index) / 7)))
            }
            clearMask.locations = locations
            softMask.locations = locations
        }
        clearMask.frame = CGRect(x: 0, y: -feather * 0.12 * (1 - morph), width: photoView.bounds.width, height: photoView.bounds.height + feather * morph)
        softMask.frame = softened.bounds
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) { setNeedsLayout() }
    }
}

private enum ProfileBackdropRenderer {
    private static let paletteContext = CIContext()

    @concurrent
    static func render(_ source: UIImage, surroundings: UIImage?) async -> (image: UIImage, softened: UIImage, isDark: Bool)? {
        guard !Task.isCancelled, let photo = source.normalized().resized(maxDimensionPixels: 360),
              let pixels = photo.cgImage else { return nil }
        let bandHeight = max(1, pixels.height * 2 / 5)
        let band = CGRect(x: 0, y: pixels.height - bandHeight, width: pixels.width, height: bandHeight)
        let lowerPhoto = pixels.cropping(to: band).map { UIImage(cgImage: $0) } ?? photo
        let baseBlur = (try? lowerPhoto.withGaussianBlur(radius: 22)) ?? lowerPhoto
        let outsideBlur = try? surroundings?.withGaussianBlur(radius: 24)
        let image: UIImage
        if let outsideBlur {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            image = UIGraphicsImageRenderer(size: baseBlur.size, format: format).image { _ in
                let bounds = CGRect(origin: .zero, size: baseBlur.size)
                baseBlur.draw(in: bounds)
                outsideBlur.draw(in: bounds, blendMode: .normal, alpha: 0.08)
            }
        } else {
            image = baseBlur
        }

        guard !Task.isCancelled else { return nil }
        let softened = (try? photo.withGaussianBlur(radius: 12)) ?? baseBlur
        let input = CIImage(cgImage: image.cgImage ?? pixels)
        return (image, softened, isDarkBackground(input))
    }

    private static func isDarkBackground(_ image: CIImage) -> Bool {
        let average = image.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: image.extent)])
        var rgba = [UInt8](repeating: 0, count: 4)
        rgba.withUnsafeMutableBytes { buffer in
            guard let bytes = buffer.baseAddress else { return }
            paletteContext.render(average, toBitmap: bytes, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        }
        func linear(_ component: UInt8) -> Double {
            let value = Double(component) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear(rgba[0]) + 0.7152 * linear(rgba[1]) + 0.0722 * linear(rgba[2])
        return luminance < 0.179
    }
}
