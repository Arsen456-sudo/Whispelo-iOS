// SPDX-License-Identifier: AGPL-3.0-only
import UIKit
import SignalServiceKit
import LibSignalClient

/// Profile decorations managed by Whispelo, separate from service-issued badges.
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
    case echo, pulse, orbit, sonata, aurora, eclipse

    case dragon, cherry, whale, kite, vinyl, koi, butterfly, hourglass, lotus, phoenix, palace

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
        case .sonata: return "Соната"
        case .aurora: return "Полярне сяйво"
        case .eclipse: return "Затемнення"
        case .cherry: return "Вишеньки"
        case .whale: return "Китеня"
        case .kite: return "Повітряний змій"
        case .vinyl: return "Вініл"
        case .koi: return "Танець кої"
        case .butterfly: return "Махаон"
        case .hourglass: return "Пісок часу"
        case .lotus: return "Лотос"
        case .phoenix: return "Фенікс"
        case .palace: return "Небесний замок"
        case .dragon: return "Нефритовий дракон"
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
        case .sonata: return "WinterSonata"
        case .aurora: return "WinterAurora"
        case .eclipse: return "WinterEclipse"
        case .cherry: return "WinterCherry"
        case .whale: return "WinterWhale"
        case .kite: return "WinterKite"
        case .vinyl: return "WinterVinyl"
        case .koi: return "WinterKoi"
        case .butterfly: return "WinterButterfly"
        case .hourglass: return "WinterHourglass"
        case .lotus: return "WinterLotus"
        case .phoenix: return "WinterPhoenix"
        case .palace: return "WinterPalace"
        case .dragon: return "WinterDragon"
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

    func received(in tx: DBReadTransaction) -> Date? {
        guard let state = WhispCloud.snapshot(tx) else {
            guard let id = Self.localAccountID(tx) else { return nil }
            return WhispCloud.legacyBadge(self, id: id, tx: tx)
        }
        guard let seconds = state.badges[rawValue] else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    @MainActor
    func inspect(from presenter: UIViewController, owned: Bool) {
        guard presenter.presentedViewController == nil else { return }
        let date: Date? = owned ? DependenciesBridge.shared.db.read { self.received(in: $0) } : nil
        if owned, date != nil {
            presenter.present(BadgeRevealController(self, celebrating: false), animated: true)
        } else {
            presenter.present(HolidayBadgeSheet(badge: self, date: date, isNew: false), animated: true)
        }
    }

    @MainActor
    func open(from root: UIViewController) {
        guard self == .firstStar else { return }
        var presenter = root
        while let next = presenter.presentedViewController, !next.isBeingDismissed {
            presenter = next
        }
        guard !(presenter is HolidayBadgeSheet) else { return }
        Task { [weak presenter] in
            let wasOwned = WhispCloud.current?.badges[rawValue] != nil
            do {
                let state = try await WhispCloud.perform("claim")
                guard let timestamp = state.badges[rawValue] else { return }
                let sheet = HolidayBadgeSheet(badge: self, date: Date(timeIntervalSince1970: timestamp), isNew: !wasOwned)
                presenter?.present(sheet, animated: true)
            } catch {
                let alert = UIAlertController(title: "Ринок бейджів", message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                presenter?.present(alert, animated: true)
            }
        }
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
            detail.text = badge.rarity == .limited ? "Продаж ще не відкрито" : badge.collection.title
        }
        let note = BadgeTierLabel()
        note.configure(badge.rarity)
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
