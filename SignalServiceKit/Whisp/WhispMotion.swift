// SPDX-License-Identifier: AGPL-3.0-only

public enum WhispMotion: Int, CaseIterable, Codable, Sendable {
    // Declaration order defines priority.
    case birth, evolution, levelUp, celebration, awakening, colorTransition
    case connected, touched, greeting, messageReaction, curious, happy
    case idle, relaxed, sleepy, sleeping, deepSleep, hidden

    public var duration: Double {
        switch self {
        case .birth: return 4.6
        case .evolution: return 5
        case .levelUp: return 3.6
        case .celebration, .awakening: return 3
        case .connected: return 2.5
        case .curious: return 2
        case .messageReaction: return 0.8
        case .touched, .colorTransition: return 1
        case .happy, .greeting: return 1.7
        default: return 0
        }
    }
}

public struct WhispStateMachine {
    public private(set) var base: WhispMotion = .idle
    public private(set) var current: WhispMotion = .idle
    public private(set) var start = 0.0
    private var queue: [WhispMotion] = []
    private var lastMessage = -Double.infinity

    public init() {}

    public mutating func rest(_ motion: WhispMotion, at now: Double) {
        guard motion.duration == 0, base != motion else { return }
        base = motion
        if motion == .hidden { queue.removeAll() }
        if motion == .hidden || current.duration == 0 { begin(motion, now) }
    }

    private mutating func begin(_ motion: WhispMotion, _ now: Double) {
        current = motion
        start = now
        if motion == .messageReaction { lastMessage = now }
    }

    public mutating func play(_ motion: WhispMotion, at now: Double) {
        guard base != .hidden, motion.duration > 0, current != motion else { return }
        if motion == .messageReaction && now - lastMessage < 4 { return }
        if current.duration == 0 {
            begin(motion, now)
        } else if (motion.rawValue <= WhispMotion.connected.rawValue || motion.rawValue < current.rawValue),
                  !queue.contains(motion) {
            queue.append(motion)
            queue.sort { $0.rawValue < $1.rawValue }
        }
    }

    public mutating func tick(_ now: Double) {
        guard current.duration > 0, now - start >= current.duration else { return }
        begin(queue.isEmpty ? base : queue.removeFirst(), now)
    }
}
