// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import XCTest
@testable import SignalServiceKit

final class WhispTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_728_000_000)
    private let pair: Set<String> = ["a", "b"]

    @discardableResult
    private func post(_ value: inout WhispModel, _ id: String, _ user: String, _ day: Int = 0,
                      media: Bool = false, call: Bool = false, members: Set<String>? = nil) -> Bool {
        let date = start.addingTimeInterval(86400 * Double(day))
        return value.record(id: id, author: user, media: media, call: call, members: members ?? pair, at: date, now: date)
    }

    func testDailyLimitsAndRetry() throws {
        var w = WhispModel(now: start)
        post(&w, "1", "a", media: true)
        XCTAssertEqual(w.total, 0)
        XCTAssertFalse(post(&w, "1", "a", media: true))
        post(&w, "2", "b", media: true)
        XCTAssertEqual(w.total, 25)
        w = try JSONDecoder().decode(WhispModel.self, from: JSONEncoder().encode(w))
        for i in 3...100 {
            post(&w, String(i), i.isMultiple(of: 2) ? "a" : "b", media: true)
        }
        XCTAssertEqual(w.total, 30)
        post(&w, "call1", "a", call: true)
        post(&w, "call2", "b", call: true)
        XCTAssertEqual(w.total, 40)
        XCTAssertEqual(w.level, 2)
        XCTAssertEqual(w.xp, 0)
        XCTAssertTrue(w.history.contains { $0.kind == .color })
    }

    func testUTCAndRollback() {
        let before = start.addingTimeInterval(86399)
        let after = before.addingTimeInterval(1)
        XCTAssertEqual(WhispRules.day(after), WhispRules.day(before) + 1)
        var w = WhispModel(now: start)
        post(&w, "1", "a")
        post(&w, "2", "b", 1)
        XCTAssertFalse(post(&w, "3", "b"))
        XCTAssertFalse(w.record(id: "4", author: "a", media: false, call: false,
                                members: pair, at: after.addingTimeInterval(1), now: after))
        XCTAssertEqual(w.total, 0)
        post(&w, "5", "a", 1)
        XCTAssertEqual(w.total, 20)
    }

    func testMembershipChange() {
        XCTAssertEqual([2,3,4,5,6,10,11,1000].map(WhispRules.threshold), [2,2,3,3,4,4,5,10])
        var w = WhispModel(now: start)
        post(&w, "1", "a", members: ["a","b","c","d"])
        let group: Set<String> = ["b","c","d","e"]
        XCTAssertFalse(post(&w, "2", "a", members: group))
        post(&w, "3", "b", members: group)
        post(&w, "4", "c", members: group)
        XCTAssertEqual(w.total, 0)
        post(&w, "5", "d", members: group)
        XCTAssertEqual(w.total, 20)
    }

    func testRestNeverRemovesExperience() {
        var w = WhispModel(now: start)
        post(&w, "1", "a")
        post(&w, "2", "b")
        for (day, state) in [(1, WhispMotion.sleepy), (3, .sleeping), (7, .deepSleep), (32, .deepSleep)] {
            XCTAssertEqual(w.rest(at: start.addingTimeInterval(Double(day) * 86400)), state)
        }
        w.preferences.hidden = true
        XCTAssertEqual(w.rest(at: start), .hidden)
        w.preferences.hidden = false
        post(&w, "3", "a", 32)
        post(&w, "4", "b", 32)
        XCTAssertEqual(w.total, 40)
        XCTAssertTrue(w.pending.contains(.awakening))
        XCTAssertTrue(w.history.contains { $0.kind == .month })
    }

    func testEvolutionBeyondOneHundredAndStableAnniversaries() {
        var w = WhispModel(now: start)
        for day in 0...740 {
            post(&w, "a-\(day)", "a", day, media: true)
            post(&w, "b-\(day)", "b", day, media: true)
            post(&w, "c-\(day)", "a", day)
            post(&w, "d-\(day)", "b", day)
            post(&w, "call", "a", day, call: true)
        }
        XCTAssertGreaterThan(w.level, 100)
        XCTAssertEqual(w.form, 5)
        XCTAssertEqual(w.total, 741 * 40)
        XCTAssertEqual(w.history.filter { $0.kind == .evolution }.count, 5)
        XCTAssertEqual(w.history.filter { $0.kind == .year }.count, 1)
        XCTAssertEqual(w.history.filter { $0.kind == .month }.count, 1)
        XCTAssertLessThan(w.fraction, 1)
    }

    func testNewDayAndConversationIsolation() throws {
        var first = WhispModel(now: start)
        let second = WhispModel(now: start)
        post(&first, "a", "a")
        post(&first, "b", "b")
        first.style.color = 3
        first.preferences.hidden = true
        let copy = try JSONDecoder().decode(WhispModel.self, from: JSONEncoder().encode(first))
        XCTAssertNotEqual(copy.id, second.id)
        XCTAssertEqual(copy.total, 20)
        XCTAssertEqual(copy.style.color, 3)
        XCTAssertTrue(copy.preferences.hidden)
        XCTAssertEqual(second.total, 0)
        XCTAssertFalse(second.preferences.hidden)
        XCTAssertFalse(first.record(id: "stale", author: "a", media: true, call: false, members: pair,
                                    at: start, now: start.addingTimeInterval(86400)))
    }

    func testPriorityAndCooldown() {
        var m = WhispStateMachine()
        m.play(.birth, at: 0)
        m.play(.touched, at: 0.1)
        m.play(.levelUp, at: 0.2)
        m.play(.evolution, at: 0.3)
        m.play(.levelUp, at: 0.4)
        XCTAssertEqual(m.current, .birth)
        m.tick(5)
        XCTAssertEqual(m.current, .evolution)
        m.tick(10)
        XCTAssertEqual(m.current, .levelUp)
        m.tick(14)
        XCTAssertEqual(m.current, .idle)
        m.play(.messageReaction, at: 15)
        m.tick(16)
        m.play(.messageReaction, at: 17)
        XCTAssertEqual(m.current, .idle)
        m.rest(.hidden, at: 18)
        m.play(.birth, at: 19)
        XCTAssertEqual(m.current, .hidden)
    }

    func testSyncRequiresAuthorizationAndContiguousVersion() throws {
        let id = UUID()
        var cursor = WhispSyncCursor(whisp: id)
        func event(_ sequence: UInt64, _ version: Int = 1) -> WhispRevision {
            WhispRevision(version: version, whisp: id, sequence: sequence, event: UUID(), style: WhispStyle())
        }
        let first = event(1)
        XCTAssertEqual(cursor.advance(first, authorized: false), .rejected)
        XCTAssertEqual(cursor.advance(event(1, 2), authorized: true), .rejected)
        XCTAssertEqual(cursor.advance(event(2), authorized: true), .refetch)
        XCTAssertEqual(cursor.advance(first, authorized: true), .applied)
        cursor = try JSONDecoder().decode(WhispSyncCursor.self, from: JSONEncoder().encode(cursor))
        XCTAssertEqual(cursor.advance(first, authorized: true), .duplicate)
        let rebound = WhispRevision(version: 1, whisp: id, sequence: 2, event: first.event, style: WhispStyle())
        XCTAssertEqual(cursor.advance(rebound, authorized: true), .rejected)
        let other = WhispRevision(version: 1, whisp: UUID(), sequence: 2, event: UUID(), style: WhispStyle())
        XCTAssertEqual(cursor.advance(other, authorized: true), .rejected)
        XCTAssertEqual(cursor.advance(event(2), authorized: true), .applied)
    }
}
