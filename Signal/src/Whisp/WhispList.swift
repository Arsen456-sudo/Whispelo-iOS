// SPDX-License-Identifier: AGPL-3.0-only
import UIKit
import SignalServiceKit

final class WhispBackdrop: UIView {
    private let glow = CAGradientLayer()
    private let horizon = CAGradientLayer()
    private let dusk = CAGradientLayer()
    private var palette = -1
    private var lower = -2
    private var orb = -2

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = UIColor(red: 0.026, green: 0.025, blue: 0.055, alpha: 1)
        dusk.startPoint = CGPoint(x: 0.15, y: 0)
        dusk.endPoint = CGPoint(x: 0.8, y: 1)
        dusk.locations = [0, 0.45, 1]
        layer.addSublayer(dusk)
        horizon.type = .radial
        horizon.startPoint = CGPoint(x: 0.5, y: 0.5)
        horizon.endPoint = CGPoint(x: 1, y: 1)
        layer.addSublayer(horizon)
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
        dusk.frame = bounds
        horizon.frame = CGRect(x: -side * 0.62, y: bounds.height * 0.74 - side/2, width: side, height: side)
        glow.frame = CGRect(x: bounds.midX-side/2, y: bounds.height*0.28-side*0.36, width: side, height: side)
        CATransaction.commit()
    }
    func apply(_ style: WhispStyle) {
        guard palette != style.color || lower != style.blend || orb != style.orb else { return }
        orb = style.orb
        palette = style.color
        lower = style.blend
        let p = WhispPalette.get(palette)
        let shade = lower < 0 ? p.shade : WhispPalette.get(lower).shade
        let base = UIColor(red: 0.025, green: 0.036, blue: 0.083, alpha: 1)
        let accent = style.orb < 0 ? p.orb : WhispPalette.get(style.orb).orb
        let ramps: [(CAGradientLayer, [UIColor])] = [
            (dusk, [shade.withAlphaComponent(0.34), base, p.body.withAlphaComponent(0.095)]),
            (glow, [p.light.withAlphaComponent(0.36), p.body.withAlphaComponent(0.21),
                    p.body.withAlphaComponent(0.065), p.body.withAlphaComponent(0)]),
            (horizon, [accent.withAlphaComponent(0.16), accent.withAlphaComponent(0.055), accent.withAlphaComponent(0)]),
        ]
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (layer, ramp) in ramps {
            let colors = ramp.map { $0.cgColor }
            if window != nil, !UIAccessibility.isReduceMotionEnabled {
                let anim = CABasicAnimation(keyPath: "colors")
                anim.fromValue = layer.presentation()?.colors ?? layer.colors
                anim.toValue = colors
                anim.duration = 0.8
                anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                layer.add(anim, forKey: "whispPalette")
            }
            layer.colors = colors
        }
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
    if #available(iOS 26, *) { WinterSnow.registerGlass(button) }
    button.tintColor = primary ? UIColor(red: 0.035, green: 0.36, blue: 0.79, alpha: 1) : .white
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
        let navigates: Bool
        init(_ title: String, _ detail: String? = nil, icon: String? = nil, control: UIView? = nil, navigates: Bool = false, action: (() -> Void)? = nil) {
            self.title = title
            self.detail = detail
            self.icon = icon
            self.control = control
            self.navigates = navigates
            self.action = action
        }
    }
    let backdrop = WhispBackdrop()
    let canvas = WhispCanvas()
    let status = whispLabel(.headline)
    let table = UITableView(frame: .zero, style: .insetGrouped)
    private let hero = UIStackView()
    var sections: [(String?, [Row])] = []
    private var goal: UIView?
    func showGoal(_ next: UIView?) {
        goal?.removeFromSuperview()
        goal = next
        if let next {
            hero.setCustomSpacing(16, after: status)
            hero.addArrangedSubview(next)
        }
        view.setNeedsLayout()
    }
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
        hero.directionalLayoutMargins = .init(top: 0, leading: 20, bottom: 8, trailing: 20)
        heroHeight = canvas.heightAnchor.constraint(equalToConstant: 216)
        heroHeight.priority = UILayoutPriority(999)
        heroHeight.isActive = true
        canvas.onState = { [weak self] motion in self?.status.text = motion.title }
        table.backgroundColor = .clear
        table.keyboardDismissMode = .interactive
        table.dataSource = self
        table.delegate = self
        table.translatesAutoresizingMaskIntoConstraints = false
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 60
        table.cellLayoutMarginsFollowReadableWidth = true
        table.sectionHeaderTopPadding = 8
        table.sectionHeaderHeight = UITableView.automaticDimension
        table.sectionFooterHeight = 8
        table.contentInsetAdjustmentBehavior = pinned ? .never : .automatic
        table.contentInset.bottom = 24
        setContentScrollView(table, for: .bottom)
        view.addSubview(table)
        let safe = view.safeAreaLayoutGuide
        setContentScrollView(table, for: .top)
        if #available(iOS 26, *) {
            table.topEdgeEffect.style = .soft
            table.bottomEdgeEffect.style = .soft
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
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let keyboardY = view.keyboardLayoutGuide.layoutFrame.minY
        let covered = max(view.safeAreaInsets.bottom, view.bounds.maxY - keyboardY)
        let inset = 24 + max(0, covered - (pinned ? 0 : view.safeAreaInsets.bottom))
        if table.contentInset.bottom != inset { table.contentInset.bottom = inset }
        let available = keyboardY - view.safeAreaInsets.top
        let compact = pinned && (available < 360 || (traitCollection.preferredContentSizeCategory.isAccessibilityCategory && available < 530))
        let height = pinned ? min(232, max(80, available * 0.29)) : min(288, max(120, view.bounds.height * 0.32))
        if pinned {
            let hidePreview = available < 240
            if canvas.isHidden != hidePreview {
                canvas.isHidden = hidePreview
                canvas.active = !hidePreview
            }
            if status.isHidden != compact { status.isHidden = compact }
        }
        let desired: CGFloat = canvas.isHidden ? 0 : height.rounded()
        if heroHeight.constant != desired { heroHeight.constant = desired }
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
    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        sections[section].0 == nil ? 8 : UITableView.automaticDimension
    }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let row = sections[indexPath.section].1[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        var background = UIBackgroundConfiguration.listGroupedCell()
        background.backgroundColor = UIColor.white.withAlphaComponent(0.085)
        cell.backgroundConfiguration = background
        if let control = row.control {
            configureControl(control, row: row, cell: cell)
            return cell
        }
        var config = cell.defaultContentConfiguration()
        config.text = row.title
        config.secondaryText = row.detail
        config.textProperties.numberOfLines = 0
        config.secondaryTextProperties.numberOfLines = 0
        config.secondaryTextProperties.color = UIColor(white: 0.8, alpha: 1)
        config.textToSecondaryTextVerticalPadding = 4
        if row.icon != nil { config.imageProperties.reservedLayoutSize = CGSize(width: 24, height: 24) }
        config.imageProperties.preferredSymbolConfiguration = .init(pointSize: 19, weight: .regular)
        config.image = row.icon.flatMap { UIImage(systemName: $0) }
        config.imageProperties.tintColor = UIColor(white: 0.88, alpha: 1)
        config.directionalLayoutMargins.top = 12
        config.directionalLayoutMargins.bottom = 12
        cell.contentConfiguration = config
        if row.action == nil { cell.selectionStyle = .none }
        else {
            cell.accessibilityTraits.insert(.button)
            if row.navigates { cell.accessoryType = .disclosureIndicator }
        }
        return cell
    }

    private func configureControl(_ control: UIView, row: Row, cell: UITableViewCell) {
        cell.selectionStyle = .none
        let title = whispLabel(.body)
        title.setContentHuggingPriority(UILayoutPriority(248), for: .horizontal)
        title.textAlignment = .natural
        title.text = row.title
        let copyStack = UIStackView(arrangedSubviews: [title])
        copyStack.axis = .vertical
        copyStack.spacing = 4
        if let detail = row.detail {
            let text = whispLabel(.subheadline)
            text.text = detail
            text.textColor = UIColor(white: 0.8, alpha: 1)
            text.textAlignment = .natural
            copyStack.addArrangedSubview(text)
        }
        let stack = UIStackView(arrangedSubviews: [copyStack,control])
        let stacked = !(control is UISwitch) && (
            traitCollection.preferredContentSizeCategory.isAccessibilityCategory ||
            table.bounds.width < 370 || control is UISlider
        )
        stack.axis = stacked ? .vertical : .horizontal
        copyStack.setContentHuggingPriority(UILayoutPriority(248), for: .horizontal)
        stack.alignment = stacked ? .fill : .center
        stack.spacing = stacked ? 8 : 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(stack)
        let margins = cell.contentView.layoutMarginsGuide
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            stack.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -8),
            stack.heightAnchor.constraint(greaterThanOrEqualToConstant: 36),
        ])
        if let field = control as? UITextField {
            field.textAlignment = stacked ? .natural : .right
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            if !stacked { field.widthAnchor.constraint(equalTo: stack.widthAnchor, multiplier: 0.6).isActive = true }
        }
        if control is UIButton || control is UITextField || control is UISlider {
            let hitHeight = control.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
            hitHeight.identifier = "WhispControlHeight"
            if !control.constraints.contains(where: { $0.identifier == hitHeight.identifier }) { hitHeight.isActive = true }
            if !stacked {
                control.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor, multiplier: 0.62).isActive = true
            }
        }
    }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        sections[indexPath.section].1[indexPath.row].action?()
    }
}
