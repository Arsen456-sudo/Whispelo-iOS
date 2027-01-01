// SPDX-License-Identifier: AGPL-3.0-only
import SignalUI
import UIKit

final class BadgeRevealController: UIViewController {
    private let badge: HolidayBadge
    private let art: WinterBadgeArt
    private let celebrating: Bool
    private let account: UUID?
    private let wasActive: Bool
    private var played = false
    var pendingPurchase: UUID?
    private var awaitingConfirmation = false
    private let waiting = UIActivityIndicatorView(style: .large)
    private let details = UIStackView()
    private let controls = UIStackView()

    init(_ badge: HolidayBadge, celebrating: Bool = true) {
        self.badge = badge
        self.art = WinterBadgeArt(badge)
        self.celebrating = celebrating
        self.account = WhispCloud.current?.storeToken
        self.wasActive = WhispCloud.selected == badge
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        modalTransitionStyle = .crossDissolve
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        let scene = BadgeScene(frame: view.bounds)
        scene.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(scene)
        scene.show(badge)
        let scroll = UIScrollView()
        view.addSubview(scroll)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let title = whispLabel(.largeTitle)
        title.text = badge.title
        title.accessibilityTraits.insert(.header)
        let caption = whispLabel(.headline)
        caption.text = celebrating ? "Бейдж у вашій колекції" : badge.collection.title
        let subtitle = BadgeTierLabel()
        subtitle.configure(badge.rarity)
        subtitle.text = badge.rarity.title
        if !celebrating, let timestamp = WhispCloud.current?.badges[badge.rawValue] {
            subtitle.text = badge.rarity.title + " · " + Date(timeIntervalSince1970: timestamp).formatted(date: .long, time: .omitted)
        }
        details.axis = .vertical
        details.spacing = 7
        for label in [caption, title, subtitle] {
            label.textColor = .white
            label.numberOfLines = 0
            label.textAlignment = .center
            details.addArrangedSubview(label)
        }
        subtitle.textColor = badge.rarity.tint
        let action = whispButton(wasActive ? "Зняти бейдж" : "Застосувати біля імені", primary: true) { [weak self] in self?.apply() }
        let close = whispButton("Готово") { [weak self] in self?.dismiss(animated: true) }
        controls.axis = .vertical
        controls.spacing = 12
        controls.addArrangedSubview(action)
        controls.addArrangedSubview(close)
        let stack = UIStackView(arrangedSubviews: [art, details, controls])
        stack.axis = .vertical
        stack.spacing = 24
        stack.setCustomSpacing(42, after: details)
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        let safe = view.safeAreaLayoutGuide
        let content = scroll.contentLayoutGuide
        let frame = scroll.frameLayoutGuide
        let center = stack.centerYAnchor.constraint(equalTo: content.centerYAnchor)
        center.priority = .required
        let fit = content.heightAnchor.constraint(equalTo: frame.heightAnchor)
        fit.priority = .defaultLow
        let top = stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 24)
        top.priority = UILayoutPriority(100)
        let height = art.heightAnchor.constraint(equalTo: frame.heightAnchor, multiplier: 0.4)
        height.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: safe.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            stack.widthAnchor.constraint(equalTo: frame.widthAnchor, constant: -48),
            stack.topAnchor.constraint(greaterThanOrEqualTo: content.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -24),
            content.heightAnchor.constraint(greaterThanOrEqualTo: frame.heightAnchor),
            center, height, fit, top,
            art.heightAnchor.constraint(greaterThanOrEqualToConstant: 160),
            art.heightAnchor.constraint(lessThanOrEqualToConstant: 350),
        ])
        if pendingPurchase != nil {
            art.alpha = 0.48
            details.isHidden = true
            controls.isHidden = true
            waiting.accessibilityLabel = "Підтвердження купівлі"
            stack.addArrangedSubview(waiting)
            waiting.startAnimating()
        } else if celebrating && !UIAccessibility.isReduceMotionEnabled {
            art.alpha = 0
            details.alpha = 0
            controls.alpha = 0
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard celebrating, !played, !awaitingConfirmation else { return }
        if let pendingPurchase {
            awaitingConfirmation = true
            Task {
                do {
                    let result = try await WhispCloud.perform("buy", item: badge.rawValue, account: pendingPurchase)
                    guard result.badges[badge.rawValue] != nil else { throw WhispCloud.Failure.invalid }
                    self.pendingPurchase = nil
                    awaitingConfirmation = false
                    waiting.stopAnimating()
                    waiting.removeFromSuperview()
                    details.alpha = 0
                    controls.alpha = 0
                    details.isHidden = false
                    controls.isHidden = false
                    view.layoutIfNeeded()
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    celebrate()
                } catch {
                    dismiss(animated: false) { OWSActionSheets.showErrorAlert(message: error.localizedDescription) }
                }
            }
        } else {
            celebrate()
        }
    }

    private func celebrate() {
        played = true
        guard !UIAccessibility.isReduceMotionEnabled else {
            art.alpha = 1
            details.alpha = 1
            controls.alpha = 1
            return
        }
        art.transform = CGAffineTransform(scaleX: 0.12, y: 0.12).rotated(by: -0.5)
        let origin = art.convert(CGPoint(x: art.bounds.midX, y: art.bounds.midY), to: view)
        let count: Int
        let symbol: String
        let rings: Int
        switch badge.rarity {
        case .rare: (count, symbol, rings) = (14, "sparkle", 0)
        case .epic: (count, symbol, rings) = (22, "diamond.fill", 1)
        case .legendary: (count, symbol, rings) = (34, "star.fill", 2)
        case .limited: (count, symbol, rings) = (46, "flame.fill", 3)
        }
        for index in 0..<rings {
            let halo = UIView(frame: CGRect(x: origin.x - 40, y: origin.y - 40, width: 80, height: 80))
            halo.layer.cornerRadius = 40
            halo.layer.borderColor = (index == 1 ? UIColor.systemYellow : badge.rarity.tint).cgColor
            halo.layer.borderWidth = 1.4
            halo.alpha = 0
            view.insertSubview(halo, at: 1)
            UIView.animateKeyframes(withDuration: 0.76, delay: Double(index) * 0.14, options: []) {
                UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 0.14) { halo.alpha = 0.9 }
                UIView.addKeyframe(withRelativeStartTime: 0.14, relativeDuration: 0.86) { halo.alpha = 0 }
                UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 1) {
                    halo.transform = CGAffineTransform(scaleX: 5, y: 5)
                }
            } completion: { _ in halo.removeFromSuperview() }
        }
        for i in 0..<count {
            let angle = CGFloat(i) * 2 * .pi / CGFloat(count)
            let radius = min(view.bounds.width * 0.62, 250) * CGFloat(70 + (i * 23) % 40) / 100
            let spark = UIImageView(image: UIImage(systemName: i.isMultiple(of: 3) ? symbol : "circle.fill"))
            spark.tintColor = i.isMultiple(of: 2) ? .white : badge.rarity.tint
            spark.frame.size = CGSize(square: i.isMultiple(of: 3) ? 18 : 6)
            spark.center = origin
            view.insertSubview(spark, at: 1)
            UIView.animate(withDuration: 0.9 + Double(i % 5) * 0.13, delay: 0.08, options: .curveEaseOut) {
                spark.center = CGPoint(x: origin.x + radius * cos(angle), y: origin.y + radius * sin(angle))
                spark.alpha = 0
                spark.transform = CGAffineTransform(rotationAngle: .pi).scaledBy(x: 0.3, y: 0.3)
            } completion: { _ in spark.removeFromSuperview() }
        }
        UIView.animate(withDuration: 0.8, delay: 0, usingSpringWithDamping: 0.58, initialSpringVelocity: 1) {
            self.art.alpha = 1
            self.art.transform = .identity
        }
        for (i, group) in [details, controls].enumerated() {
            group.transform = CGAffineTransform(translationX: 0, y: 22)
            UIView.animate(withDuration: 0.44, delay: 0.22 + Double(i) * 0.16, options: .curveEaseOut) {
                group.alpha = 1
                group.transform = .identity
            }
        }
    }

    private func apply() {
        guard let account else {
            WhispCloud.preview(wasActive ? nil : badge)
            dismiss(animated: true)
            return
        }
        controls.isUserInteractionEnabled = false
        Task {
            defer { controls.isUserInteractionEnabled = true }
            do {
                try await WhispCloud.perform(wasActive ? "clear" : "equip", item: badge.rawValue, account: account)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                dismiss(animated: true)
            } catch {
                let alert = UIAlertController(title: badge.title, message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                present(alert, animated: true)
            }
        }
    }
}
