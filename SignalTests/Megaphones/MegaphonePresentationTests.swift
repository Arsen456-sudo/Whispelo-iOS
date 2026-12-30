// SPDX-License-Identifier: AGPL-3.0-only
import SignalServiceKit
import Testing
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
