// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import SignalServiceKit
import StoreKit
import UIKit

extension HolidayBadge {
    enum Collection: CaseIterable {
        case whispelo, winter

        var title: String { self == .winter ? "Зима" : "Whispelo" }
    }

    enum Rarity: Int {
        case rare = 100
        case exceptional = 250
        case epic = 500

        var title: String {
            switch self {
            case .rare: return "Рідкісний"
            case .exceptional: return "Надрідкісний"
            case .epic: return "Епічний"
            }
        }

        @MainActor var tint: UIColor {
            switch self {
            case .rare: return .systemBlue
            case .exceptional: return .systemIndigo
            case .epic: return .systemPurple
            }
        }
    }

    var collection: Collection {
        switch self {
        case .echo, .pulse, .orbit: return .whispelo
        default: return .winter
        }
    }

    var rarity: Rarity {
        switch self {
        case .echo, .bell, .gift, .ginger, .skate, .mittens, .candle, .lantern: return .rare
        case .pulse, .penguin, .cocoa, .snowman, .luna, .owl, .deer: return .exceptional
        case .orbit, .firstStar, .polarNight, .fox, .crystal, .fir: return .epic
        }
    }
}

@MainActor
enum PellsStore {
    static let packs = [100, 500, 1200]
    static let changed = Notification.Name("Whispelo.Pells.changed")
    private static let wallet = KeyValueStore(collection: "Whispelo.Pells.v1")
    private static var listener: Task<Void, Never>?

    static func productID(_ amount: Int) -> String { "app.whispelo.pells." + String(amount) }

    static var balance: Int {
        DependenciesBridge.shared.db.read { tx in
            guard let id = HolidayBadge.localAccountID(tx) else { return 0 }
            return wallet.getInt(id, defaultValue: 0, transaction: tx)
        }
    }

    // Never send a Signal identifier to StoreKit.
    static func accountToken() -> UUID? {
        DependenciesBridge.shared.db.write { tx -> UUID? in
            guard let id = HolidayBadge.localAccountID(tx) else { return nil }
            let key = "account." + id
            if let token = wallet.getString(key, transaction: tx) { return UUID(uuidString: token) }
            let token = UUID()
            wallet.setString(token.uuidString, key: key, transaction: tx)
            return token
        }
    }

    enum Redemption { case purchased, owned, insufficient, unavailable }

    static func redeem(_ badge: HolidayBadge, account: UUID) -> Redemption {
        let result: Redemption = DependenciesBridge.shared.db.write { tx -> Redemption in
            guard let id = HolidayBadge.localAccountID(tx), let key = badge.key(tx),
                  wallet.getString("account." + id, transaction: tx) == account.uuidString else { return .unavailable }
            guard badge.received(in: tx) == nil else { return .owned }
            let funds = wallet.getInt(id, defaultValue: 0, transaction: tx)
            guard let remaining = remainingBalance(funds, for: badge) else { return .insufficient }
            wallet.setInt(remaining, key: id, transaction: tx)
            KeyValueStore(collection: "Whispelo.HolidayBadges.v1").setDate(Date(), key: key, transaction: tx)
            return .purchased
        }
        if result == .purchased {
            NotificationCenter.default.post(name: HolidayBadge.changed, object: nil)
            NotificationCenter.default.post(name: changed, object: nil)
        }
        return result
    }

    static func start() {
        if listener == nil {
            listener = Task {
                for await update in StoreKit.Transaction.updates {
                    _ = await deliver(update)
                }
            }
        }
        Task {
            for await pending in StoreKit.Transaction.unfinished {
                _ = await deliver(pending)
            }
        }
    }

    static func remainingBalance(_ funds: Int, for badge: HolidayBadge) -> Int? {
        funds >= badge.rarity.rawValue ? funds - badge.rarity.rawValue : nil
    }

    // A receipt is absent (0), credited (positive amount) or permanently reversed (-1).
    static func delivery(previous: Int, amount: Int, revoked: Bool) -> (receipt: Int, delta: Int)? {
        guard previous >= 0, amount > 0 else { return nil }
        if revoked { return (-1, -previous) }
        guard previous == 0 else { return nil }
        return (amount, amount)
    }

    private static func record(_ transaction: StoreKit.Transaction, amount: Int, token: UUID) -> Bool {
        DependenciesBridge.shared.db.write { tx -> Bool in
            guard let id = HolidayBadge.localAccountID(tx),
                  wallet.getString("account." + id, transaction: tx) == token.uuidString else { return false }
            let receipt = "delivery." + String(transaction.id)
            let previous = wallet.getInt(receipt, defaultValue: 0, transaction: tx)
            guard let (target, delta) = delivery(
                previous: previous,
                amount: amount,
                revoked: transaction.revocationDate != nil,
            ) else { return true }
            let funds = wallet.getInt(id, defaultValue: 0, transaction: tx)
            wallet.setInt(funds + delta, key: id, transaction: tx)
            wallet.setInt(target, key: receipt, transaction: tx)
            return true
        }
    }

    static func deliver(_ result: VerificationResult<StoreKit.Transaction>) async -> Bool {
        guard case .verified(let transaction) = result,
              transaction.productType == .consumable,
              let token = transaction.appAccountToken,
              let amount = packs.first(where: { productID($0) == transaction.productID }),
              record(transaction, amount: amount * transaction.purchasedQuantity, token: token) else { return false }
        NotificationCenter.default.post(name: changed, object: nil)
        await transaction.finish()
        return transaction.revocationDate == nil
    }
}
