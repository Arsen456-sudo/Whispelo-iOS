//
// Copyright 2026 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import SignalServiceKit
import SignalUI

struct ChatListFolderPickerState: Equatable {
    struct Tab: Hashable {
        let chatFolderId: UUID
        let name: String
    }

    let tabs: [Tab]
    let selectedChatFolderId: UUID?
    let unreadCountsByChatFolder: [UUID: UInt]

    init(viewInfo: CLVViewInfo, unreadCountsByChatFolder: [UUID: UInt]) {
        self.tabs = viewInfo.chatFolders.map { Tab(chatFolderId: $0.chatFolderId, name: $0.displayName) }
        self.unreadCountsByChatFolder = unreadCountsByChatFolder
        // nil means All Chats folder
        self.selectedChatFolderId = viewInfo.selectedChatFolder?.chatFolderId
            ?? viewInfo.chatFolders.first(where: { $0.folderType == .all })?.chatFolderId
    }
}

final class ChatListFolderPickerView: UIView, UIContextMenuInteractionDelegate {

    private static let controlHeight: CGFloat = 36
    private static let barHeight: CGFloat = 44
    private static let barSideInset: CGFloat = 16

    var didSelectFolder: ((UUID) -> Void)?
    var menuElementsForFolder: ((UUID) -> [UIMenuElement])?

    var isEnabled = true {
        didSet {
            isUserInteractionEnabled = isEnabled
            segmentedControl.isEnabled = isEnabled
        }
    }

    private let scrollView = UIScrollView()
    private let segmentedControl = UISegmentedControl()
    private let titleBar = UINavigationBar()
    private lazy var titleView = HomeSegmentedTitleView(control: segmentedControl, controlHeight: Self.controlHeight)
    private var widthConstraint: NSLayoutConstraint!
    private var minimumSegmentWidth: CGFloat = 0
    private var segmentWidths: [CGFloat] = []
    private var needsToRevealSelection = false
    private var lastAvailableWidth: CGFloat = 0
    private var tabs = [ChatListFolderPickerState.Tab]()
    private var unreadCountsByChatFolder = [UUID: UInt]()

    init(filterTitles: [String]? = nil, onSelect: ((Int) -> Void)? = nil) {
        super.init(frame: .zero)

        let container = UIView()
        addSubview(container)
        insetsLayoutMarginsFromSafeArea = false
        preservesSuperviewLayoutMargins = true
        directionalLayoutMargins = .zero
        container.autoPinWidthToSuperview()
        // Keep 48 pt in the list layout, with the control 2 pt higher. Give the
        // native segment room to expand during a drag without growing the list inset.
        let overflow = (Self.barHeight - Self.controlHeight) / 2
        let allowance: CGFloat = 12
        let bottomSpacing: CGFloat = 12
        container.topAnchor.constraint(equalTo: topAnchor, constant: -overflow - allowance).isActive = true
        container.bottomAnchor.constraint(equalTo: bottomAnchor, constant: overflow + allowance - bottomSpacing).isActive = true
        titleBar.clipsToBounds = false

        scrollView.showsHorizontalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        container.addSubview(scrollView)
        scrollView.autoPinEdgesToSuperviewEdges()

        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        titleBar.standardAppearance = appearance
        titleBar.scrollEdgeAppearance = appearance
        titleBar.compactAppearance = appearance
        let item = UINavigationItem()
        item.titleView = titleView
        titleBar.items = [item]
        titleBar.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(titleBar)
        widthConstraint = titleBar.widthAnchor.constraint(equalToConstant: 2 * Self.barSideInset)
        NSLayoutConstraint.activate([
            widthConstraint,
            scrollView.heightAnchor.constraint(equalToConstant: Self.barHeight + 2 * allowance),
            titleBar.heightAnchor.constraint(equalToConstant: Self.barHeight),
            titleBar.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: allowance),
            titleBar.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -allowance),
            // Put the bar's title margins outside the scrollable width.
            titleBar.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: -Self.barSideInset),
            titleBar.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: Self.barSideInset),
        ])
        segmentedControl.addAction(UIAction { [weak self] _ in
            guard let self, let tab = self.tabs[safe: self.segmentedControl.selectedSegmentIndex] else { return }
            self.needsToRevealSelection = true
            self.setNeedsLayout()
            onSelect?(self.segmentedControl.selectedSegmentIndex)
            self.didSelectFolder?(tab.chatFolderId)
        }, for: .valueChanged)
        if let filterTitles, !filterTitles.isEmpty {
            tabs = filterTitles.map { .init(chatFolderId: UUID(), name: $0) }
            segmentedControl.apportionsSegmentWidthsByContent = true
            measureSegments()
            segmentedControl.selectedSegmentIndex = 0
        } else {
            segmentedControl.addInteraction(UIContextMenuInteraction(delegate: self))
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Keep the resting margins in the content inset. The viewport stays edge to edge
        // so the native selected segment has room to expand near either end.
        let inset = UIEdgeInsets(top: 0, left: layoutMargins.left, bottom: 0, right: layoutMargins.right)
        let available = scrollView.bounds.width - inset.left - inset.right
        guard available > 0, !tabs.isEmpty else { return }
        if scrollView.contentInset != inset {
            let startsAtLeadingEdge = scrollView.contentOffset.x <= -scrollView.contentInset.left
            scrollView.contentInset = inset
            if startsAtLeadingEdge {
                scrollView.contentOffset.x = -inset.left
            }
        }
        let proportional = segmentedControl.apportionsSegmentWidthsByContent
        let contentWidth = proportional ? segmentWidths.reduce(0, +) : min(available, minimumSegmentWidth) * CGFloat(tabs.count)
        let controlWidth = max(available, contentWidth)
        let width = controlWidth + 2 * Self.barSideInset
        if widthConstraint.constant != width {
            widthConstraint.constant = width
            titleView.preferredWidth = controlWidth
        }
        if available != lastAvailableWidth {
            lastAvailableWidth = available
            needsToRevealSelection = true
        }
        guard needsToRevealSelection else { return }
        needsToRevealSelection = false
        scrollView.layoutIfNeeded()
        let selectedIndex = segmentedControl.selectedSegmentIndex
        guard tabs.indices.contains(selectedIndex) else { return }
        if proportional, contentWidth > available, segmentWidths.indices.contains(selectedIndex) {
            let prefix = segmentWidths.prefix(selectedIndex).reduce(0, +)
            let width = segmentWidths[selectedIndex]
            let x = segmentedControl.effectiveUserInterfaceLayoutDirection == .rightToLeft ? contentWidth - prefix - width : prefix
            let rect = CGRect(x: x, y: 0, width: width, height: Self.controlHeight)
            scrollView.scrollRectToVisible(segmentedControl.convert(rect, to: scrollView), animated: !UIAccessibility.isReduceMotionEnabled)
            return
        }
        let segmentWidth = segmentedControl.bounds.width / CGFloat(tabs.count)
        guard segmentWidth > 0 else {
            needsToRevealSelection = true
            return
        }
        let segment = CGRect(x: CGFloat(visualIndex(for: selectedIndex)) * segmentWidth, y: 0, width: segmentWidth, height: segmentedControl.bounds.height)
        scrollView.scrollRectToVisible(segmentedControl.convert(segment, to: scrollView), animated: false)
    }

    func configure(state: ChatListFolderPickerState) {
        let foldersChanged = state.tabs.map(\.chatFolderId) != tabs.map(\.chatFolderId)
        if state.tabs != tabs || state.unreadCountsByChatFolder != unreadCountsByChatFolder {
            tabs = state.tabs
            unreadCountsByChatFolder = state.unreadCountsByChatFolder
            if foldersChanged {
                segmentedControl.removeAllSegments()
            }
            measureSegments()
            if foldersChanged { needsToRevealSelection = true }
        }
        let selectedIndex = tabs.firstIndex { $0.chatFolderId == state.selectedChatFolderId } ?? UISegmentedControl.noSegment
        if segmentedControl.selectedSegmentIndex != selectedIndex {
            segmentedControl.selectedSegmentIndex = selectedIndex
            needsToRevealSelection = true
        }
        setNeedsLayout()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            measureSegments()
            needsToRevealSelection = true
            setNeedsLayout()
        }
    }

    private func measureSegments() {
        let font = UIFont.preferredFont(forTextStyle: .subheadline)
        minimumSegmentWidth = 0
        segmentWidths.removeAll(keepingCapacity: true)
        for (index, tab) in tabs.enumerated() {
            let count = unreadCountsByChatFolder[tab.chatFolderId, default: 0]
            let title = count > 0 ? "\(tab.name) \(count.formatted())" : tab.name
            if index >= segmentedControl.numberOfSegments {
                segmentedControl.insertSegment(withTitle: title, at: index, animated: false)
            } else if segmentedControl.titleForSegment(at: index) != title {
                segmentedControl.setTitle(title, forSegmentAt: index)
            }
            let textWidth = (title as NSString).size(withAttributes: [.font: font]).width
            segmentWidths.append(max(44, textWidth.rounded(.up) + 20))
            minimumSegmentWidth = max(minimumSegmentWidth, textWidth.rounded(.up) + 26)
        }
    }

    private func visualIndex(for index: Int) -> Int {
        segmentedControl.effectiveUserInterfaceLayoutDirection == .rightToLeft ? tabs.count - index - 1 : index
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint,
    ) -> UIContextMenuConfiguration? {
        let width = segmentedControl.bounds.width
        guard width > 0, !tabs.isEmpty, location.x >= 0, location.x < width else { return nil }
        let index = visualIndex(for: Int(location.x / width * CGFloat(tabs.count)))
        guard let tab = tabs[safe: index], let elements = menuElementsForFolder?(tab.chatFolderId), !elements.isEmpty else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
            UIMenu(children: elements)
        }
    }
}
