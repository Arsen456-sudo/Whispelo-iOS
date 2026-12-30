// SPDX-License-Identifier: AGPL-3.0-only
public import Foundation

public struct WhispBadge: Codable {
    public let style: WhispStyle
    public let form: Int
    public let lastMutual: Date
}

public enum WhispRepository {
    private static let badges = KeyValueStore(collection: "Whisp.badge.v1")
    public static func badge(_ key: String, tx: DBReadTransaction) -> WhispBadge? {
        try? badges.getCodableValue(forKey: key, failDebugOnParseError: false, transaction: tx)
    }
    private static let records = KeyValueStore(collection: "Whisp.local.v1")
    private static let setup = KeyValueStore(collection: "Whisp.introduction.v1")
    public static let changed = Notification.Name("Whisp.local.changed")
    public static func page(_ tx: DBReadTransaction) -> Int {
        setup.getInt("page", defaultValue: 0, transaction: tx)
    }
    public static func setPage(_ page: Int, tx: DBWriteTransaction) {
        setup.setInt(page, key: "page", transaction: tx)
    }
    public static func enable(_ tx: DBWriteTransaction) {
        setup.setBool(true, key: "enabled", transaction: tx)
        setPage(-1, tx: tx)
    }
    public static func enabled(_ tx: DBReadTransaction) -> Bool {
        setup.getBool("enabled", defaultValue: false, transaction: tx)
    }
    public static func load(_ key: String, tx: DBReadTransaction) -> WhispModel? {
        guard let value: WhispModel = try? records.getCodableValue(forKey: key, failDebugOnParseError: false, transaction: tx),
              value.version == 1 else { return nil }
        return value
    }

    public static func eligible(_ thread: TSThread) -> Bool {
        !thread.isNoteToSelf && !thread.isReleaseNotesThread && thread.isLocalUserFullMemberOfThread
            && !thread.isTerminatedGroup && (thread is TSGroupThread || thread is TSContactThread)
    }

    public static func mayCreate(_ thread: TSThread) -> Bool {
        guard eligible(thread) else { return false }
        if let group = thread as? TSGroupThread {
            return group.groupMembership.isLocalUserFullMemberAndAdministrator
        }
        return true
    }

    public static func members(_ thread: TSThread) -> Set<String> {
        guard let group = thread as? TSGroupThread else { return ["me", "peer"] }
        let local = DependenciesBridge.shared.tsAccountManager.localIdentifiersWithMaybeSneakyTransaction?.aciAddress
        return Set(group.groupMembership.fullMembers.compactMap { address -> String? in
            if address == local { return "me" }
            return address.aciString
        })
    }

    public static func create(_ key: String, tx: DBWriteTransaction) -> WhispModel? {
        guard enabled(tx), !records.hasValue(key, transaction: tx),
              let thread = DependenciesBridge.shared.threadStore.fetchThread(uniqueId: key, tx: tx),
              !thread.hasPendingMessageRequest(transaction: tx),
              !SSKEnvironment.shared.blockingManagerRef.isThreadBlocked(thread, transaction: tx),
              mayCreate(thread) else { return nil }
        let model = WhispModel(now: Date())
        return save(model, key: key, tx: tx) ? model : nil
    }

    // Always merge changes into the latest transactional value, including
    // writes from the notification service while a detail screen is open.
    @discardableResult
    public static func update(_ key: String, tx: DBWriteTransaction, notify: Bool = true, change: (inout WhispModel) -> Void) -> WhispModel? {
        guard var model = load(key, tx: tx) else { return nil }
        change(&model)
        if !notify {
            do { try records.setCodable(model, key: key, transaction: tx); return model }
            catch { return nil }
        }
        return save(model, key: key, tx: tx) ? model : nil
    }

    private static func save(_ model: WhispModel, key: String, tx: DBWriteTransaction, activity: Bool = false) -> Bool {
        do {
            let badge = WhispBadge(style: model.style, form: model.form, lastMutual: model.lastMutual)
            if model.preferences.list && !model.preferences.hidden {
                try badges.setCodable(badge, key: key, transaction: tx)
            } else {
                badges.removeValue(forKey: key, transaction: tx)
            }
            try records.setCodable(model, key: key, transaction: tx)
        } catch {
            return false
        }
        if !activity, let thread = DependenciesBridge.shared.threadStore.fetchThread(uniqueId: key, tx: tx) {
            SSKEnvironment.shared.databaseStorageRef.touch(thread: thread, shouldReindex: false, tx: tx)
        }
        notify(key, activity: activity, tx: tx)
        return true
    }

    private static func notify(_ key: String, activity: Bool, tx: DBWriteTransaction) {
        tx.addSyncCompletion {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: changed, object: key, userInfo: ["activity": activity])
            }
        }
    }

    static func remove(_ key: String, tx: DBWriteTransaction) {
        badges.removeValue(forKey: key, transaction: tx)
        records.removeValue(forKey: key, transaction: tx)
    }

    static func observe(_ message: TSMessage, tx: DBWriteTransaction) {
        let key = message.uniqueThreadId
        guard (message is TSIncomingMessage || (message as? TSOutgoingMessage)?.messageState == .sent),
              message.editState == .none, !message.isStoryReply, !message.wasRemotelyDeleted,
              !message.isSmsMessageRestoredFromBackup, !(message is OWSPaymentMessage), records.hasValue(key, transaction: tx) else { return }
        // Attachments are inserted after TSMessage. Coalesce writes in the same transaction.
        let eventID = message.uniqueId
        tx.addFinalizationBlock(key: "whisp." + eventID) { tx in
            guard let message = TSInteraction.anyFetch(uniqueId: eventID, transaction: tx) as? TSMessage,
                  let row = message.sqliteRowId, !message.wasRemotelyDeleted, message.editState == .none,
                  let thread = DependenciesBridge.shared.threadStore.fetchThread(uniqueId: key, tx: tx), eligible(thread),
                  !SSKEnvironment.shared.blockingManagerRef.isThreadBlocked(thread, transaction: tx),
                  var model = load(key, tx: tx),
                  message.insertedMessageHasRenderableContent(rowId: row, tx: tx) else { return }
            let author: String
            let timestamp: UInt64
            if let incoming = message as? TSIncomingMessage {
                guard let stamp = incoming.serverTimestamp?.uint64Value,
                      let aci = incoming.authorAddress.aciString, !incoming.authorAddress.isLocalAddress else { return }
                author = thread.isGroupThread ? aci : "peer"
                timestamp = stamp
            } else {
                guard (message as? TSOutgoingMessage)?.messageState == .sent else { return }
                author = "me"
                timestamp = message.timestamp
            }
            if model.today.firstIDs.contains(eventID) { return }
            let media = !DependenciesBridge.shared.attachmentStore.fetchReferences(
                owners: [.messageBodyAttachment(messageRowId: row)], tx: tx
            ).isEmpty
            if model.record(id: message.uniqueId, author: author, media: media, call: false,
                            members: members(thread), at: Date(millisecondsSince1970: timestamp), now: Date()) {
                _ = save(model, key: key, tx: tx, activity: true)
            } else if model.preferences.reactions, !model.preferences.hidden,
                      abs(Date(millisecondsSince1970: timestamp).timeIntervalSinceNow) < 60 {
                // The daily allowance only limits XP. React to live messages
                // without re-writing the model after the allowance is spent.
                notify(key, activity: true, tx: tx)
            }
        }
    }

    public static func finishedCall(_ key: String) {
        let date = Date()
        DependenciesBridge.shared.db.asyncWrite { tx in
            guard var model = load(key, tx: tx),
                  let thread = DependenciesBridge.shared.threadStore.fetchThread(uniqueId: key, tx: tx), eligible(thread),
                  !SSKEnvironment.shared.blockingManagerRef.isThreadBlocked(thread, transaction: tx),
                  model.record(id: "call", author: "me", media: false, call: true,
                               members: members(thread), at: date, now: Date()) else { return }
            _ = save(model, key: key, tx: tx, activity: true)
        }
    }
}
