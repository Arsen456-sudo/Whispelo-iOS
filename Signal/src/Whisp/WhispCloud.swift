// SPDX-License-Identifier: AGPL-3.0-only
import CryptoKit
import Foundation
import SignalServiceKit

enum WhispCloud {
    struct Snapshot: Codable, Equatable {
        let isOwner: Bool?
        let availability: [String: String]?
        let revision: Int
        let balance: Int?
        let storeToken: UUID?
        let storeReady: Bool
        let equipped: String?
        let badges: [String: Double]

        var selected: HolidayBadge? {
            guard let equipped, badges[equipped] != nil else { return nil }
            return HolidayBadge(rawValue: equipped)
        }
    }

    enum Failure: String, Error, LocalizedError {
        case pair, funds, revoked, missing, invalid, unavailable
        var errorDescription: String? {
            switch self {
            case .pair: return "Баланс доступний після підтвердження пристрою власником ринку. Потягніть список вниз для оновлення."
            case .unavailable: return "Цей подарунок зараз недоступний на ринку."
            case .funds: return "Недостатньо Pells. Оновіть баланс."
            case .revoked, .missing: return "Бейдж більше не доступний для цього акаунта."
            case .invalid: return "Не вдалося оновити ринок. Перевірте підключення та спробуйте ще раз."
            }
        }
    }

    private static let projectRef = "ewvuqyajuksloniibzmv"
    static var configured: Bool { !projectRef.isEmpty }

    private static let cache = KeyValueStore(collection: "Whispelo.Market.v2")
    private static func profile(_ id: String) -> String {
        Data(SHA256.hash(data: Data(("whispelo:new-year-2027:" + id.lowercased()).utf8))).base64EncodedString()
    }

    static func snapshot(_ tx: DBReadTransaction, id: String? = nil) -> Snapshot? {
        guard let me = HolidayBadge.localAccountID(tx),
              let data = cache.getData(me + "." + profile(id ?? me), transaction: tx) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    static func legacyBadge(_ badge: HolidayBadge, id: String, tx: DBReadTransaction) -> Date? {
        if id == HolidayBadge.localAccountID(tx),
           let date = KeyValueStore(collection: "Whispelo.HolidayBadges.v1").getDate(id + "." + badge.rawValue, transaction: tx) {
            return date
        }
        return nil
    }

    @MainActor static var marketStates: [String: String] {
        DependenciesBridge.shared.db.read { tx -> [String: String] in
            guard let id = HolidayBadge.localAccountID(tx) else { return [:] }
            if let data = cache.getData("catalog." + id, transaction: tx),
               let values = try? JSONDecoder().decode([String: String].self, from: data) { return values }
            return snapshot(tx)?.availability ?? [:]
        }
    }

    @MainActor static var current: Snapshot? {
        DependenciesBridge.shared.db.read { snapshot($0) }
    }

    @MainActor static var selected: HolidayBadge? {
        if let current { return current.selected }
        return DependenciesBridge.shared.db.read { tx -> HolidayBadge? in
            guard let me = HolidayBadge.localAccountID(tx),
                  let value = cache.getString("preview." + me, transaction: tx),
                  let badge = HolidayBadge(rawValue: value), badge.received(in: tx) != nil else { return nil }
            return badge
        }
    }

    @MainActor static func preview(_ badge: HolidayBadge?) {
        DependenciesBridge.shared.db.write { tx in
            guard let me = HolidayBadge.localAccountID(tx), snapshot(tx) == nil else { return }
            cache.setString(badge?.rawValue, key: "preview." + me, transaction: tx)
        }
        NotificationCenter.default.post(name: HolidayBadge.changed, object: nil)
    }

    @MainActor static func pairingCode() -> String? {
        DependenciesBridge.shared.db.write { tx -> String? in
            guard let me = HolidayBadge.localAccountID(tx) else { return nil }
            let key = "device." + me
            let token = cache.getString(key, transaction: tx) ?? (UUID().uuidString + UUID().uuidString)
            if cache.getString(key, transaction: tx) == nil { cache.setString(token, key: key, transaction: tx) }
            return SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
        }
    }

    @MainActor @discardableResult
    static func perform(_ action: String = "sync", item: String? = nil, contact: String? = nil, account: UUID? = nil) async throws -> Snapshot {
        guard configured else { throw Failure.invalid }
        let db = DependenciesBridge.shared.db
        if action == "sync" {
            let hasToken = db.read { tx -> Bool in
                guard let id = HolidayBadge.localAccountID(tx) else { return false }
                return cache.getString("device." + id, transaction: tx) != nil
            }
            if !hasToken { _ = pairingCode() }
        }
        guard let (me, token) = db.read(block: { tx -> (String, String)? in
            guard let me = HolidayBadge.localAccountID(tx),
                  let token = cache.getString("device." + me, transaction: tx) else { return nil }
            return (me, token)
        }) else { throw Failure.pair }
        if let account, current?.storeToken != account { throw Failure.invalid }
        let target = profile(contact ?? me)
        guard let url = URL(string: "https://\(projectRef).supabase.co/functions/v1/whisp-market") else { throw Failure.invalid }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 16)
        request.httpMethod = "POST"
        request.setValue(token, forHTTPHeaderField: "X-Whisp-Device")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body = ["actor": profile(me), "target": target, "action": action]
        body["item"] = item
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.invalid }
        if let fields = try? JSONDecoder().decode([String: String].self, from: data), let code = fields["error"] {
            if code == "pair", let states = fields["states"] {
                db.write { tx in
                    guard HolidayBadge.localAccountID(tx) == me else { return }
                    cache.setData(Data(states.utf8), key: "catalog." + me, transaction: tx)
                }
            }
            throw Failure(rawValue: code) ?? Failure.invalid
        }
        let value = try JSONDecoder().decode(Snapshot.self, from: data)
        let updated = db.write { tx -> Bool? in
            guard HolidayBadge.localAccountID(tx) == me else { return nil }
            if target == profile(me), let states = value.availability, let bytes = try? JSONEncoder().encode(states),
               cache.getData("catalog." + me, transaction: tx) != bytes {
                cache.setData(bytes, key: "catalog." + me, transaction: tx)
            }
            let old = snapshot(tx, id: contact)
            guard value.revision >= (old?.revision ?? 0), old != value else { return false }
            cache.setData(data, key: me + "." + target, transaction: tx)
            return true
        }
        guard let updated else { throw Failure.invalid }
        if updated {
            NotificationCenter.default.post(name: HolidayBadge.changed, object: nil)
            if target == profile(me) { NotificationCenter.default.post(name: PellsStore.changed, object: nil) }
        }
        return value
    }
}
