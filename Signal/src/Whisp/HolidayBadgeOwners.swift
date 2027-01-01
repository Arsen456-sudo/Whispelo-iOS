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

    // Match the public campaign without storing the account identifier in source.
    func grantDate(for id: String) -> Date? {
        guard collection == .winter, let uuid = UUID(uuidString: id) else { return nil }
        let input = "whispelo:" + HolidayBadge.firstStar.rawValue + ":" + uuid.uuidString.lowercased()
        let digest = Data(SHA256.hash(data: Data(input.utf8))).base64EncodedString()
        guard digest == "X1TmaYBG8xpjydbp7lslMin4wotvR1PpuxKEpfISttc=" else { return nil }
        return Date(timeIntervalSince1970: 1798760850)
    }

    // Keep local display choices separate from earned badges and server profile data.
    private func rosterKey(_ tx: DBReadTransaction) -> String? {
        Self.localAccountID(tx).map { $0 + "." + rawValue }
    }

    func owners(_ tx: DBReadTransaction) -> [String] {
        guard let key = rosterKey(tx) else { return [] }
        return KeyValueStore(collection: "Whispelo.LocalBadgeOwners.v1").getStringArray(key, transaction: tx) ?? []
    }

    func isVisible(for id: String, tx: DBReadTransaction) -> Bool {
        let canonical = id.uppercased()
        if canonical == Self.localAccountID(tx)?.uppercased() { return received(in: tx) != nil }
        if owners(tx).contains(canonical) { return true }
        guard grantDate(for: id) != nil, let key = rosterKey(tx) else { return false }
        return !KeyValueStore(collection: "Whispelo.HiddenHolidayGrants.v1")
            .getBool(key + "." + canonical, defaultValue: false, transaction: tx)
    }

    @MainActor
    func assign(to id: String, enabled: Bool) {
        guard let uuid = UUID(uuidString: id) else { return }
        let canonical = uuid.uuidString
        DependenciesBridge.shared.db.write { tx in
            guard let key = self.rosterKey(tx),
                  canonical != Self.localAccountID(tx)?.uppercased() else { return }
            if self.grantDate(for: canonical) != nil {
                KeyValueStore(collection: "Whispelo.HiddenHolidayGrants.v1")
                    .setBool(!enabled, key: key + "." + canonical, transaction: tx)
            }
            var values = Set(self.owners(tx))
            if enabled { values.insert(canonical) } else { values.remove(canonical) }
            KeyValueStore(collection: "Whispelo.LocalBadgeOwners.v1")
                .setStringArray(values.sorted(), key: key, transaction: tx)
        }
    }

    @MainActor
    static func idRow(_ id: String) -> OWSTableItem {
        .copyableItem(label: "ID акаунта", subtitle: id, value: nil, pasteboardValue: id)
    }
}

final class HolidayBadgeOwners: UITableViewController {
    private let badge = HolidayBadge.firstStar
    private var ids = [String]()
    private var ownID: String?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Перша зоря 2027"
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(addID))
        navigationItem.rightBarButtonItem?.accessibilityLabel = "Додати ID акаунта"
        refreshOwners()
    }

    private func refreshOwners() {
        (ownID, ids) = DependenciesBridge.shared.db.read { tx in
            (HolidayBadge.localAccountID(tx)?.uppercased(), self.badge.owners(tx))
        }
        tableView.reloadData()
    }

    @objc private func addID() {
        let alert = UIAlertController(title: "Додати акаунт", message: "Вставте ID, скопійований із профілю контакту.", preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "ID акаунта"
            field.autocorrectionType = .no
            field.autocapitalizationType = .none
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "Скасувати", style: .cancel))
        let add = UIAlertAction(title: "Додати", style: .default) { [weak self, weak alert] _ in
            guard let self, let raw = alert?.textFields?.first?.text else { return }
            self.badge.assign(to: raw.trimmingCharacters(in: .whitespacesAndNewlines), enabled: true)
            self.refreshOwners()
        }
        add.isEnabled = false
        alert.addAction(add)
        alert.textFields?.first?.addAction(UIAction { [weak self, weak alert] _ in
            guard let self, let alert else { return }
            let raw = (alert.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let id = UUID(uuidString: raw)?.uuidString
            add.isEnabled = id != nil && id != self.ownID && !self.ids.contains(id ?? "")
            if raw.isEmpty { alert.message = "Вставте ID, скопійований із профілю контакту." }
            else if id == nil { alert.message = "Перевірте ID. Потрібен повний ідентифікатор акаунта." }
            else if id == self.ownID { alert.message = "Це ваш ID. Власний бейдж можна отримати за посиланням." }
            else if self.ids.contains(id ?? "") { alert.message = "Цей акаунт уже є у списку." }
            else { alert.message = "Бейдж буде видно лише вам на цьому пристрої." }
        }, for: .editingChanged)
        present(alert, animated: true)
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        "Акаунти з бейджем · \(ids.count)"
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "Натисніть «+», щоб додати ID контакту. Щоб прибрати бейдж, змахніть рядок ліворуч. Цей список змінює вигляд профілів лише на вашому пристрої."
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { ids.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        var config = UIListContentConfiguration.cell()
        config.image = badge.image
        config.imageProperties.maximumSize = CGSize(width: 36, height: 36)
        config.text = ids[indexPath.row]
        config.textProperties.font = .preferredFont(forTextStyle: .subheadline)
        config.textProperties.numberOfLines = 0
        cell.contentConfiguration = config
        cell.selectionStyle = .none
        return cell
    }

    override func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete, ids.indices.contains(indexPath.row) else { return }
        badge.assign(to: ids[indexPath.row], enabled: false)
        refreshOwners()
    }
}
