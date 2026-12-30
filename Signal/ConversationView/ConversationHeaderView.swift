//
// Copyright 2018 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import SignalServiceKit
import SignalUI

protocol ConversationHeaderViewDelegate: AnyObject {
    func didTapConversationHeaderView(_ conversationHeaderView: ConversationHeaderView)
    func didTapConversationHeaderViewAvatar(_ conversationHeaderView: ConversationHeaderView)
}

class ConversationHeaderView: UIView {

    weak var delegate: ConversationHeaderViewDelegate?

    let whisp = WhispCanvas()
    var openWhisp: (() -> Void)?

    var titleIcon: UIImage? {
        get {
            return titleIconView.image
        }
        set {
            titleIconView.image = newValue
            titleIconView.isHidden = newValue == nil
        }
    }

    let titleLabel: UILabel = {
        let label = UILabel()
        label.textColor = UIColor.Signal.label
        label.lineBreakMode = .byTruncatingTail
        label.font = .systemFont(ofSize: 17, weight: .semibold)
        label.setContentHuggingHigh()
        return label
    }()

    let subtitleLabel: UILabel = {
        let label = UILabel()
        label.textColor = .Signal.label
        label.lineBreakMode = .byTruncatingTail
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.setContentHuggingHigh()
        return label
    }()

    private let titleIconView: UIImageView = {
        let titleIconView = UIImageView()
        titleIconView.isHidden = true
        titleIconView.contentMode = .scaleAspectFit
        titleIconView.setCompressionResistanceHigh()
        return titleIconView
    }()

    @available(iOS, deprecated: 26)
    private var useCompactVerticalLayout: Bool {
        // iPhones in portrait, iPads etc.
        if traitCollection.verticalSizeClass == .regular { return false }

        // Most recent iOS versions (starting with 17) seem to always have 44 dp navigation bar,
        // even on smaller devices in landscape.
        if bounds.size.height >= 44 { return false }

        return true
    }

    private var avatarSizeClass: ConversationAvatarView.Configuration.SizeClass {
        // One size for the navigation bar on iOS 26.
        if #available(iOS 26, *) { return .forty }

        return useCompactVerticalLayout ? .twentyFour : .thirtySix
    }

    private(set) lazy var avatarView = ConversationAvatarView(
        sizeClass: avatarSizeClass,
        localUserDisplayMode: .noteToSelf,
    )

    override init(frame: CGRect) {
        super.init(frame: frame)

        // Fixed size for "Verified" checkmark.
        titleIconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            titleIconView.heightAnchor.constraint(equalToConstant: 16),
            titleIconView.widthAnchor.constraint(equalTo: titleIconView.heightAnchor),
        ])

        let titleColumns = UIStackView(arrangedSubviews: [titleLabel, titleIconView])
        titleColumns.alignment = .center
        titleColumns.spacing = 5
        titleColumns.translatesAutoresizingMaskIntoConstraints = false
        // There is a strange bug where an initial height of 0
        // breaks the layout, so set an initial height.
        titleColumns.heightAnchor.constraint(greaterThanOrEqualToConstant: titleLabel.font.lineHeight.rounded(.up)).isActive = true

        let textRows = UIStackView(arrangedSubviews: [titleColumns, subtitleLabel])
        textRows.axis = .vertical
        textRows.alignment = .leading
        textRows.distribution = .fill
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        subtitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        whisp.compact = true
        whisp.isHidden = true
        whisp.isUserInteractionEnabled = false
        whisp.openDetail = { [weak self] in self?.openWhisp?() }
        let width = whisp.widthAnchor.constraint(equalToConstant: 36)
        width.priority = .defaultHigh
        width.isActive = true
        whisp.heightAnchor.constraint(equalTo: whisp.widthAnchor).isActive = true
        let rootStack = UIStackView(arrangedSubviews: [avatarView, textRows, whisp])
        rootStack.isLayoutMarginsRelativeArrangement = true
        rootStack.axis = .horizontal
        rootStack.alignment = .center
        rootStack.spacing = 8

        if #available(iOS 26, *) {
            rootStack.directionalLayoutMargins = .init(top: 2, leading: 2, bottom: 2, trailing: 8)
            rootStack.heightAnchor.constraint(equalToConstant: 44).isActive = true
        } else {
            rootStack.directionalLayoutMargins = .init(hMargin: 0, vMargin: 4)
        }

        addSubview(rootStack)
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            rootStack.topAnchor.constraint(equalTo: topAnchor),
            rootStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            rootStack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            rootStack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        rootStack.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(didTapView)))
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(threadViewModel: ThreadViewModel) {
        avatarView.updateWithSneakyTransactionIfNecessary { config in
            if threadViewModel.threadRecord.isReleaseNotesThread {
                config.dataSource = .asset(avatar: AvatarBuilder.releaseNotesIcon(), badge: nil)
            } else {
                config.dataSource = .thread(threadViewModel.threadRecord)
            }

            config.storyConfiguration = .autoUpdate()
            config.applyConfigurationSynchronously()
        }
    }

    override var bounds: CGRect {
        didSet {
            if #unavailable(iOS 26), oldValue.height != bounds.height {
                updateVerticalLayoutIfNecessary()
            }
        }
    }

    override var intrinsicContentSize: CGSize {
        // Grow to fill as much of the navbar as possible.
        return .init(width: .greatestFiniteMagnitude, height: UIView.noIntrinsicMetric)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)

        if #unavailable(iOS 26), traitCollection.verticalSizeClass != previousTraitCollection?.verticalSizeClass {
            updateVerticalLayoutIfNecessary()
        }
    }

    @available(iOS, deprecated: 26)
    private func updateVerticalLayoutIfNecessary() {
        avatarView.updateWithSneakyTransactionIfNecessary { config in
            config.sizeClass = avatarSizeClass
        }
        // Single line of text when vertically compact layout.
        subtitleLabel.isHidden = useCompactVerticalLayout
    }

    // MARK: Spinning Title

    func updateTitleSpinning() {
        let key = "spin"
        if InMemorySettings.spinningConversationTitle, !UIAccessibility.isReduceMotionEnabled {
            guard layer.animation(forKey: key) == nil else { return }
            let animation = CABasicAnimation(keyPath: "transform.rotation.z")
            animation.toValue = NSNumber(value: Double.pi * 2)
            animation.duration = 1
            animation.isCumulative = true
            animation.repeatCount = .greatestFiniteMagnitude
            layer.add(animation, forKey: key)
        } else {
            layer.removeAnimation(forKey: key)
        }
    }

    // MARK: Delegate Methods

    @objc
    private func didTapView(tapGesture: UITapGestureRecognizer) {
        guard let delegate, tapGesture.state == .recognized else {
            return
        }

        if !whisp.isHidden, whisp.bounds.insetBy(dx: -4, dy: -4).contains(tapGesture.location(in: whisp)) {
            openWhisp?()
            return
        }
        if avatarView.bounds.contains(tapGesture.location(in: avatarView)) {
            delegate.didTapConversationHeaderViewAvatar(self)
            return
        }

        delegate.didTapConversationHeaderView(self)
    }
}
