//
// Copyright 2020 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import SignalServiceKit
import SignalUI

enum ContactSupportActionSheet {
    enum EmailFilter: Equatable {
        enum RegistrationPINMode: String {
            case v2NoReglock
            case v2WithReglock
            case v2WithReglockRegRecovery
            case v2WithUnknownReglockState
        }

        case registrationPINMode(RegistrationPINMode)
        case deviceTransfer
        case backupExportFailed
        case backupImportFailed
        case backupDisableFailed
        case custom(String)

        fileprivate var asString: String {
            return switch self {
            case .registrationPINMode(.v2NoReglock): "Signal PIN - iOS (V2 PIN without RegLock)"
            case .registrationPINMode(.v2WithReglock): "Signal PIN - iOS (V2 PIN)"
            case .registrationPINMode(.v2WithReglockRegRecovery): "Signal PIN - iOS (V2 PIN reg recovery)"
            case .registrationPINMode(.v2WithUnknownReglockState): "Signal PIN - iOS (V2 PIN with unknown reglock)"
            case .deviceTransfer: "Signal iOS Transfer"
            case .backupExportFailed: "iOS Backup Export Failed"
            case .backupImportFailed: "iOS Backup Import Failed"
            case .backupDisableFailed: "iOS Backup Disable Failed"
            case .custom(let string): string
            }
        }
    }

    static func present(
        emailFilter: EmailFilter,
        logDumper: DebugLogDumper,
        fromViewController: UIViewController,
        completion: (() -> Void)? = nil,
    ) {
        // Keep recovery-flow completions working without opening upstream support.
        let notice = ActionSheetController(title: "Whispelo", message: "Support is currently unavailable.")
        notice.addAction(ActionSheetAction(title: CommonStrings.okButton, style: .default) { _ in completion?() })
        fromViewController.presentActionSheet(notice)
    }
}

// MARK: -

extension ActionSheetAction {
    static func contactSupport(
        emailFilter: ContactSupportActionSheet.EmailFilter,
        fromViewController: UIViewController,
    ) -> ActionSheetAction {
        ActionSheetAction(title: CommonStrings.contactSupport) { _ in
            ContactSupportActionSheet.present(
                emailFilter: emailFilter,
                logDumper: .fromGlobals(),
                fromViewController: fromViewController,
            )
        }
    }
}

extension OWSActionSheets {
    static func showContactSupportActionSheet(
        title: String? = nil,
        message: String,
        emailFilter: ContactSupportActionSheet.EmailFilter,
        fromViewController: UIViewController,
    ) {
        let actionSheet = ActionSheetController(title: title, message: message)

        actionSheet.addAction(.ok)
        showActionSheet(actionSheet, fromViewController: fromViewController)
    }
}
