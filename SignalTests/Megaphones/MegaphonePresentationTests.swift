// SPDX-License-Identifier: AGPL-3.0-only
import SignalServiceKit
import Testing
import UIKit
@testable import Signal

@MainActor
struct MegaphonePresentationTests {
    @Test func invalidButtonsDoNotCrashChatList() {
        let banner = Megaphone(experienceUpgrade: .makeNew(withManifest: .notificationPermissionReminder))
        banner.titleText = "Title"
        banner.bodyText = "Body"
        let action = Megaphone.Button(title: "OK", action: {})
        for count in 0...3 {
            banner.buttons = Array(repeating: action, count: count)
            let view = banner.buildView()
            #expect((view != nil) == (1...2).contains(count))
        }
        banner.buttons = [.init(title: " ", action: {})]
        #expect(!banner.canPresent)
        banner.buttons = [action]
        banner.bodyText = nil
        #expect(!banner.canPresent)
    }

    @Test func compactReminderKeepsDetailsInAlert() throws {
        let model = Megaphone(experienceUpgrade: .makeNew(withManifest: .notificationPermissionReminder))
        model.titleText = "Check key"
        model.bodyText = "Private explanation"
        model.buttons = [.init(title: "Confirm", action: {}), .init(title: "Later", action: {})]
        let banner = try #require(model.buildView())
        let size = banner.systemLayoutSizeFitting(
            CGSize(width: 320, height: 0),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel,
        )
        banner.frame = CGRect(origin: .zero, size: size)
        banner.layoutIfNeeded()
        let glass = try #require(banner.subviews.compactMap { $0 as? UIVisualEffectView }.first)
        let items = glass.contentView.subviews
        let labels = items.compactMap { $0 as? UILabel }
        let buttons = items.compactMap { $0 as? UIButton }
        let icon = try #require(items.compactMap { $0 as? UIImageView }.first)
        #expect(labels.count == 1)
        #expect(labels.first?.text == model.titleText)
        #expect(labels.first?.center.x == glass.contentView.bounds.midX)
        #expect(icon.center.y == glass.contentView.bounds.midY)
        #expect(buttons.count == 1)
        #expect(buttons.first?.bounds.width == 44)
        #expect(size.height >= 48)

        let alert = banner.makeDetailsAlert()
        #expect(alert.preferredStyle == .alert)
        #expect(alert.title == model.titleText)
        #expect(alert.message == model.bodyText)
        #expect(alert.actions.compactMap { $0.title } == ["Later", "Confirm"])
        #expect(alert.preferredAction?.title == "Confirm")
    }

    @Test func singleActionReminderCanCloseWithoutSnoozing() throws {
        let model = Megaphone(experienceUpgrade: .makeNew(withManifest: .notificationPermissionReminder))
        model.titleText = "Title"
        model.bodyText = "Message"
        model.buttons = [.init(title: "Continue", action: {})]
        let banner = try #require(model.buildView())
        let alert = banner.makeDetailsAlert()
        #expect(alert.actions.count == 2)
        #expect(alert.actions.filter { $0.style == .cancel }.count == 1)
        #expect(alert.preferredAction?.title == "Continue")
    }

    @Test func remoteActionsMustBeRenderable() {
        typealias Action = RemoteMegaphoneModel.Manifest.Action
        func eligible(_ primary: Action?, _ secondary: Action? = nil, title: String? = "OK") -> Bool {
            let model = RemoteMegaphoneModel(
                manifest: .init(
                    id: "test", priority: 1, minAppVersion: "1.0", countries: "",
                    dontShowBefore: 0, dontShowAfter: 100, showForNumberOfDays: 1,
                    conditionalCheck: nil, primaryAction: primary, primaryActionData: nil,
                    secondaryAction: secondary, secondaryActionData: nil,
                ),
                translation: .makeWithoutLocalImage(
                    id: "test", title: "Title", body: "Body", imageRemoteUrlPath: nil,
                    primaryActionText: title, secondaryActionText: "Later",
                ),
            )
            return model.hasPresentableActions
        }
        #expect(!eligible(nil))
        #expect(!eligible(nil, .snooze))
        #expect(!eligible(.donate, .snooze))
        #expect(!eligible(.donateFriend))
        #expect(!eligible(.unrecognized(actionId: "unknown")))
        #expect(!eligible(.finish, title: " "))
        #expect(!eligible(.finish, title: nil))
        #expect(!eligible(.finish, .donate))
        #expect(eligible(.finish))
        #expect(eligible(.finish, .snooze))
    }
}
