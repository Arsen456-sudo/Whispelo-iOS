//
// Copyright 2020 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import UIKit
import SignalServiceKit
import SignalUI

@MainActor
class Megaphone {
    struct Button {
        let title: String
        let action: () -> Void
    }

    let experienceUpgrade: ExperienceUpgrade
    var image: UIImage?
    var imageContentMode: UIView.ContentMode = .scaleAspectFit
    var titleText: String?
    var bodyText: String?
    var buttons: [Button] = []

    init(experienceUpgrade: ExperienceUpgrade) {
        self.experienceUpgrade = experienceUpgrade
    }

    var canPresent: Bool {
        guard let titleText, let bodyText, (1...2).contains(buttons.count) else { return false }
        return ([titleText, bodyText] + buttons.map { $0.title }).allSatisfy {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    func buildView() -> MegaphoneView? {
        guard canPresent, let titleText, let bodyText else { return nil }

        return MegaphoneView(
            image: image,
            imageContentMode: imageContentMode,
            titleText: titleText,
            bodyText: bodyText,
            buttons: buttons,
        )
    }

    func snoozeButton(
        fromViewController: UIViewController,
        snoozeTitle: String,
    ) -> Button {
        return Button(title: snoozeTitle) { [weak self, weak fromViewController] in
            guard let self, let fromViewController else { return }

            markAsSnoozedWithSneakyTransaction()
            fromViewController.presentToast(text: MegaphoneStrings.weWillRemindYouLater)
        }
    }

    // MARK: -

    func markAsSnoozedWithSneakyTransaction() {
        let db = DependenciesBridge.shared.db
        let experienceUpgradeStore = ExperienceUpgradeStore()

        db.write { tx in
            experienceUpgradeStore.markAsSnoozed(
                experienceUpgrade: experienceUpgrade,
                tx: tx,
            )
        }

        NotificationCenter.default.post(name: .megaphoneStateDidChange, object: nil)
    }

    func markAsCompleteWithSneakyTransaction() {
        let db = DependenciesBridge.shared.db
        let experienceUpgradeStore = ExperienceUpgradeStore()

        db.write { tx in
            experienceUpgradeStore.markAsComplete(
                experienceUpgrade: experienceUpgrade,
                tx: tx,
            )
        }

        NotificationCenter.default.post(name: .megaphoneStateDidChange, object: nil)
    }
}

// MARK: -

class MegaphoneView: UIView {
    private let titleText: String
    private let bodyText: String
    private let buttons: [Megaphone.Button]
    private weak var presenter: UIViewController?
    private weak var details: UIAlertController?

    fileprivate init(
        image: UIImage?,
        imageContentMode: UIView.ContentMode,
        titleText: String,
        bodyText: String,
        buttons: [Megaphone.Button],
    ) {
        self.titleText = titleText
        self.bodyText = bodyText
        self.buttons = buttons
        super.init(frame: .zero)

        let glass: UIVisualEffectView
        if #available(iOS 26, *) {
            glass = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
            glass.cornerConfiguration = .uniformCorners(radius: .fixed(24))
        } else {
            glass = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
            glass.layer.cornerRadius = 24
            glass.layer.cornerCurve = .continuous
        }
        glass.clipsToBounds = true
        addSubview(glass)
        glass.autoPinEdgesToSuperviewEdges()

        let content = glass.contentView
        let icon = UIImageView(image: image ?? UIImage(systemName: "bell"))
        icon.contentMode = imageContentMode == .scaleAspectFill ? .scaleAspectFill : .scaleAspectFit
        icon.clipsToBounds = true
        if icon.contentMode == .scaleAspectFill { icon.layer.cornerRadius = 17 }
        icon.isAccessibilityElement = false

        let title = UILabel()
        title.text = titleText
        title.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .systemFont(ofSize: 15, weight: .semibold))
        title.adjustsFontForContentSizeCategory = true
        title.textColor = .label
        title.textAlignment = .center
        title.numberOfLines = 2
        title.lineBreakMode = .byTruncatingTail
        title.isAccessibilityElement = false

        let info = UIButton(type: .system)
        info.setImage(UIImage(systemName: "exclamationmark.circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 21, weight: .medium)), for: .normal)
        info.tintColor = .label
        info.accessibilityLabel = titleText
        info.accessibilityIdentifier = "Megaphone.details"
        info.addTarget(self, action: #selector(showDetails), for: .touchUpInside)

        for item in [icon as UIView, title, info] {
            item.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(item)
        }
        // Equal side slots keep the title on the center line, including in RTL.
        let compactHeight = heightAnchor.constraint(equalToConstant: 48)
        compactHeight.priority = .defaultLow
        NSLayoutConstraint.activate([
            compactHeight,
            heightAnchor.constraint(greaterThanOrEqualToConstant: 48),
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 34),
            icon.heightAnchor.constraint(equalTo: icon.widthAnchor),
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 50),
            title.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -50),
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
            title.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 7),
            info.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
            info.centerYAnchor.constraint(equalTo: centerYAnchor),
            info.widthAnchor.constraint(equalToConstant: 44),
            info.heightAnchor.constraint(equalTo: info.widthAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func present(fromViewController: UIViewController) {
        presenter = fromViewController
        if let list = fromViewController as? ChatListViewController {
            list.installMegaphone(self)
        } else {
            fromViewController.view.addSubview(self)
            autoPinEdge(toSuperviewSafeArea: .leading, withInset: 16)
            autoPinEdge(toSuperviewSafeArea: .trailing, withInset: 16)
            autoPinEdge(toSuperviewSafeArea: .top, withInset: 4)
        }
    }

    func dismiss() {
        if let details, !details.isBeingDismissed {
            details.dismiss(animated: false)
        }
        (presenter as? ChatListViewController)?.removeMegaphone(self)
        removeFromSuperview()
        presenter = nil
    }

    @objc private func showDetails() {
        guard let presenter, window != nil, presenter.presentedViewController == nil else { return }
        let alert = makeDetailsAlert()
        details = alert
        presenter.present(alert, animated: true)
    }

    func makeDetailsAlert() -> UIAlertController {
        let alert = UIAlertController(title: titleText, message: bodyText, preferredStyle: .alert)
        // Secondary actions can open a device or a help page, not just snooze.
        for index in buttons.indices.reversed() {
            let button = buttons[index]
            let action = UIAlertAction(title: button.title, style: .default) { [weak alert] _ in
                // Some actions present another controller. Wait for UIKit to finish dismissal.
                if let coordinator = alert?.transitionCoordinator, alert?.isBeingDismissed == true,
                   coordinator.animate(alongsideTransition: nil, completion: { _ in button.action() }) {
                    return
                }
                button.action()
            }
            alert.addAction(action)
            if index == 0 { alert.preferredAction = action }
        }
        if buttons.count == 1 {
            alert.addAction(UIAlertAction(title: CommonStrings.dismissButton, style: .cancel))
        }
        return alert
    }
}
