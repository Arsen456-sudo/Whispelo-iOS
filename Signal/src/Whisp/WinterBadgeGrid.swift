// SPDX-License-Identifier: AGPL-3.0-only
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

        let columns = 3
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

    private static func card(_ badge: HolidayBadge) -> UIButton {
        var config: UIButton.Configuration
        if #available(iOS 26, *) {
            config = .glass()
        } else {
            config = .plain()
            config.background.visualEffect = UIBlurEffect(style: .systemThinMaterial)
        }
        config.cornerStyle = .fixed
        config.background.cornerRadius = 20
        config.contentInsets = .zero
        let button = UIButton(configuration: config)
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
