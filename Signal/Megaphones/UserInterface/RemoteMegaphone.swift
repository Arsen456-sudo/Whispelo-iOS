//
// Copyright 2022 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import SignalServiceKit
import SignalUI

class RemoteMegaphone: Megaphone {
    private let megaphoneModel: RemoteMegaphoneModel

    init(
        experienceUpgrade: ExperienceUpgrade,
        remoteMegaphoneModel: RemoteMegaphoneModel,
        fromViewController: UIViewController,
    ) {
        megaphoneModel = remoteMegaphoneModel

        super.init(experienceUpgrade: experienceUpgrade)

        titleText = megaphoneModel.translation.title
        bodyText = megaphoneModel.translation.body

        if megaphoneModel.translation.hasImage {
            let imageLocalUrl = RemoteMegaphoneModel.imagesDirectory.appendingPathComponent(megaphoneModel.translation.imageLocalRelativePath)
            if let image = UIImage(contentsOfFile: imageLocalUrl.path) {
                self.image = image
            } else {
                owsFailDebug("Expected local image, but image was not loaded!")
            }
        }

        if let primary = megaphoneModel.presentablePrimaryAction {
            let primaryButton = Button(title: primary.presentableText) { [weak self, weak fromViewController] in
                guard
                    let self,
                    let fromViewController
                else { return }

                self.performAction(
                    primary.action,
                    fromViewController: fromViewController,
                    buttonDescriptor: "primary",
                )
            }

            if let secondary = megaphoneModel.presentableSecondaryAction {
                let secondaryButton = Button(title: secondary.presentableText) { [weak self, weak fromViewController] in
                    guard
                        let self,
                        let fromViewController
                    else { return }

                    self.performAction(
                        secondary.action,
                        fromViewController: fromViewController,
                        buttonDescriptor: "secondary",
                    )
                }

                buttons = [primaryButton, secondaryButton]
            } else {
                buttons = [primaryButton]
            }
        }
    }

    // MARK: Perform actions

    /// Perform the given action.
    private func performAction(
        _ action: RemoteMegaphoneModel.Manifest.Action,
        fromViewController: UIViewController,
        buttonDescriptor: String,
    ) {
        switch action {
        case .snooze:
            markAsSnoozedWithSneakyTransaction()
        case .finish:
            markAsCompleteWithSneakyTransaction()
        case .donate, .donateFriend:
            markAsSnoozedWithSneakyTransaction()
        case .unrecognized(let actionId):
            owsFailDebug("Unrecognized action with ID \(actionId) should never have made it into \(buttonDescriptor) button!")
        }
    }
}

// MARK: - Presentable actions

extension RemoteMegaphoneModel {
    // Use exactly the same eligibility rules when selecting and rendering a banner.
    var hasPresentableActions: Bool {
        presentablePrimaryAction != nil && (manifest.secondaryAction == nil || presentableSecondaryAction != nil)
    }
}

private extension RemoteMegaphoneModel {
    struct PresentableAction {
        let action: Manifest.Action
        let presentableText: String

        fileprivate init?(
            action: Manifest.Action?,
            presentableText: String?,
        ) {
            guard
                let action,
                let presentableText,
                !presentableText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                return nil
            }

            switch action {
            case .donate, .donateFriend, .unrecognized: return nil
            case .finish, .snooze: break
            }
            self.action = action
            self.presentableText = presentableText
        }
    }

    var presentablePrimaryAction: PresentableAction? {
        PresentableAction(
            action: manifest.primaryAction,
            presentableText: translation.primaryActionText,
        )
    }

    var presentableSecondaryAction: PresentableAction? {
        PresentableAction(
            action: manifest.secondaryAction,
            presentableText: translation.secondaryActionText,
        )
    }
}
