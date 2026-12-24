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
    private var loadedThreadPhoto = false
    private var threadPhotoData: Data?
    private var isPinned = false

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

    func updatePhoto(for thread: TSThread, force: Bool = false) {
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
        measuredIdentitySize = .zero
        nameAnchor = anchor ?? (content as? UIStackView)?.arrangedSubviews.first ?? content
        pinnedTitle.text = name
        addSubview(content)
        superview?.setNeedsLayout()
    }

    func setLocalIdentity(name: String?, username: String?, badge: UIImage?, editPhoto: @escaping () -> Void) {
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
        let edit = UIButton(configuration: config, primaryAction: UIAction { _ in editPhoto() })
        edit.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        if let last = stack.arrangedSubviews.last { stack.setCustomSpacing(16, after: last) }
        stack.addArrangedSubview(edit)
        photoButton.accessibilityLabel = config.title
        setIdentity(stack, name: name, anchor: nameRow)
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
        let crop = ExperimentalProfileDesign.cropSize
        let croppedHeight = min(size.width * crop.height / crop.width, size.height * 0.56)
        // Reveal more of the existing fade area without zooming the photograph.
        let ideal = min(croppedHeight + 26, size.height * 0.60)
        let remaining = size.height - insets.bottom - contentHeight - 80
        photoHeight = max(insets.top + 44, min(ideal, max(size.height * 0.32, remaining))).rounded()
        let headerSize = CGSize(width: size.width, height: photoHeight + contentHeight)
        let footerSize = CGSize(width: size.width, height: insets.bottom)
        UIView.performWithoutAnimation {
            if table.tableHeaderView !== self || self.frame.size != headerSize {
                self.frame.size = headerSize
                table.tableHeaderView = self
            }
            if table.tableFooterView !== footer || footer.frame.size != footerSize {
                footer.frame.size = footerSize
                table.tableFooterView = footer
            }
            photoButton.frame = CGRect(x: 0, y: 0, width: size.width, height: photoHeight)
            identity.frame = CGRect(x: insets.left, y: photoHeight, width: width, height: contentHeight)
            identity.layoutIfNeeded()
        }
        updateScroll(in: owner)
    }

    func updateScroll(in owner: OWSTableViewController2) {
        let table = owner.tableView
        guard table.tableHeaderView === self, let nameAnchor, photoHeight > 0 else { return }
        let offset = table.contentOffset.y + table.adjustedContentInset.top
        backdrop.reveal(height: photoHeight, offset: offset)
        let distance = photoHeight + nameAnchor.frame.midY - offset - owner.view.safeAreaInsets.top
        let shouldPin = distance <= (isPinned ? 2 : 0)
        let progress: CGFloat = UIAccessibility.isReduceMotionEnabled
            ? (shouldPin ? 0 : 1)
            : max(0, min(1, distance / 20))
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
    private let statusFade = CAGradientLayer()
    private var renderTask: Task<Void, Never>?
    private var revealHeight: CGFloat = 0
    private var offset: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        backgroundColor = .Signal.groupedBackground
        diffuse.contentMode = .scaleToFill
        addSubview(diffuse)
        for imageView in [softened, photoView] {
            imageView.clipsToBounds = true
            imageView.contentMode = .scaleAspectFill
            addSubview(imageView)
        }
        photoView.layer.mask = clearMask
        softened.layer.mask = softMask
        layer.addSublayer(statusFade)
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
        if image == nil { onContrastChange?(.unspecified) }
        setNeedsLayout()
        guard let image else { return }
        renderTask = Task { [weak self] in
            guard let result = await ProfileBackdropRenderer.render(image, surroundings: surroundings),
                  !Task.isCancelled, let self else { return }
            self.diffuse.image = result.image
            self.softened.image = result.softened
            self.onContrastChange?(result.isDark ? .dark : .light)
            self.setNeedsLayout()
        }
    }

    func reveal(height: CGFloat, offset: CGFloat) {
        guard height != self.revealHeight || offset != self.offset else { return }
        if self.revealHeight != height {
            self.revealHeight = height
            setNeedsLayout()
        }
        self.offset = offset
        updateMasks()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, revealHeight > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        diffuse.frame = bounds
        let surface: UIColor = traitCollection.userInterfaceStyle == .dark ? .black : .white
        // Keep the face framed like the crop editor. Only the two feathered
        // boundaries move, never the photo, and no blur is computed while scrolling.
        let imageFrame = CGRect(x: 0, y: 0, width: bounds.width, height: revealHeight + 6)
        photoView.frame = imageFrame
        softened.frame = imageFrame
        statusFade.frame = CGRect(x: 0, y: 0, width: bounds.width, height: min(136, revealHeight * 0.5))
        statusFade.colors = [surface.withAlphaComponent(0.38).cgColor, surface.withAlphaComponent(0).cgColor]
        let length = imageFrame.height
        let feather = min(190, revealHeight * 0.48)
        let locations = (0...7).map { index in
            let fraction = 1 - CGFloat(index) / 7
            return NSNumber(value: Double(1 - feather / length * fraction))
        }
        clearMask.locations = locations
        softMask.locations = locations
        updateMasks()
    }

    private func updateMasks() {
        let length = revealHeight + 6
        let edge = min(length, revealHeight - offset)
        let feather = min(190, revealHeight * 0.48)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        clearMask.frame = CGRect(x: 0, y: edge - length - feather * 0.16, width: bounds.width, height: length)
        softMask.frame = CGRect(x: 0, y: edge - length, width: bounds.width, height: length)
        CATransaction.commit()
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
