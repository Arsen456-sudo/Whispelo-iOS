// SPDX-License-Identifier: AGPL-3.0-only
import UIKit
import CryptoKit
import LibSignalClient
import SignalServiceKit
import SignalUI

extension HolidayBadge {
    static func localAccountID(_ tx: DBReadTransaction) -> String? {
        DependenciesBridge.shared.tsAccountManager.localIdentifiers(tx: tx)?.aci.serviceIdString
    }

    static func accountID(for thread: TSThread) -> String? {
        guard !thread.isReleaseNotesThread, let contact = thread as? TSContactThread,
              let aci = contact.contactAddress.serviceId as? Aci else { return nil }
        return aci.serviceIdString
    }

    func isVisible(for id: String, tx: DBReadTransaction) -> Bool {
        if let state = WhispCloud.snapshot(tx, id: id) { return state.badges[rawValue] != nil }
        return WhispCloud.legacyBadge(self, id: id, tx: tx) != nil
    }

    @MainActor
    static func idRow(_ id: String) -> OWSTableItem {
        .copyableItem(label: "ID акаунта", subtitle: id, value: nil, pasteboardValue: id)
    }
}
