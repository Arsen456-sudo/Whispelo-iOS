// SPDX-License-Identifier: AGPL-3.0-only
import SignalServiceKit
import SignalUI
import UIKit

enum ChatMessageStyle: String, CaseIterable {
    case plain, bubbles

    private static let key = "Whispelo.chatMessageStyle"
    static let didChange = Notification.Name("Whispelo.chatMessageStyle.changed")

    static var current: Self {
        get { Self(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .bubbles }
        set {
            guard newValue != current else { return }
            UserDefaults.standard.set(newValue.rawValue, forKey: key)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    static var plainBackground: UIColor {
        UIColor { traits in
            if traits.accessibilityContrast == .high {
                return traits.userInterfaceStyle == .dark ? .black : .white
            }
            return UIColor(white: traits.userInterfaceStyle == .dark ? 0.075 : 0.975, alpha: 1)
        }
    }

    var title: String {
        switch self {
        case .plain: return OWSLocalizedString("CHAT_STYLE_PLAIN", comment: "Plain messages")
        case .bubbles: return OWSLocalizedString("CHAT_STYLE_BUBBLES", comment: "Message bubbles")
        }
    }

    var detail: String {
        switch self {
        case .plain: return OWSLocalizedString("CHAT_STYLE_PLAIN_INFO", comment: "No wallpaper or bubble fill")
        case .bubbles: return OWSLocalizedString("CHAT_STYLE_BUBBLES_INFO", comment: "Use chat wallpapers and bubbles")
        }
    }
}

final class ChatStyleSettingsController: UITableViewController {
    private let modes = ChatMessageStyle.allCases
    private lazy var selectorControl = UISegmentedControl(items: modes.map(\.title))

    override func viewDidLoad() {
        super.viewDidLoad()
        title = OWSLocalizedString("SETTINGS_CHATS", comment: "Chats")
        navigationItem.largeTitleDisplayMode = .never
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 180
        selectorControl.addAction(UIAction { [weak self] _ in
            guard let self, self.modes.indices.contains(self.selectorControl.selectedSegmentIndex) else { return }
            self.choose(self.modes[self.selectorControl.selectedSegmentIndex])
        }, for: .valueChanged)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 1 }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        OWSLocalizedString("CHAT_STYLE_TITLE", comment: "Message style")
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        ChatMessageStyle.current.detail
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.selectionStyle = .none
        let row = UIStackView()
        row.distribution = .fillEqually
        row.spacing = 12
        let (wallpaper, color) = SSKEnvironment.shared.databaseStorageRef.read { tx in
            let builder = Wallpaper.viewBuilder(for: nil, tx: tx)
            let color = DependenciesBridge.shared.chatColorSettingStore.resolvedChatColor(for: nil, tx: tx)
            return (builder, color)
        }
        for mode in modes {
            let card = AppearanceChoiceButton(frame: .zero)
            card.backgroundColor = mode == .plain ? ChatMessageStyle.plainBackground : .Signal.background
            card.isSelected = mode == ChatMessageStyle.current
            card.isAccessibilityElement = false
            card.accessibilityElementsHidden = true
            if mode == .bubbles, let background = wallpaper?.build().asPreviewView() {
                background.isUserInteractionEnabled = false
                card.addSubview(background)
                background.autoPinEdgesToSuperviewEdges()
            }
            let sample = MessageStyleSample(mode: mode, tint: color.asValue.asChatUIElementTintColor())
            card.addSubview(sample)
            sample.autoPinEdgesToSuperviewEdges()
            card.addAction(UIAction { [weak self] _ in self?.choose(mode) }, for: .primaryActionTriggered)
            row.addArrangedSubview(card)
        }
        let height = row.heightAnchor.constraint(equalTo: row.arrangedSubviews[0].widthAnchor, multiplier: 0.76)
        height.priority = .defaultHigh
        height.isActive = true
        row.heightAnchor.constraint(lessThanOrEqualToConstant: 200).isActive = true
        selectorControl.selectedSegmentIndex = modes.firstIndex(of: ChatMessageStyle.current) ?? 1
        let stack = UIStackView(arrangedSubviews: [row, selectorControl])
        stack.axis = .vertical
        stack.spacing = 12
        cell.contentView.addSubview(stack)
        stack.autoPinEdgesToSuperviewMargins()
        return cell
    }

    private func choose(_ mode: ChatMessageStyle) {
        guard mode != ChatMessageStyle.current else { return }
        ChatMessageStyle.current = mode
        UISelectionFeedbackGenerator().selectionChanged()
        selectorControl.selectedSegmentIndex = modes.firstIndex(of: mode) ?? 1
        tableView.reloadData()
    }
}

private final class MessageStyleSample: UIView {
    private let mode: ChatMessageStyle
    private let tint: UIColor

    init(mode: ChatMessageStyle, tint: UIColor) {
        self.mode = mode
        self.tint = tint
        super.init(frame: .zero)
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), bounds.width > 0, bounds.height > 0 else { return }
        if effectiveUserInterfaceLayoutDirection == .rightToLeft {
            context.translateBy(x: bounds.width, y: 0)
            context.scaleBy(x: -1, y: 1)
        }
        context.scaleBy(x: bounds.width / 160, y: bounds.height / 120)
        func pill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: UIColor) {
            color.setFill()
            UIBezierPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: min(11, h / 2)).fill()
        }
        let bubbles = mode == .bubbles
        if bubbles {
            pill(22, 24, 88, 33, .secondarySystemBackground)
            pill(55, 63, 94, 30, tint)
            pill(97, 95, 52, 16, tint)
        }
        pill(7, 43, 12, 12, .systemIndigo)
        pill(31, 31, 29, 4, .systemIndigo)
        pill(31, 39, 67, 3, .secondaryLabel)
        pill(31, 46, 46, 3, .secondaryLabel)
        let ink: UIColor = bubbles ? .white : .label
        pill(65, 71, 73, 3, ink)
        pill(84, 79, 54, 3, ink.withAlphaComponent(0.7))
        pill(108, 102, 30, 3, ink)
    }
}
