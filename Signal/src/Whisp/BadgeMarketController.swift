// SPDX-License-Identifier: AGPL-3.0-only
import SignalServiceKit
import SignalUI
import StoreKit
import UIKit

final class BadgeMarketController: UITableViewController {
    static let marketTitle = "Ринок бейджів"
    private let collections = HolidayBadge.Collection.allCases
    private var catalog: [HolidayBadge.Collection: [HolidayBadge]] = [:]
    private var availability: [String: String] = [:]
    private var selection: HolidayBadge.Rarity?

    private func visibleCatalog() -> [HolidayBadge.Collection: [HolidayBadge]] {
        let visible = HolidayBadge.allCases.filter { badge in
            let state = availability[badge.rawValue]
            return (state == "live" || state == "paused") && (selection == nil || selection == badge.rarity)
        }
        return Dictionary(grouping: visible, by: \.collection)
    }
    private var owned = Set<HolidayBadge>()

    private var syncTask: Task<Void, Never>?
    private var status: String?

    private func applyFilter(_ index: Int) {
        let choices: [HolidayBadge.Rarity?] = [nil, .rare, .exceptional, .epic]
        guard choices.indices.contains(index) else { return }
        selection = choices[index]
        let next = visibleCatalog()
        var removed: [IndexPath] = []
        var added: [IndexPath] = []
        for (index, category) in collections.enumerated() {
            let old = catalog[category] ?? []
            let new = next[category] ?? []
            for (row, badge) in old.enumerated() where !new.contains(badge) {
                removed.append(IndexPath(row: row, section: index + 1))
            }
            for (row, badge) in new.enumerated() where !old.contains(badge) {
                added.append(IndexPath(row: row, section: index + 1))
            }
        }
        let animation: UITableView.RowAnimation = UIAccessibility.isReduceMotionEnabled ? .none : .fade
        tableView.performBatchUpdates { [self] in
            catalog = next
            tableView.deleteRows(at: removed, with: animation)
            tableView.insertRows(at: added, with: animation)
        }
    }

    private func pair() {
        sync()
        guard let code = WhispCloud.pairingCode() else { return }
        let alert = UIAlertController(title: "Перевірка пристрою", message: "Заявка надсилається автоматично. Для перевірки звірте з адміністратором останні 8 символів відбитка пристрою.\n\n" + String(code.suffix(8)), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Скопіювати відбиток", style: .default) { _ in UIPasteboard.general.string = code })
        alert.addAction(UIAlertAction(title: "Закрити", style: .cancel))
        present(alert, animated: true)
    }

    @objc private func sync() {
        guard WhispCloud.configured else {
            status = "Попередній перегляд на пристрої. Купівля стане доступною після підключення сервера."
            refreshControl?.endRefreshing()
            return
        }
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            do {
                try await WhispCloud.perform()
                self?.status = nil
            } catch {
                guard !Task.isCancelled else { return }
                self?.status = error.localizedDescription
            }
            self?.refreshControl?.endRefreshing()
            self?.refresh()
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = Self.marketTitle
        navigationItem.largeTitleDisplayMode = .never
        tableView.estimatedRowHeight = 88
        tableView.rowHeight = UITableView.automaticDimension
        NotificationCenter.default.addObserver(self, selector: #selector(sync), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: PellsStore.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: HolidayBadge.changed, object: nil)
        let bar = ChatListFolderPickerView(filterTitles: ["Усі", "Рідкісні", "Надрідкісні", "Епічні"]) { [weak self] index in
            self?.applyFilter(index)
        }
        bar.frame = CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 48)
        bar.directionalLayoutMargins = .init(top: 0, leading: 16, bottom: 0, trailing: 16)
        tableView.tableHeaderView = bar
        refreshControl = UIRefreshControl()
        refreshControl?.addTarget(self, action: #selector(sync), for: .valueChanged)
        PellsStore.start()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        sync()
        refresh()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if availability.isEmpty && status == nil { status = "Завантаження каталогу…"; refresh() }
    }

    @objc private func refresh() {
        owned = DependenciesBridge.shared.db.read { tx in
            Set(HolidayBadge.allCases.filter { $0.received(in: tx) != nil })
        }
        availability = WhispCloud.marketStates
        catalog = visibleCatalog()
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { collections.count + 1 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 1 : catalog[collections[section - 1], default: []].count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 || catalog[collections[section - 1]] == nil ? nil : collections[section - 1].title
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 0 ? status : nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
            var content = cell.defaultContentConfiguration()
            content.text = "\(PellsStore.balance) Pells"
            content.textProperties.font = .preferredFont(forTextStyle: .title2).bold()
            content.secondaryText = WhispCloud.current == nil ? "Оновити баланс" : "Поповнити баланс"
            content.secondaryTextProperties.color = .systemBlue
            content.image = UIImage(named: "Pells")
            content.imageProperties.maximumSize = CGSize(width: 58, height: 58)
            cell.contentConfiguration = content
            cell.accessoryType = .disclosureIndicator
            return cell
        }
        let badge = catalog[collections[indexPath.section - 1], default: []][indexPath.row]
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        let art = WinterBadgeArt(badge)
        art.autoSetDimensions(to: CGSize(width: 60, height: 60))
        let name = whispLabel(.headline)
        name.textAlignment = .natural
        name.text = badge.title
        let rarity = whispLabel(.caption1)
        rarity.textAlignment = .natural
        rarity.textColor = badge.rarity.tint
        rarity.text = badge.rarity.title
        let info = UIStackView(arrangedSubviews: [name, rarity])
        info.axis = .vertical
        info.spacing = 4
        let price = whispLabel(.subheadline)
        price.text = WhispCloud.selected == badge ? "Активний" : owned.contains(badge) ? "Отримано" : "\(badge.rarity.rawValue) Pells"
        price.textColor = owned.contains(badge) ? .secondaryLabel : .systemBlue
        if availability[badge.rawValue] == "paused", !owned.contains(badge) {
            price.text = "Не продається"
            price.textColor = .secondaryLabel
        }
        price.setContentCompressionResistancePriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [art, info, price])
        row.alignment = .center
        row.spacing = 12
        if traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
            row.axis = .vertical
            row.alignment = .leading
        }
        cell.contentView.addSubview(row)
        row.autoPinEdgesToSuperviewMargins()
        cell.accessoryType = .disclosureIndicator
        cell.accessibilityLabel = [badge.title, badge.rarity.title, price.text ?? ""].joined(separator: ", ")
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let account = WhispCloud.current?.storeToken
        guard indexPath.section > 0 else {
            if account == nil { pair() } else { showPacks() }
            return
        }
        let badge = catalog[collections[indexPath.section - 1], default: []][indexPath.row]
        let isOwned = owned.contains(badge)
        if !isOwned, availability[badge.rawValue] != "live" {
            badge.inspect(from: self, owned: false)
            return
        }
        guard isOwned || account != nil else { pair(); return }
        let active = WhispCloud.selected == badge
        let label = isOwned ? (active ? "Зняти бейдж" : (account == nil ? "Приміряти на пристрої" : "Застосувати біля імені")) : nil
        let sheet = BadgeOffer(badge: badge, selection: label) { [weak self] purchase in
            guard let self else { return }
            guard let account else {
                WhispCloud.preview(active ? nil : badge)
                return
            }
            guard purchase else { self.showPacks(); return }
            Task {
                do {
                    let action = isOwned ? (active ? "clear" : "equip") : "buy"
                    try await WhispCloud.perform(action, item: badge.rawValue, account: account)
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    if !isOwned, self.viewIfLoaded?.window != nil { self.present(BadgeRevealController(badge), animated: true) }
                } catch {
                    self.sync()
                    OWSActionSheets.showErrorAlert(message: error.localizedDescription)
                }
            }
        }
        present(sheet, animated: true)
    }

    private func showPacks() {
        navigationController?.pushViewController(PellsPacksController(style: .insetGrouped), animated: true)
    }
}

private final class BadgeOffer: UIViewController {
    private let badge: HolidayBadge
    private let confirm: (Bool) -> Void

    private let selection: String?

    init(badge: HolidayBadge, selection: String?, confirm: @escaping (Bool) -> Void) {
        self.badge = badge
        self.selection = selection
        self.confirm = confirm
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .pageSheet
        sheetPresentationController?.detents = [.medium(), .large()]
        sheetPresentationController?.prefersGrabberVisible = true
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let titleLabel = whispLabel(.title2)
        titleLabel.text = badge.title
        let detail = whispLabel(.subheadline)
        detail.textColor = badge.rarity.tint
        let cost = badge.rarity.rawValue
        let balance = PellsStore.balance
        detail.text = "\(badge.rarity.title) · \(cost) Pells"
        let funds = whispLabel(.footnote)
        funds.text = "Баланс: \(balance) Pells"
        let action = selection ?? (balance >= cost ? "Купити за \(cost) Pells" : "Поповнити баланс")
        let button = whispButton(action, primary: true) { [weak self] in
            guard let self else { return }
            let confirm = self.confirm
            self.dismiss(animated: true) { confirm(self.selection != nil || balance >= cost) }
        }
        let cancel = UIButton(type: .system)
        cancel.setTitle(CommonStrings.cancelButton, for: .normal)
        cancel.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        cancel.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .primaryActionTriggered)
        let art = WinterBadgeArt(badge)
        let scroll = UIScrollView()
        view.addSubview(scroll)
        scroll.autoPinEdgesToSuperviewEdges()
        let stack = UIStackView(arrangedSubviews: [art, titleLabel, detail, funds, button, cancel])
        stack.axis = .vertical
        stack.spacing = 10
        stack.setCustomSpacing(18, after: funds)
        scroll.addSubview(stack)
        stack.autoPinEdgesToSuperviewEdges(with: UIEdgeInsets(top: 24, left: 20, bottom: 16, right: 20))
        stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -40).isActive = true
        art.heightAnchor.constraint(equalToConstant: 152).isActive = true
    }
}
