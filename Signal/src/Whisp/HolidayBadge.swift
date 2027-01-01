// SPDX-License-Identifier: AGPL-3.0-only
import UIKit
import SignalServiceKit
import LibSignalClient

/// Profile decorations stored only on this device, separate from service-issued badges.
enum HolidayBadge: String, CaseIterable {
    case firstStar = "new-year-2027"

    case polarNight = "polar-night"
    case fox = "frost-fox"
    case bell = "jingle"
    case gift = "mint-gift"
    case penguin = "penguin"
    case crystal = "crystal"
    case ginger = "ginger"
    case cocoa = "cocoa"
    case lantern = "lantern"
    case snowman = "snowman"
    case fir = "fir"
    case luna = "luna"
    case owl = "owl"
    case skate = "skate"
    case mittens = "mittens"
    case candle = "candle"
    case deer = "deer"
    case echo, pulse, orbit

    var title: String {
        switch self {
        case .firstStar: return "Перша зоря"
        case .polarNight: return "Полярна ніч"
        case .fox: return "Рудий мороз"
        case .bell: return "Передзвін"
        case .gift: return "М’ятний дар"
        case .penguin: return "Діджей Пін"
        case .crystal: return "Крижинка"
        case .ginger: return "Пряник"
        case .cocoa: return "Зефірка"
        case .lantern: return "Маячок"
        case .snowman: return "Сніговик"
        case .fir: return "Ялинка"
        case .luna: return "Тиха ніч"
        case .owl: return "Сова"
        case .skate: return "Ковзан"
        case .mittens: return "Рукавички"
        case .candle: return "Вогник"
        case .deer: return "Оленятко"
        case .echo: return "Ехо"
        case .pulse: return "Пульс Whisp"
        case .orbit: return "Корона Whisp"
        }
    }

    var asset: String {
        switch self {
        case .firstStar: return "WhispNewYear2027"
        case .polarNight: return "WinterGlobe"
        case .fox: return "WinterFox"
        case .bell: return "WinterJingle"
        case .gift: return "WinterMintGift"
        case .penguin: return "WinterPenguin"
        case .crystal: return "WinterCrystal"
        case .ginger: return "WinterGinger"
        case .cocoa: return "WinterCocoa"
        case .lantern: return "WinterLantern"
        case .snowman: return "WinterSnowman"
        case .fir: return "WinterFir"
        case .luna: return "WinterLuna"
        case .owl: return "WinterOwl"
        case .skate: return "WinterSkate"
        case .mittens: return "WinterMittens"
        case .candle: return "WinterCandle"
        case .deer: return "WinterDeer"
        case .echo: return "WinterEcho"
        case .pulse: return "WinterPulse"
        case .orbit: return "WinterOrbit"
        }
    }

    static let changed = Notification.Name("Whispelo.HolidayBadge.changed")
    var link: String { "whispelo://badge/" + rawValue }

    static func parse(_ url: URL) -> Self? {
        firstStar.link == url.absoluteString ? .firstStar : nil
    }

    @MainActor
    var image: UIImage? { UIImage(named: asset)?.withRenderingMode(.alwaysOriginal) }

    func key(_ tx: DBReadTransaction) -> String? {
        guard let account = DependenciesBridge.shared.tsAccountManager.localIdentifiers(tx: tx) else { return nil }
        return account.aci.serviceIdString + "." + rawValue
    }

    func received(in tx: DBReadTransaction) -> Date? {
        guard let key = key(tx) else { return nil }
        if let earned = KeyValueStore(collection: "Whispelo.HolidayBadges.v1").getDate(key, transaction: tx) {
            return earned
        }
        guard let id = Self.localAccountID(tx) else { return nil }
        return grantDate(for: id)
    }

    @MainActor
    func inspect(from presenter: UIViewController, owned: Bool) {
        guard presenter.presentedViewController == nil else { return }
        let date: Date? = owned ? DependenciesBridge.shared.db.read { self.received(in: $0) } : nil
        presenter.present(HolidayBadgeSheet(badge: self, date: date, isNew: false), animated: true)
    }

    @MainActor
    func open(from root: UIViewController) {
        guard self == .firstStar else { return }
        var presenter = root
        while let next = presenter.presentedViewController, !next.isBeingDismissed {
            presenter = next
        }
        guard !(presenter is HolidayBadgeSheet) else { return }
        let result: (Date, Bool)? = DependenciesBridge.shared.db.write { tx -> (Date, Bool)? in
            guard let key = self.key(tx) else { return nil }
            if let existing = self.received(in: tx) { return (existing, false) }
            let now = Date()
            KeyValueStore(collection: "Whispelo.HolidayBadges.v1").setDate(now, key: key, transaction: tx)
            return (now, true)
        }
        guard let (date, isNew) = result else { return }
        if isNew { NotificationCenter.default.post(name: Self.changed, object: nil) }
        let sheet = HolidayBadgeSheet(badge: self, date: date, isNew: isNew)
        presenter.present(sheet, animated: true)
    }
}

private final class HolidayBadgeSheet: UIViewController {
    private let badge: HolidayBadge
    private let date: Date?
    private let isNew: Bool

    init(badge: HolidayBadge, date: Date?, isNew: Bool) {
        self.badge = badge
        self.date = date
        self.isNew = isNew
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .pageSheet
        sheetPresentationController?.detents = [.medium(), .large()]
        sheetPresentationController?.prefersGrabberVisible = true
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        let art = WinterBadgeArt(badge)
        art.isAccessibilityElement = false
        let heading = whispLabel(.title2)
        art.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        art.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        heading.accessibilityTraits = .header
        heading.text = badge.title
        let detail = whispLabel(.body)
        if isNew {
            detail.text = "Ви отримали новорічний бейдж!"
        } else if let date {
            detail.text = "Бейдж отримано \(date.formatted(date: .long, time: .omitted))"
        } else {
            detail.text = badge.collection.title
        }
        let note = whispLabel(.subheadline)
        note.textColor = .secondaryLabel
        note.text = "\(badge.collection.title) · \(badge.rarity.title)"
        let button = whispButton("Готово", primary: true) { [weak self] in self?.dismiss(animated: true) }
        let stack = UIStackView(arrangedSubviews: [art, heading, detail, note, button])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 8
        stack.setCustomSpacing(16, after: art)
        stack.setCustomSpacing(22, after: note)
        scroll.addSubview(stack)
        let safe = view.safeAreaLayoutGuide
        let content = scroll.contentLayoutGuide
        let artHeight = art.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor, multiplier: 0.37)
        artHeight.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: safe.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -48),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 28),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),
            artHeight,
            art.heightAnchor.constraint(greaterThanOrEqualToConstant: 108),
            art.heightAnchor.constraint(lessThanOrEqualToConstant: 230),
        ])
        if isNew && !UIAccessibility.isReduceMotionEnabled {
            art.transform = CGAffineTransform(scaleX: 0.78, y: 0.78).rotated(by: -0.12)
            UIView.animate(withDuration: 0.65, delay: 0.15, usingSpringWithDamping: 0.68, initialSpringVelocity: 0) {
                art.transform = .identity
            }
        }
    }
}
