// SPDX-License-Identifier: AGPL-3.0-only
import SignalUI
import UIKit

final class WinterBadgeGrid: UIView {
    init(_ badges: [HolidayBadge], onTap: @escaping (HolidayBadge) -> Void) {
        super.init(frame: .zero)
        let rows = UIStackView()
        rows.axis = .vertical
        rows.spacing = 10
        rows.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rows)
        let fill = rows.widthAnchor.constraint(equalTo: widthAnchor)
        fill.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            rows.centerXAnchor.constraint(equalTo: centerXAnchor),
            rows.topAnchor.constraint(equalTo: topAnchor),
            rows.bottomAnchor.constraint(equalTo: bottomAnchor),
            rows.widthAnchor.constraint(lessThanOrEqualToConstant: 440),
            fill,
        ])

        let columns = min(3, max(1, badges.count))
        for start in stride(from: 0, to: badges.count, by: columns) {
            let row = UIStackView()
            row.spacing = rows.spacing
            row.distribution = .fillEqually
            rows.addArrangedSubview(row)
            for index in start..<(start + columns) {
                guard index < badges.count else {
                    row.addArrangedSubview(UIView())
                    continue
                }
                let badge = badges[index]
                let card = Self.card(badge)
                card.addAction(UIAction { _ in onTap(badge) }, for: .touchUpInside)
                row.addArrangedSubview(card)
                if index == start {
                    row.heightAnchor.constraint(equalTo: card.widthAnchor).isActive = true
                }
            }
        }
    }

    required init?(coder: NSCoder) { nil }

    private static func card(_ badge: HolidayBadge) -> BadgeGlassCard {
        let button = BadgeGlassCard()
        button.accessibilityLabel = badge.title
        let art = WinterBadgeArt(badge)
        let label = UILabel()
        label.text = badge.title
        label.textAlignment = .center
        label.font = .preferredFont(forTextStyle: .caption1)
        label.adjustsFontForContentSizeCategory = true
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.7
        label.isAccessibilityElement = false
        art.translatesAutoresizingMaskIntoConstraints = false
        label.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(art)
        button.addSubview(label)
        NSLayoutConstraint.activate([
            art.topAnchor.constraint(equalTo: button.topAnchor, constant: 6),
            art.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 6),
            art.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -6),
            art.bottomAnchor.constraint(equalTo: label.topAnchor, constant: -2),
            label.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 5),
            label.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -5),
            label.heightAnchor.constraint(lessThanOrEqualTo: button.heightAnchor, multiplier: 0.25),
            label.bottomAnchor.constraint(equalTo: button.bottomAnchor, constant: -8),
        ])
        return button
    }
}

final class BadgeGlassCard: UIControl {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityTraits = .button
        let material: UIVisualEffect
        if #available(iOS 26, *) {
            let glass = UIGlassEffect(style: .regular)
            glass.isInteractive = false
            material = glass
        } else {
            material = UIBlurEffect(style: .systemThinMaterial)
        }
        let pane = UIVisualEffectView(effect: material)
        pane.isUserInteractionEnabled = false
        pane.layer.cornerCurve = .continuous
        pane.layer.cornerRadius = 22
        pane.clipsToBounds = true
        addSubview(pane)
        pane.autoPinEdgesToSuperviewEdges()
    }

    required init?(coder: NSCoder) { nil }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.82 : 1 }
    }
}

extension HolidayBadge {
    func isVisibleOnMarket(_ state: String?) -> Bool {
        state == "live" || (rarity == .limited && state == "paused")
    }
}

final class BadgeTierLabel: UILabel {
    private let shine = CAGradientLayer()
    private let stencil = UILabel()

    func configure(_ tier: HolidayBadge.Rarity) {
        text = tier.title
        font = .preferredFont(forTextStyle: .caption1).bold()
        adjustsFontForContentSizeCategory = true
        textColor = tier.tint
        textAlignment = .center
        shine.colors = [UIColor.clear.cgColor, UIColor.white.withAlphaComponent(0.52).cgColor, UIColor.clear.cgColor]
        shine.startPoint = CGPoint(x: 0, y: 0.45)
        shine.endPoint = CGPoint(x: 1, y: 0.55)
        shine.locations = [-0.4, -0.2, 0]
        layer.addSublayer(shine)
        shine.mask = stencil.layer
        NotificationCenter.default.addObserver(self, selector: #selector(updateMotion), name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        shine.frame = bounds
        stencil.frame = bounds
        stencil.text = text
        stencil.font = font
        stencil.textAlignment = textAlignment
        stencil.numberOfLines = numberOfLines
        stencil.adjustsFontSizeToFitWidth = adjustsFontSizeToFitWidth
        stencil.minimumScaleFactor = minimumScaleFactor
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateMotion()
    }

    @objc private func updateMotion() {
        shine.removeAllAnimations()
        guard window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
        let sweep = CAKeyframeAnimation(keyPath: "locations")
        sweep.values = [[-0.4, -0.2, 0], [1, 1.2, 1.4], [1, 1.2, 1.4]]
        sweep.keyTimes = [0, 0.36, 1]
        sweep.duration = 4.6
        sweep.repeatCount = .infinity
        shine.add(sweep, forKey: "highlight")
    }
}
