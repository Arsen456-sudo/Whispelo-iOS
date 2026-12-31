// SPDX-License-Identifier: AGPL-3.0-only
public import Foundation

public enum WhispRules {
    public static let forms = [1, 5, 10, 25, 50, 100]
    public static let colors = [1, 1, 1, 1, 2, 3, 5, 10, 25, 50]
    public static func threshold(_ size: Int) -> Int {
        switch size {
        case ...3: return 2
        case 4...5: return 3
        case 6...10: return 4
        default: return min(10, 5 + (size - 11) / 12)
        }
    }

    public static func cost(_ level: Int) -> Int { 40 + 5 * (level - 1) }
    public static func day(_ date: Date) -> Int { Int(floor(date.timeIntervalSince1970 / 86400)) }
}

public struct WhispStyle: Codable, Equatable, Sendable {
    public var name = "Whisp"
    public var color = 0
    public var orb = -1
    public var blend = -1
    public var form = -1
    public var atmosphere = 2
    public init() {}
}

public struct WhispPreferences: Codable, Equatable, Sendable {
    public var list = true
    public var header = true
    public var reactions = true
    public var haptic = true
    public var notices = true
    public var intensity = 0.7
    public var hidden = false
    public init() {}
}

public enum WhispMilestone: String, Codable, CaseIterable, Sendable {
    case birth, conversation, level, call, evolution, returnVisit, month, year, color
}

public struct WhispMoment: Codable, Sendable {
    public let date: Date
    public let kind: WhispMilestone
    public let value: Int
}

public struct WhispDay: Codable, Sendable {
    public let number: Int
    public fileprivate(set) var authors = Set<String>()
    public fileprivate(set) var media = Set<String>()
    public fileprivate(set) var second = Set<String>()
    var firstIDs = Set<String>()
    public fileprivate(set) var points = 0
    public fileprivate(set) var call = false
    public fileprivate(set) var mutual = false
    public fileprivate(set) var exchanged = false
    public fileprivate(set) var extra = false
}

public struct WhispModel: Codable, Sendable {
    public let version: Int
    public let id: UUID
    public let created: Date
    public private(set) var lastMutual: Date
    public private(set) var today: WhispDay
    public private(set) var level = 1
    public private(set) var xp = 0
    public private(set) var total = 0
    public private(set) var history = [WhispMoment]()
    public var style = WhispStyle()
    public var preferences = WhispPreferences()
    public var lastVisit: Date?
    public var pending = [WhispMotion]()
    public var form: Int { style.form >= 0 ? style.form : WhispRules.forms.lastIndex { $0 <= level } ?? 0 }
    public var fraction: Double { Double(xp) / Double(WhispRules.cost(level)) }

    public init(now: Date) {
        version = 1
        id = UUID()
        created = now
        lastMutual = now
        today = WhispDay(number: WhispRules.day(now))
        remember(.birth, at: now)
    }

    public func rest(at now: Date) -> WhispMotion {
        if preferences.hidden { return .hidden }
        return Self.rest(since: lastMutual, at: now)
    }

    public static func rest(since lastMutual: Date, at now: Date) -> WhispMotion {
        switch now.timeIntervalSince(lastMutual) {
        case 604800...: return .deepSleep
        case 259200...: return .sleeping
        case 86400...: return .sleepy
        default: return .idle
        }
    }

    private mutating func remember(_ kind: WhispMilestone, _ value: Int = 0, at date: Date) {
        guard !history.contains(where: { $0.kind == kind && $0.value == value }) else { return }
        history.append(WhispMoment(date: date, kind: kind, value: value))
        if [.returnVisit, .month, .year].contains(kind) { enqueue(.celebration) }
    }

    private mutating func enqueue(_ motion: WhispMotion) {
        if !pending.contains(motion) { pending.append(motion) }
    }

    public mutating func anniversaries(at date: Date) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        for (months, kind) in [(1, WhispMilestone.month), (12, .year)] {
            if let due = calendar.date(byAdding: .month, value: months, to: created), date >= due {
                remember(kind, at: due)
            }
        }
    }

    // No message content enters the reducer. Each award is capped independently per UTC day.
    @discardableResult
    public mutating func record(id: String, author: String, media: Bool, call: Bool,
                                members: Set<String>, at date: Date, now: Date) -> Bool {
        let day = WhispRules.day(date)
        guard version == 1, date >= created, date <= now, day >= today.number,
              day == WhispRules.day(now), members.count >= 2, members.contains(author) else { return false }
        if day > today.number { today = WhispDay(number: day) }
        let required = WhispRules.threshold(members.count)
        var delta = 0
        if call {
            guard !today.call else { return false }
            today.call = true
            delta = 10
            remember(.call, at: date)
        } else {
            guard !today.firstIDs.contains(id) else { return false }
            if today.authors.insert(author).inserted {
                today.firstIDs.insert(id)
            } else {
                let added = today.second.insert(author).inserted
                if !added && (!media || today.media.contains(author)) { return false }
            }
            if media { today.media.insert(author) }
            if !today.mutual && today.authors.intersection(members).count >= required {
                today.mutual = true
                delta += 20
                if date.timeIntervalSince(lastMutual) >= 86400 {
                    enqueue(.awakening)
                    if date.timeIntervalSince(lastMutual) >= 604800 { remember(.returnVisit, at: date) }
                }
                enqueue(.connected)
                lastMutual = max(date, lastMutual)
                remember(.conversation, at: date)
            }
            if !today.exchanged && today.media.intersection(members).count >= required {
                today.exchanged = true
                delta += 5
            }
            if !today.extra && today.second.intersection(members).count >= required {
                today.extra = true
                delta += 5
            }
        }
        today.points += delta
        total += delta
        xp += delta
        while xp >= WhispRules.cost(level) {
            xp -= WhispRules.cost(level)
            level += 1
            remember(.level, level, at: date)
            enqueue(.levelUp)
            if WhispRules.forms.contains(level) {
                remember(.evolution, level, at: date)
                enqueue(.evolution)
            }
            for i in WhispRules.colors.indices where WhispRules.colors[i] == level {
                remember(.color, i, at: date)
            }
        }
        anniversaries(at: now)
        return true
    }
}

// Transport boundary. Only a future authenticated adapter may supply these
// revisions. Local models are never exported as snapshots.
public protocol WhispSyncService {
    func invite(conversation: String, request: UUID) async throws
    func accept(invitation: UUID) async throws
    func revisions(after: UInt64, conversation: String) async throws -> [WhispRevision]
}

public struct WhispRevision: Codable, Equatable, Sendable {
    public let version: Int
    public let whisp: UUID
    public let sequence: UInt64
    public let event: UUID
    public let style: WhispStyle
}

public struct WhispSyncCursor: Codable {
    public let whisp: UUID
    public private(set) var sequence: UInt64 = 0
    private var recent = [UUID]()
    public init(whisp: UUID) { self.whisp = whisp }
    public enum Result { case applied, duplicate, refetch, rejected }

    public mutating func advance(_ update: WhispRevision, authorized: Bool) -> Result {
        guard authorized, update.version == 1, update.whisp == whisp else { return .rejected }
        guard update.sequence > sequence else { return .duplicate }
        guard update.sequence == sequence + 1 else { return .refetch }
        guard !recent.contains(update.event) else { return .rejected }
        recent.append(update.event)
        if recent.count > 128 { recent.removeFirst() }
        sequence = update.sequence
        return .applied
    }
}
