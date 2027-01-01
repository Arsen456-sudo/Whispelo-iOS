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
            return badge.isVisibleOnMarket(state) && (selection == nil || selection == badge.rarity)
        }
        return Dictionary(grouping: visible, by: \.collection)
    }
    private var owned = Set<HolidayBadge>()

    private var syncTask: Task<Void, Never>?
    private var status: String?
    private var displayedStatus: String?
    private var displayedBalance: Int?
    private var displayedSelection: HolidayBadge?
    private var paired = false

    private func applyFilter(_ index: Int) {
        let choices: [HolidayBadge.Rarity?] = [nil, .rare, .epic, .legendary, .limited]
        guard choices.indices.contains(index) else { return }
        selection = choices[index]
        catalog = visibleCatalog()
        if UIAccessibility.isReduceMotionEnabled {
            tableView.reloadData()
        } else {
            UIView.transition(with: tableView, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                self.tableView.reloadData()
            }
        }
    }

    private var polling: Task<Void, Never>?

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        polling?.cancel()
        polling = nil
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
        tableView.separatorStyle = .none
        tableView.estimatedRowHeight = 203
        if #available(iOS 26, *) {
            tableView.topEdgeEffect.style = .soft
            tableView.topEdgeEffect.isHidden = false
        }
        tableView.rowHeight = UITableView.automaticDimension
        NotificationCenter.default.addObserver(self, selector: #selector(sync), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: PellsStore.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: HolidayBadge.changed, object: nil)
        let bar = ChatListFolderPickerView(filterTitles: ["Усі", "Рідкісні", "Епічні", "Легендарні", "Лімітовані"]) { [weak self] index in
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
        polling?.cancel()
        polling = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 12_000_000_000) } catch { return }
                guard let self else { return }
                if UIApplication.shared.applicationState == .active, self.presentedViewController == nil,
                   !self.tableView.isDragging, !self.tableView.isDecelerating { self.sync() }
            }
        }
        if availability.isEmpty && status == nil { status = "Завантаження каталогу…"; refresh() }
    }

    @objc private func refresh() {
        let nextOwned = DependenciesBridge.shared.db.read { tx in
            Set(HolidayBadge.allCases.filter { $0.received(in: tx) != nil })
        }
        let states = WhispCloud.marketStates
        let balance = PellsStore.balance
        let selected = WhispCloud.selected
        let hasAccount = WhispCloud.current?.storeToken != nil
        guard nextOwned != owned || states != availability || displayedStatus != status ||
                displayedBalance != balance || displayedSelection != selected || paired != hasAccount else { return }
        owned = nextOwned
        availability = states
        displayedStatus = status
        displayedBalance = balance
        displayedSelection = selected
        paired = hasAccount
        catalog = visibleCatalog()
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { collections.count + 1 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 1 : (catalog[collections[section - 1], default: []].count + 1) / 2
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 || catalog[collections[section - 1]] == nil ? nil : collections[section - 1].title
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 0 ? status : nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell()
        cell.selectionStyle = .none
        cell.backgroundColor = .clear
        cell.backgroundConfiguration = .clear()
        let row = UIStackView()
        cell.contentView.addSubview(row)
        if indexPath.section == 0 {
            row.axis = .vertical
            row.alignment = .center
            row.spacing = 10
            let icon = UIImageView(image: UIImage(named: "Pells"))
            icon.contentMode = .scaleAspectFit
            icon.autoSetDimensions(to: CGSize(square: 86))
            let balance = whispLabel(.title1)
            balance.font = .preferredFont(forTextStyle: .title1).bold()
            balance.text = "\(PellsStore.balance) Pells"
            var config: UIButton.Configuration
            if #available(iOS 26, *) { config = .glass() } else { config = .gray() }
            config.title = WhispCloud.current?.storeToken == nil ? "Оновити баланс" : "Поповнити баланс"
            config.cornerStyle = .capsule
            let button = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in
                if WhispCloud.current?.storeToken == nil { self?.pair() } else { self?.showPacks() }
            })
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            row.addArrangedSubview(icon)
            row.addArrangedSubview(balance)
            row.addArrangedSubview(button)
            row.autoPinEdgesToSuperviewEdges(with: UIEdgeInsets(top: 26, left: 8, bottom: 22, right: 8))
        } else {
            row.distribution = .fillEqually
            row.spacing = 12
            row.autoPinEdgesToSuperviewEdges(with: UIEdgeInsets(top: 6, left: 4, bottom: 6, right: 4))
            let items = catalog[collections[indexPath.section - 1], default: []]
            for i in 0..<2 {
                let index = indexPath.row * 2 + i
                guard items.indices.contains(index) else { row.addArrangedSubview(UIView()); continue }
                let badge = items[index]
                let card = BadgeGlassCard()
                card.addAction(UIAction { [weak self] _ in self?.open(badge) }, for: .touchUpInside)
                row.addArrangedSubview(card)
                if i == 0 {
                    let square = row.heightAnchor.constraint(equalTo: card.widthAnchor)
                    square.priority = .defaultHigh
                    square.isActive = true
                }
                let art = WinterBadgeArt(badge)
                let name = whispLabel(.subheadline)
                name.font = .preferredFont(forTextStyle: .subheadline).bold()
                name.text = badge.title
                let tier = BadgeTierLabel()
                tier.configure(badge.rarity)
                let price = whispLabel(.caption1)
                price.text = displayedSelection == badge ? "Активний" : owned.contains(badge) ? "Отримано" :
                    availability[badge.rawValue] == "live" ? "\(badge.rarity.rawValue) Pells" : "Лише перегляд"
                price.textColor = .secondaryLabel
                for label in [name, tier, price] {
                    label.numberOfLines = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? 0 : 1
                    label.adjustsFontSizeToFitWidth = true
                    label.minimumScaleFactor = 0.68
                    label.setContentCompressionResistancePriority(.required, for: .vertical)
                }
                let stack = UIStackView(arrangedSubviews: [art, name, tier, price])
                stack.axis = .vertical
                stack.spacing = 2
                stack.isUserInteractionEnabled = false
                card.addSubview(stack)
                stack.autoPinEdgesToSuperviewEdges(with: UIEdgeInsets(top: 4, left: 6, bottom: 10, right: 6))
                art.heightAnchor.constraint(greaterThanOrEqualToConstant: 54).isActive = true
                card.accessibilityLabel = [badge.title, badge.rarity.title, price.text ?? ""].joined(separator: ", ")
            }
        }
        return cell
    }

    private func open(_ badge: HolidayBadge) {
        let account = WhispCloud.current?.storeToken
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
            if !isOwned {
                let reveal = BadgeRevealController(badge)
                reveal.pendingPurchase = account
                self.present(reveal, animated: false)
                return
            }
            Task {
                do {
                    try await WhispCloud.perform(active ? "clear" : "equip", item: badge.rawValue, account: account)
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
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
        let detail = BadgeTierLabel()
        detail.configure(badge.rarity)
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
            self.dismiss(animated: false) { confirm(self.selection != nil || balance >= cost) }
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
