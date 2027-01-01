// SPDX-License-Identifier: AGPL-3.0-only
import Testing
@testable import Signal

@MainActor
struct BadgeMarketTests {
    @Test func catalogAndBalances() {
        let items = HolidayBadge.allCases
        #expect(items.filter { $0.collection == .winter }.count == 18)
        #expect(items.filter { $0.collection == .whispelo }.count == 6)
        #expect(items.filter { $0.collection == .wonders }.count == 11)
        #expect(items.count == 35)
        #expect(Set(items.map(\.asset)).count == items.count)
        for item in items {
            let cost = item.rarity.rawValue
            #expect(PellsStore.remainingBalance(cost - 1, for: item) == nil)
            #expect(PellsStore.remainingBalance(cost, for: item) == 0)
            #expect(PellsStore.remainingBalance(cost + 17, for: item) == 17)
        }
    }

    @Test func marketVisibility() {
        for badge in HolidayBadge.allCases {
            #expect(badge.isVisibleOnMarket("live"))
            #expect(badge.isVisibleOnMarket("paused") == (badge == .dragon))
            #expect(!badge.isVisibleOnMarket("hidden"))
            #expect(!badge.isVisibleOnMarket(nil))
        }
    }

    @Test func creditOnlyOnce() throws {
        for amount in PellsStore.packs {
            let first = try #require(PellsStore.delivery(previous: 0, amount: amount, revoked: false))
            #expect(first.delta == amount)
            let repeatCredit = PellsStore.delivery(previous: first.receipt, amount: amount, revoked: false)
            #expect(repeatCredit == nil)
            let refund = try #require(PellsStore.delivery(previous: first.receipt, amount: amount, revoked: true))
            #expect(refund.delta == -amount)
            #expect(PellsStore.delivery(previous: refund.receipt, amount: amount, revoked: true) == nil)
            #expect(PellsStore.delivery(previous: refund.receipt, amount: amount, revoked: false) == nil)
        }
    }
}
