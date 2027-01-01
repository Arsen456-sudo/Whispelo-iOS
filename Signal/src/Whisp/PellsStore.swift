// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import SignalServiceKit
import StoreKit
import UIKit

extension HolidayBadge {
    enum Collection: CaseIterable {
        case whispelo, wonders, winter

        var title: String { self == .winter ? "Зима" : (self == .wonders ? "Дива" : "Whispelo") }
    }

    enum Rarity: Int {
        case rare = 100
        case epic = 250
        case legendary = 500
        case limited = 1200

        var title: String {
            switch self {
            case .rare: return "Рідкісний"
            case .epic: return "Епічний"
            case .legendary: return "Легендарний"
            case .limited: return "Лімітований"
            }
        }

        @MainActor var tint: UIColor {
            switch self {
            case .rare: return .systemBlue
            case .epic: return .systemPurple
            case .legendary: return .systemOrange
            case .limited: return .systemTeal
            }
        }
    }

    var collection: Collection {
        switch self {
        case .echo, .pulse, .orbit, .sonata, .aurora, .eclipse: return .whispelo
        case .dragon, .cherry, .whale, .kite, .vinyl, .koi, .butterfly, .hourglass, .lotus, .phoenix, .palace: return .wonders
        default: return .winter
        }
    }

    var rarity: Rarity {
        switch self {
        case .cherry, .whale, .kite, .sonata, .echo, .bell, .gift, .ginger, .skate, .mittens, .candle, .lantern: return .rare
        case .vinyl, .butterfly, .koi, .hourglass, .aurora, .pulse, .penguin, .cocoa, .snowman, .luna, .owl, .deer: return .epic
        case .dragon: return .limited
        case .lotus, .phoenix, .palace, .eclipse, .orbit, .firstStar, .polarNight, .fox, .crystal, .fir: return .legendary
        }
    }
}

@MainActor
enum PellsStore {
    static let packs = [100, 500, 1200]
    static let changed = Notification.Name("Whispelo.Pells.changed")
    private static var listener: Task<Void, Never>?

    static func productID(_ amount: Int) -> String { "app.whispelo.pells." + String(amount) }

    static var balance: Int {
        if let balance = WhispCloud.current?.balance { return balance }
        return DependenciesBridge.shared.db.read { tx in
            guard let id = HolidayBadge.localAccountID(tx) else { return 0 }
            return KeyValueStore(collection: "Whispelo.Pells.v1").getInt(id, defaultValue: 0, transaction: tx)
        }
    }

    static func accountToken() -> UUID? { WhispCloud.current?.storeToken }

    static func start() {
        if listener == nil {
            Task { _ = try? await WhispCloud.perform() }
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

    static func deliver(_ result: VerificationResult<StoreKit.Transaction>) async -> Bool {
        guard case .verified(let transaction) = result,
              transaction.productType == .consumable,
              let token = transaction.appAccountToken,
              packs.contains(where: { productID($0) == transaction.productID }),
              token == accountToken() else { return false }
        do {
            try await WhispCloud.perform("apple", item: String(transaction.id), account: token)
        } catch { return false }
        await transaction.finish()
        return transaction.revocationDate == nil
    }
}
