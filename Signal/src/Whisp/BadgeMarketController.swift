// SPDX-License-Identifier: AGPL-3.0-only
import SignalServiceKit
import SignalUI
import StoreKit
import UIKit

final class BadgeMarketController: UITableViewController {
    static let marketTitle = "Ринок бейджів"
    private let collections = HolidayBadge.Collection.allCases
    private let catalog = Dictionary(grouping: HolidayBadge.allCases, by: \.collection)
    private var owned = Set<HolidayBadge>()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = Self.marketTitle
        navigationItem.largeTitleDisplayMode = .never
        tableView.estimatedRowHeight = 88
        tableView.rowHeight = UITableView.automaticDimension
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: PellsStore.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: HolidayBadge.changed, object: nil)
        PellsStore.start()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refresh()
    }

    @objc private func refresh() {
        owned = DependenciesBridge.shared.db.read { tx in
            Set(HolidayBadge.allCases.filter { $0.received(in: tx) != nil })
        }
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { collections.count + 1 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? 1 : catalog[collections[section - 1], default: []].count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? nil : collections[section - 1].title
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 0 ? "Баланс і придбані бейджі зберігаються лише на цьому пристрої для поточного акаунта." : nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
            var content = cell.defaultContentConfiguration()
            content.text = "\(PellsStore.balance) Pells"
            content.textProperties.font = .preferredFont(forTextStyle: .title2).bold()
            content.secondaryText = "Поповнити баланс"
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
        price.text = owned.contains(badge) ? "Отримано" : "\(badge.rarity.rawValue) Pells"
        price.textColor = owned.contains(badge) ? .secondaryLabel : .systemBlue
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
        guard indexPath.section > 0 else { showPacks(); return }
        let badge = catalog[collections[indexPath.section - 1], default: []][indexPath.row]
        if owned.contains(badge) {
            badge.inspect(from: self, owned: true)
            return
        }
        guard let account = PellsStore.accountToken() else { return }
        let sheet = BadgeOffer(badge: badge) { [weak self] purchase in
            guard let self else { return }
            guard purchase else { self.showPacks(); return }
            switch PellsStore.redeem(badge, account: account) {
            case .owned, .purchased: badge.inspect(from: self, owned: true)
            case .insufficient: self.showPacks()
            case .unavailable: OWSActionSheets.showErrorAlert(message: "Акаунт змінився. Відкрийте ринок ще раз.")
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

    init(badge: HolidayBadge, confirm: @escaping (Bool) -> Void) {
        self.badge = badge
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
        let action = balance >= cost ? "Купити за \(cost) Pells" : "Поповнити баланс"
        let button = whispButton(action, primary: true) { [weak self] in
            guard let self else { return }
            let confirm = self.confirm
            self.dismiss(animated: true) { confirm(balance >= cost) }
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
