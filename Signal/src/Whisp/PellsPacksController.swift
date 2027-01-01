// SPDX-License-Identifier: AGPL-3.0-only
import StoreKit
import UIKit

final class PellsPacksController: UITableViewController {
    private var products: [String: Product] = [:]
    private var busy = false
    private var buying: Int?
    private var status = "Ціни надає App Store."
    private var reloadTask: Task<Void, Never>?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Купити Pells"
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .refresh, target: self, action: #selector(loadProducts))
        NotificationCenter.default.addObserver(self, selector: #selector(updateBalance), name: PellsStore.changed, object: nil)
        loadProducts()
    }

    @objc private func updateBalance() {
        tableView.reloadData()
    }

    @objc private func loadProducts() {
        guard WhispCloud.current?.storeReady == true else {
            status = "Поповнення через App Store ще не налаштоване. Адміністратор може зарахувати Pells."
            tableView.reloadData()
            return
        }
        guard !busy else { return }
        busy = true
        status = "Завантаження цін…"
        tableView.reloadData()
        reloadTask = Task { [weak self] in
            let ids = PellsStore.packs.map { PellsStore.productID($0) }
            let available = try? await Product.products(for: ids)
            guard let self else { return }
            self.products = [:]
            for product in available ?? [] where product.type == .consumable {
                self.products[product.id] = product
            }
            self.busy = false
            self.status = self.products.isEmpty
                ? "App Store не надав ціни. Покупки для цієї збірки або регіону зараз недоступні."
                : "Pells можна витрачати на бейджі. Баланс зберігається у вашому акаунті."
            self.tableView.reloadData()
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        "Баланс · \(PellsStore.balance) Pells"
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? { status }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        PellsStore.packs.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let amount = PellsStore.packs[indexPath.row]
        let product = products[PellsStore.productID(amount)]
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        var content = cell.defaultContentConfiguration()
        content.image = UIImage(named: "Pells")
        content.imageProperties.maximumSize = CGSize(width: 42, height: 42)
        content.text = "\(amount) Pells"
        content.secondaryText = product?.displayPrice ?? (busy ? "…" : "Недоступно")
        let enabled = !busy && product != nil && AppStore.canMakePayments
        content.secondaryTextProperties.color = enabled ? .systemBlue : .secondaryLabel
        cell.contentConfiguration = content
        cell.isUserInteractionEnabled = enabled
        cell.accessibilityTraits = enabled ? .button : [.button, .notEnabled]
        if buying == amount {
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.startAnimating()
            cell.accessoryView = spinner
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let amount = PellsStore.packs[indexPath.row]
        guard !busy, AppStore.canMakePayments, let product = products[PellsStore.productID(amount)],
              let account = PellsStore.accountToken() else { return }
        busy = true
        buying = amount
        status = "Підтвердьте покупку в App Store."
        tableView.reloadData()
        Task {
            defer {
                self.buying = nil
                self.busy = false
                self.tableView.reloadData()
            }
            do {
                switch try await product.purchase(options: [.appAccountToken(account)]) {
                case .success(let result):
                    let credited = await PellsStore.deliver(result)
                    self.status = credited ? "Покупку підтверджено. Баланс оновлено." : "Не вдалося підтвердити зарахування. Не повторюйте покупку."
                case .userCancelled: self.status = "Покупку скасовано."
                case .pending: self.status = "Очікуємо на підтвердження App Store."
                @unknown default: self.status = "App Store не підтвердив покупку."
                }
            } catch {
                self.status = error.localizedDescription
            }
        }
    }
}
