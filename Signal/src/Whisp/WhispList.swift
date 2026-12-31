// SPDX-License-Identifier: AGPL-3.0-only
import UIKit
import SignalServiceKit

final class WhispBackdrop: UIView {
    private let glow = CAGradientLayer()
    private var palette = -1
    private var lower = -2

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = UIColor(red: 0.026, green: 0.025, blue: 0.055, alpha: 1)
        glow.type = .radial
        glow.startPoint = CGPoint(x: 0.5, y: 0.36)
        glow.endPoint = CGPoint(x: 1.03, y: 0.94)
        glow.locations = [0,0.32,0.65,1]
        layer.addSublayer(glow)
        apply(WhispStyle())
        for event in [UIAccessibility.reduceMotionStatusDidChangeNotification,
                      Notification.Name.NSProcessInfoPowerStateDidChange,
                      UIApplication.didBecomeActiveNotification, UIApplication.willResignActiveNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(updateDrift(_:)), name: event, object: nil)
        }
    }
    required init?(coder: NSCoder) { nil }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateDrift(Notification(name: UIApplication.didBecomeActiveNotification))
    }
    @objc private func updateDrift(_ note: Notification) {
        let key = "whispDrift"
        guard window != nil, note.name != UIApplication.willResignActiveNotification,
              UIApplication.shared.applicationState == .active,
              !UIAccessibility.isReduceMotionEnabled, !ProcessInfo.processInfo.isLowPowerModeEnabled else {
            glow.removeAnimation(forKey: key)
            return
        }
        guard glow.animation(forKey: key) == nil else { return }
        let drift = CAKeyframeAnimation(keyPath: "transform")
        drift.values = [CGPoint.zero, CGPoint(x: 44,y: 22), CGPoint(x: 8,y: 54), CGPoint(x: -38,y: 14), CGPoint.zero].map { NSValue(caTransform3D: CATransform3DMakeTranslation($0.x, $0.y, 0)) }
        drift.calculationMode = .cubic
        drift.duration = 24
        drift.repeatCount = .infinity
        glow.add(drift, forKey: key)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let side = max(bounds.width*1.35, bounds.height*0.88)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glow.frame = CGRect(x: bounds.midX-side/2, y: bounds.height*0.28-side*0.36, width: side, height: side)
        CATransaction.commit()
    }
    func apply(_ style: WhispStyle) {
        guard palette != style.color || lower != style.blend else { return }
        palette = style.color
        lower = style.blend
        let p = WhispPalette.get(palette)
        let shade = lower < 0 ? p.shade : WhispPalette.get(lower).shade
        let colors = [p.sky.withAlphaComponent(0.28),p.sky.withAlphaComponent(0.17),
                      shade.withAlphaComponent(0.075),shade.withAlphaComponent(0)].map { $0.cgColor }
        if window != nil, !UIAccessibility.isReduceMotionEnabled {
            let anim = CABasicAnimation(keyPath: "colors")
            anim.fromValue = glow.presentation()?.colors ?? glow.colors
            anim.toValue = colors
            anim.duration = 0.95
            anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            glow.add(anim, forKey: "whispPalette")
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glow.colors = colors
        CATransaction.commit()
    }
}

@MainActor
func whispButton(_ title: String, primary: Bool = false, action: @escaping () -> Void) -> UIButton {
    var config: UIButton.Configuration
    if #available(iOS 26, *) { config = primary ? .prominentGlass() : .glass() }
    else { config = primary ? .filled() : .gray() }
    config.title = title
    config.cornerStyle = .capsule
    config.buttonSize = primary ? .large : .medium
    config.baseForegroundColor = .white
    let button = UIButton(configuration: config, primaryAction: UIAction { _ in action() })
    button.tintColor = primary ? .systemBlue : .white
    button.heightAnchor.constraint(greaterThanOrEqualToConstant: primary ? 52 : 44).isActive = true
    return button
}

@MainActor
func whispLabel(_ style: UIFont.TextStyle) -> UILabel {
    let label = UILabel()
    label.font = .preferredFont(forTextStyle: style)
    label.numberOfLines = 0
    label.adjustsFontForContentSizeCategory = true
    label.textAlignment = .center
    return label
}

class WhispList: UIViewController, UITableViewDataSource, UITableViewDelegate {
    struct Row {
        let title: String
        let detail: String?
        let icon: String?
        let control: UIView?
        let action: (() -> Void)?
        init(_ title: String, _ detail: String? = nil, icon: String? = nil, control: UIView? = nil, action: (() -> Void)? = nil) {
            self.title = title
            self.detail = detail
            self.icon = icon
            self.control = control
            self.action = action
        }
    }
    let backdrop = WhispBackdrop()
    let canvas = WhispCanvas()
    let status = whispLabel(.headline)
    let table = UITableView(frame: .zero, style: .insetGrouped)
    private let hero = UIStackView()
    var sections: [(String?, [Row])] = []
    var pinned = false
    private var heroHeight: NSLayoutConstraint!
    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        navigationItem.largeTitleDisplayMode = .never
        let bar = UINavigationBarAppearance()
        bar.configureWithTransparentBackground()
        bar.titleTextAttributes = [.foregroundColor: UIColor.white]
        navigationItem.scrollEdgeAppearance = bar
        navigationItem.standardAppearance = bar
        backdrop.frame = view.bounds
        backdrop.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        view.addSubview(backdrop)
        hero.axis = .vertical
        hero.addArrangedSubview(canvas)
        hero.addArrangedSubview(status)
        hero.isLayoutMarginsRelativeArrangement = true
        hero.directionalLayoutMargins = .init(top: 0, leading: 18, bottom: 8, trailing: 18)
        heroHeight = canvas.heightAnchor.constraint(equalToConstant: 218)
        heroHeight.isActive = true
        canvas.onState = { [weak self] motion in self?.status.text = motion.title }
        table.backgroundColor = .clear
        table.keyboardDismissMode = .interactive
        table.dataSource = self
        table.delegate = self
        table.translatesAutoresizingMaskIntoConstraints = false
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 58
        table.contentInsetAdjustmentBehavior = pinned ? .never : .automatic
        table.contentInset.bottom = 22
        view.addSubview(table)
        let safe = view.safeAreaLayoutGuide
        setContentScrollView(table, for: .top)
        if #available(iOS 26, *) {
            table.topEdgeEffect.style = .soft
            if pinned {
                let edge = UIScrollEdgeElementContainerInteraction()
                edge.scrollView = table
                edge.edge = .top
                hero.addInteraction(edge)
                table.contentInset.top = 32
                table.verticalScrollIndicatorInsets.top = 32
            }
        }
        if pinned {
            hero.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(hero)
            NSLayoutConstraint.activate([
                hero.topAnchor.constraint(equalTo: safe.topAnchor),
                hero.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
                hero.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
                table.topAnchor.constraint(equalTo: hero.bottomAnchor, constant: -table.contentInset.top)
            ])
        } else {
            table.topAnchor.constraint(equalTo: view.topAnchor).isActive = true
            table.tableHeaderView = hero
        }
        NSLayoutConstraint.activate([
            table.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor)
        ])
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        heroHeight.constant = min(pinned ? 230 : 290, max(90, view.bounds.height * (pinned ? 0.25 : 0.32)))
        if !pinned, table.tableHeaderView != nil {
            let width = table.bounds.width
            let size = hero.systemLayoutSizeFitting(CGSize(width: width,height: 0),
                withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
            if hero.bounds.size != size {
                hero.frame = CGRect(origin: .zero, size: size)
                table.tableHeaderView = hero
            }
        }
    }
    func showHero(_ visible: Bool) {
        if !pinned && (table.tableHeaderView != nil) != visible { table.tableHeaderView = visible ? hero : nil }
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        canvas.active = true
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        canvas.active = false
    }
    func numberOfSections(in tableView: UITableView) -> Int { sections.count }
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { sections[section].1.count }
    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { sections[section].0 }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = sections[indexPath.section].1[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        var config = cell.defaultContentConfiguration()
        config.text = row.title
        config.secondaryText = row.detail
        config.textProperties.numberOfLines = 0
        config.secondaryTextProperties.numberOfLines = 0
        config.secondaryTextProperties.color = .secondaryLabel
        config.image = row.icon.flatMap { UIImage(systemName: $0) }
        config.imageProperties.tintColor = .white
        config.directionalLayoutMargins.top = 13
        config.directionalLayoutMargins.bottom = 13
        cell.contentConfiguration = config
        var background = UIBackgroundConfiguration.listGroupedCell()
        background.backgroundColor = UIColor.white.withAlphaComponent(0.085)
        cell.backgroundConfiguration = background
        cell.accessoryView = row.control
        if row.action == nil { cell.selectionStyle = .none }
        else if row.control == nil { cell.accessoryType = .disclosureIndicator }
        return cell
    }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        sections[indexPath.section].1[indexPath.row].action?()
    }
}
