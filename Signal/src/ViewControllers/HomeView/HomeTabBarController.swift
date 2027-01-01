//
// Copyright 2022 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import BonMot
import SignalServiceKit
import SignalUI
public import UIKit

class HomeTabBarController: UITabBarController, UINavigationControllerDelegate, UITabBarControllerDelegate,
    BadgeObserver, StoryBadgeCountObserver, ConversationSplit, UsernameChangeDelegate, UsernameLinkScanDelegate
{

    init() {
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    enum Tabs: Int, CaseIterable {
        case chatList = 0
        case contacts = 1
        case calls = 2
        case settings = 3

        var title: String {
            switch self {
            case .chatList:
                return OWSLocalizedString(
                    "CHAT_LIST_TITLE_INBOX",
                    comment: "Title for the chat list's default mode.",
                )
            case .contacts:
                return OWSLocalizedString("ONBOARDING_PERMISSIONS_CONTACTS_TITLE", comment: "Title introducing the 'Contacts' permission in the 'onboarding permissions' view.")
            case .calls:
                return OWSLocalizedString(
                    "CALLS_LIST_TITLE",
                    comment: "Title for the calls list view.",
                )
            case .settings:
                return OWSLocalizedString("SETTINGS_NAV_BAR_TITLE", comment: "Title for settings activity")
            }
        }

        // Each pair has identical bounds so selection never changes the item width.
        private static let winterIcons = allCases.map { ($0.artwork(false), $0.artwork(true)) }
        var image: UIImage { Self.winterIcons[rawValue].0 }
        var filled: UIImage { Self.winterIcons[rawValue].1 }

        private func artwork(_ selected: Bool) -> UIImage {
            UIGraphicsImageRenderer(size: CGSize(width: 26, height: 26)).image { context in
                let g = context.cgContext
                g.setLineCap(.round)
                g.setLineJoin(.round)
                g.setLineWidth(1.75)
                g.setStrokeColor(UIColor.black.cgColor)
                g.setFillColor(UIColor.black.cgColor)
                func line(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) {
                    g.move(to: CGPoint(x: a, y: b))
                    g.addLine(to: CGPoint(x: c, y: d))
                    g.strokePath()
                }
                func finish() { g.drawPath(using: selected ? .fillStroke : .stroke) }
                func cut() { g.setBlendMode(selected ? .clear : .normal) }
                switch self {
                case .chatList:
                    g.move(to: CGPoint(x: 3, y: 10))
                    g.addQuadCurve(to: CGPoint(x: 8, y: 5), control: CGPoint(x: 3, y: 5))
                    g.addLine(to: CGPoint(x: 18, y: 5))
                    g.addQuadCurve(to: CGPoint(x: 23, y: 10), control: CGPoint(x: 23, y: 5))
                    g.addLine(to: CGPoint(x: 23, y: 16))
                    g.addQuadCurve(to: CGPoint(x: 18, y: 21), control: CGPoint(x: 23, y: 21))
                    g.addLine(to: CGPoint(x: 12, y: 21))
                    g.addLine(to: CGPoint(x: 6, y: 24))
                    g.addLine(to: CGPoint(x: 6, y: 20))
                    g.addQuadCurve(to: CGPoint(x: 3, y: 16), control: CGPoint(x: 3, y: 20))
                    g.closePath()
                    finish()
                    g.fillEllipse(in: CGRect(x: 5, y: 2, width: 10, height: 5))
                    g.fillEllipse(in: CGRect(x: 12, y: 3, width: 9, height: 6))
                    cut()
                    line(8, 12, 18, 12)
                    line(8, 16, 14, 16)
                case .contacts:
                    g.addEllipse(in: CGRect(x: 8, y: 5, width: 10, height: 10))
                    finish()
                    g.addArc(center: CGPoint(x: 13, y: 8), radius: 5.7, startAngle: .pi, endAngle: 2 * .pi, clockwise: false)
                    g.fillPath()
                    g.fillEllipse(in: CGRect(x: 16, y: 0.5, width: 4, height: 4))
                    line(6, 8, 20, 8)
                    g.move(to: CGPoint(x: 4, y: 23))
                    g.addCurve(to: CGPoint(x: 22, y: 23), control1: CGPoint(x: 4, y: 15), control2: CGPoint(x: 22, y: 15))
                    g.closePath()
                    finish()
                    cut()
                    if selected { line(8.3, 8, 17.7, 8) }
                case .calls:
                    g.move(to: CGPoint(x: 4, y: 3))
                    g.addLine(to: CGPoint(x: 8, y: 3))
                    g.addLine(to: CGPoint(x: 11, y: 9))
                    g.addLine(to: CGPoint(x: 8, y: 12))
                    g.addQuadCurve(to: CGPoint(x: 14, y: 18), control: CGPoint(x: 10, y: 16))
                    g.addLine(to: CGPoint(x: 17, y: 15))
                    g.addLine(to: CGPoint(x: 23, y: 18))
                    g.addLine(to: CGPoint(x: 23, y: 22))
                    g.addCurve(to: CGPoint(x: 4, y: 3), control1: CGPoint(x: 20, y: 28), control2: CGPoint(x: -2, y: 7))
                    g.closePath()
                    finish()
                    line(15, 5, 22, 9)
                    line(15, 9, 22, 5)
                    line(18.5, 6, 18.5, 11)
                    cut()
                    line(4, 8, 8, 6)
                    line(18, 22, 20, 18)
                case .settings:
                    g.translateBy(x: 13, y: 13)
                    for i in 0..<8 {
                        let angle = CGFloat(i) * .pi / 4
                        for (offset, r) in [(-0.39, 8.1), (-0.17, 9.0), (0.0, 11.7), (0.17, 9.0)] {
                            let t = angle + CGFloat(offset)
                            let p = CGPoint(x: cos(t) * CGFloat(r), y: sin(t) * CGFloat(r))
                            if i == 0 && offset < -0.3 { g.move(to: p) } else { g.addLine(to: p) }
                        }
                    }
                    g.closePath()
                    finish()
                    cut()
                    g.addEllipse(in: CGRect(x: -4, y: -4, width: 8, height: 8))
                    finish()
                }
            }.withRenderingMode(.alwaysTemplate)
        }

        var tabBarItem: UITabBarItem {
            UITabBarItem(title: title, image: image, selectedImage: filled)
        }

        var tabIdentifier: String {
            switch self {
            case .chatList:
                return "chats"
            case .contacts:
                return "contacts"
            case .calls:
                return "calls"
            case .settings:
                return "settings"
            }
        }

        // MARK: Detail Placeholder

        fileprivate var detailPlaceholderTitle: NSAttributedString {
            let symbol: SignalSymbol = switch self {
            case .chatList: .message
            case .contacts: .personCircle
            case .calls: .phone
            case .settings: .settings
            }
            return symbol.attributedString(staticFontSize: 64)
        }

        fileprivate var detailPlaceholderBody: NSAttributedString {
            let baseAttributes: [NSAttributedString.Key: Any] = [.font: UIFont.dynamicTypeBody]
            switch self {
            case .chatList:
                let newChatIcon = SignalSymbol.compose.attributedString(for: .body)
                return .nonPluralLocalizedStringWithFormat(
                    OWSLocalizedString(
                        "HOME_CHATS_TAB_PLACEHOLDER",
                        comment: "Displayed on Chats tab when the screen is large (eg iPad) and is split into two columns and no chat is selected.",
                    ),
                    newChatIcon,
                    baseAttributes: baseAttributes,
                )

            case .contacts:
                return NSAttributedString(string: title, attributes: baseAttributes)
            case .calls:
                let callIcon = SignalSymbol.phonePlus.attributedString(for: .body)
                return .nonPluralLocalizedStringWithFormat(
                    OWSLocalizedString(
                        "HOME_CALLS_TAB_PLACEHOLDER",
                        comment: "Displayed on Calls tab when the screen is large (eg iPad) and is split into two columns and nothing is selected.",
                    ),
                    callIcon,
                    baseAttributes: baseAttributes,
                )

            case .settings:
                return NSAttributedString(string: title, attributes: baseAttributes)
            }
        }

        fileprivate var detailPlaceholderViewContentConfiguration: SplitViewDetailPlaceholderViewController.ContentConfiguration {
            .init(title: detailPlaceholderTitle, body: detailPlaceholderBody)
        }
    }

    func makeSplit(
        primary: UIViewController,
        placeholder: UIViewController,
    ) -> HomeTabSplitViewController {
        let splitVC = HomeTabSplitViewController(
            primary: primary,
            placeholder: placeholder,
        )
        splitVC.preferredDisplayMode = .oneBesideSecondary
        splitVC.preferredSplitBehavior = .tile
        splitVC.presentsWithGesture = false // makes primary column always visible
        splitVC.displayModeButtonVisibility = .never
        return splitVC
    }

    lazy var chatListViewController = ChatListViewController(chatListMode: .inbox)
    lazy var chatsSplitViewController = makeSplit(
        primary: chatListViewController,
        placeholder: SplitViewDetailPlaceholderViewController(
            contentConfiguration: Tabs.chatList.detailPlaceholderViewContentConfiguration,
        ),
    )
    lazy var chatListTabBarItem = Tabs.chatList.tabBarItem

    private lazy var contactsViewController = HomeContactsViewController()
    private lazy var contactsSplitViewController = makeSplit(
        primary: contactsViewController,
        placeholder: SplitViewDetailPlaceholderViewController(
            contentConfiguration: Tabs.contacts.detailPlaceholderViewContentConfiguration,
        ),
    )
    private lazy var contactsTabBarItem = Tabs.contacts.tabBarItem

    lazy var callsListViewController = CallsListViewController()
    lazy var callsSplitViewController = makeSplit(
        primary: callsListViewController,
        placeholder: SplitViewDetailPlaceholderViewController(
            contentConfiguration: Tabs.calls.detailPlaceholderViewContentConfiguration,
        ),
    )
    lazy var callsListTabBarItem = Tabs.calls.tabBarItem

    private lazy var settingsViewController = AppSettingsViewController(isHomeTab: true)
    private lazy var settingsSplitViewController = makeSplit(
        primary: settingsViewController,
        placeholder: SplitViewDetailPlaceholderViewController(
            contentConfiguration: Tabs.settings.detailPlaceholderViewContentConfiguration,
        ),
    )
    private lazy var settingsTabBarItem = Tabs.settings.tabBarItem
    private weak var storiesViewController: StoriesViewController?
    var storiesNavigationController: UINavigationController? { storiesViewController?.navigationController }

    /// - returns: Currently selected split view controller.
    /// - warning: Use this property instead of `selectedViewController` because
    /// `selectedViewController` will not return a `UISplitViewController` on iOS 15-18.
    var selectedSplitViewController: HomeTabSplitViewController? {
        guard let selectedViewController = _selectedViewController else { return nil }

        // Unwrap UISplitViewController from HomeTabSplitContainerViewController
        if #unavailable(iOS 26), let splitContainerVC = selectedViewController as? HomeTabSplitContainerViewController {
            return splitContainerVC.splitVC
        }
        return selectedViewController as? HomeTabSplitViewController
    }

    @available(*, unavailable, message: "Use `selectedSplitViewController` instead")
    override var selectedViewController: UIViewController? {
        get { super.selectedViewController }
        set { super.selectedViewController = newValue }
    }

    // We don't allow using `selectedViewController` from outside,
    // but still need to access getter from the inside.
    private var _selectedViewController: UIViewController? { (self as UITabBarController).selectedViewController }

    // There are two things going on here that require this code. The first is a stored property can't
    // conditionally include itself with an @available property, so some type erasing hoops need to be
    // jumped through to persis UITabs in a property.  As for why the need to persist UITabs -
    // UITabs are constructed with a 'viewControllerBuilder' completion that is required to return a
    // fresh UIViewController instance each time a tab is replaced.  This behavior is in conflict with
    // how this view controller manages the same set of child viewcontroller throughout it's lifetime.
    // To avoid having to rebuild the ViewControllers whenever there's a change (e.g. - hiding stories),
    // build UITabs once and persist them in a type erasing array.
    private var _uiTabs = [String: Any]()
    private var _searchTab: Any?
    private lazy var legacySearchItemController: UIViewController = {
        let controller = UIViewController()
        controller.tabBarItem = UITabBarItem(
            title: CommonStrings.searchPlaceholder,
            image: UIImage(resource: .search),
            selectedImage: nil,
        )
        return controller
    }()

    @available(iOS 18, *)
    private var searchTab: UISearchTab {
        if let searchTab = _searchTab as? UISearchTab {
            return searchTab
        }
        let searchTab = UISearchTab { _ in UIViewController() }
        searchTab.image = UIImage(resource: .search)
        if #available(iOS 26, *) {
            // The tab is an action. The selected screen owns the search controller.
            searchTab.automaticallyActivatesSearch = false
        }
        _searchTab = searchTab
        return searchTab
    }

    @available(iOS 18, *)
    private func uiTab(for tab: Tabs) -> UITab {
        var uiTab = _uiTabs[tab.tabIdentifier]
        if uiTab == nil {
            let vc = childControllers(for: tab).viewController
            uiTab = UITab(title: tab.title, image: tab.image, identifier: tab.tabIdentifier) { _ in
                return vc
            }
            _uiTabs[tab.tabIdentifier] = uiTab
        }
        return uiTab as! UITab
    }

    var selectedHomeTab: Tabs {
        get { Tabs(rawValue: selectedIndex) ?? .chatList }
        set {
            if selectedIndex != newValue.rawValue {
                tabIconAnimator.stop()
            }
            selectedIndex = newValue.rawValue
            WinterSnow.navigationChanged()
            if #available(iOS 18, *) { updateWinterIcons(active: newValue) }
        }
    }

    @available(iOS 18, *)
    private func updateWinterIcons(active: Tabs) {
        for tab in Tabs.allCases {
            guard let item = _uiTabs[tab.tabIdentifier] as? UITab else { continue }
            let icon = tab == active ? tab.filled : tab.image
            if item.image !== icon { item.image = icon }
        }
    }

    private let tabIconAnimator = HomeTabIconAnimator()
    private lazy var storyBadgeCountManager = StoryBadgeCountManager()

    override func viewDidLoad() {
        super.viewDidLoad()
        PellsStore.start()

        delegate = self

        view.tintColor = .Signal.label

        NotificationCenter.default.addObserver(self, selector: #selector(storiesEnabledStateDidChange), name: .storiesEnabledStateDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(didEnterForeground), name: .OWSApplicationWillEnterForeground, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshProfileButtons), name: UserProfileNotifications.localProfileDidChange, object: nil)
    }

    @objc
    private func refreshProfileButtons() {
        let controllers: [any HomeTabViewController] = [chatListViewController, contactsViewController, callsListViewController, settingsViewController]
        for controller in controllers where controller.isViewLoaded {
            controller.updateSettingsBarButtonItem()
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        tabIconAnimator.stop()
    }

    /// Set up the home tabs.
    ///
    /// - Important: must be called only once this controller has a window. If
    /// called before, UIKit may not account for the floating tab bar, which can
    /// cover elements (e.g., nav bars) in the tabs' views.
    func setUpTabs() {
        owsAssertDebug(view.window != nil, "Setting up tabs before being added to a window!")

        updateTabBars()
        AppEnvironment.shared.badgeManager.addObserver(self)
        storyBadgeCountManager.beginObserving(observer: self)
    }

    @objc
    private func didEnterForeground() {
        tabIconAnimator.stop()
        if isStoriesTabActive {
            storyBadgeCountManager.markAllStoriesRead()
        }
    }

    private func updateTabBars() {
        tabIconAnimator.stop()
        let newTabs = Tabs.allCases
        if #available(iOS 18, *) {
            self.tabs = newTabs.map(uiTab(for:)) + [searchTab]
            updateWinterIcons(active: selectedHomeTab)
            #if !WHISPELO_SDK26
            if #available(iOS 27, *) {
                prominentTabIdentifier = searchTab.identifier
            }
            #endif
        } else {
            initializeCustomTabBar(tabs: newTabs)
        }
        tabBar.tintColor = .Signal.label
        tabBar.itemPositioning = .fill
    }

    @available(iOS, deprecated: 18)
    private func initializeCustomTabBar(tabs: [Tabs]) {
        // Use our custom tab bar.
        setValue(OWSTabBar(), forKey: "tabBar")

        let homeControllers = tabs
            .map(childControllers(for:))
            .map { viewController, tabBarItem in
                viewController.tabBarItem = tabBarItem
                return viewController
            }
        viewControllers = homeControllers + [legacySearchItemController]
    }

    private func childControllers(for tab: HomeTabBarController.Tabs) -> (
        viewController: UIViewController,
        tabBarItem: UITabBarItem,
    ) {
        func wrapIfNecessary(_ splitVC: HomeTabSplitViewController) -> UIViewController {
            guard #unavailable(iOS 26) else { return splitVC }
            return HomeTabSplitContainerViewController(splitViewController: splitVC)
        }
        switch tab {
        case .chatList:
            return (wrapIfNecessary(chatsSplitViewController), chatListTabBarItem)
        case .contacts:
            return (wrapIfNecessary(contactsSplitViewController), contactsTabBarItem)
        case .calls:
            return (wrapIfNecessary(callsSplitViewController), callsListTabBarItem)
        case .settings:
            return (wrapIfNecessary(settingsSplitViewController), settingsTabBarItem)
        }
    }

    @objc
    private func storiesEnabledStateDidChange() {
        chatListViewController.updateStoriesButton()
    }

    // MARK: - Hiding the tab bar

    // FIXME: Can this conditionally override UITabBarController.isTabBarHidden on iOS 18?
    private var _isTabBarHidden: Bool = false

    /// Hides or displays the tab bar, resizing the selected view controller to fill the space remaining.
    @available(iOS, deprecated: 18, message: "Use UITabBarController.setTabBarHidden(:animated:).")
    func setTabBar(
        hidden: Bool,
        animated: Bool,
        completion: ((Bool) -> Void)? = nil,
    ) {
        defer {
            _isTabBarHidden = hidden
        }

        guard _isTabBarHidden != hidden else {
            tabBar.isHidden = hidden
            completion?(true)
            return
        }

        let oldFrame = tabBar.frame
        let containerHeight = tabBar.superview?.bounds.height ?? 0
        let newMinY = hidden ? containerHeight : containerHeight - oldFrame.height
        let additionalSafeArea = hidden
            ? (-oldFrame.height + view.safeAreaInsets.bottom)
            : (oldFrame.height - view.safeAreaInsets.bottom)

        let animations = {
            self.tabBar.frame = self.tabBar.frame.offsetBy(dx: 0, dy: newMinY - oldFrame.y)
            if let vc = self._selectedViewController {
                var additionalSafeAreaInsets = vc.additionalSafeAreaInsets
                additionalSafeAreaInsets.bottom += additionalSafeArea
                vc.additionalSafeAreaInsets = additionalSafeAreaInsets
            }

            self.view.setNeedsDisplay()
            self.view.layoutIfNeeded()
        }

        if animated {
            // Unhide for animations.
            tabBar.isHidden = false
            let animator = UIViewPropertyAnimator(duration: 0.1, curve: .easeOut) {
                animations()
            }
            animator.addCompletion({
                self.tabBar.isHidden = hidden
                completion?($0 == .end)
            })
            animator.startAnimation()
        } else {
            animations()
            self.tabBar.isHidden = hidden
            completion?(true)
        }
    }

    // MARK: - BadgeObserver

    func didUpdateBadgeCount(_ badgeManager: BadgeManager, badgeCount: BadgeCount) {
        func stringify(_ badgeValue: UInt) -> String? {
            return badgeValue > 0 ? badgeValue.formatted() : nil
        }

        if #available(iOS 18, *) {
            uiTab(for: .chatList).badgeValue = stringify(badgeCount.unreadChatCount)
            uiTab(for: .chatList).accessibilityValue = stringify(badgeCount.unreadChatCount)
            uiTab(for: .calls).badgeValue = stringify(badgeCount.unreadCallsCount)
            uiTab(for: .calls).accessibilityValue = stringify(badgeCount.unreadCallsCount)
        } else {
            chatListTabBarItem.badgeValue = stringify(badgeCount.unreadChatCount)
            chatListTabBarItem.accessibilityValue = stringify(badgeCount.unreadChatCount)
            callsListTabBarItem.badgeValue = stringify(badgeCount.unreadCallsCount)
            callsListTabBarItem.accessibilityValue = stringify(badgeCount.unreadCallsCount)
        }
    }

    // MARK: - StoryBadgeCountObserver

    var isStoriesTabActive: Bool {
        storiesNavigationController != nil && CurrentAppContext().isAppForegroundAndActive()
    }

    func didUpdateStoryBadge(_ badge: String?) {
        chatListViewController.updateStoriesBadge(badge)
    }

    // MARK: - Selected Chat

    var selectedConversationViewController: ConversationViewController? {
        guard selectedHomeTab == .chatList else { return nil }

        var navigationController: UINavigationController
        if chatsSplitViewController.isCollapsed {
            guard
                let primaryNavigationController = chatsSplitViewController.primaryNavigationController,
                primaryNavigationController.viewControllers.count > 1
            else { return nil }

            navigationController = primaryNavigationController
        } else {
            guard let secondaryNavigationController = chatsSplitViewController.secondaryNavigationController
            else { return nil }

            navigationController = secondaryNavigationController
        }

        if let conversationVC = navigationController.findViewController(ofType: ConversationViewController.self) {
            return conversationVC
        }
        return nil
    }

    /// The thread, if any, that is currently presented in the view hieararchy. It may be currently
    /// covered by a modal presentation or a pushed view controller.
    var selectedThread: TSThread? {
        guard selectedHomeTab == .chatList else { return nil }
        return selectedConversationViewController?.thread
    }

    /// - Returns: currently selected thread if its conversation view is visible on the screen, otherwise `nil`.
    var visibleThread: TSThread? {
        guard view.window?.isKeyWindow == true else { return nil }
        guard selectedConversationViewController?.isViewVisible == true else { return nil }
        return selectedThread
    }

    func presentThread(
        threadUniqueId: String,
        action: ConversationViewAction,
        focusMessage: ConversationFocusMessage?,
        animated: Bool,
    ) {
        var animated = animated
        if let presentedViewController {
            if !presentedViewController.isBeingDismissed {
                dismiss(animated: animated)
            }
            // The modal covers the thread until its dismissal finishes.
            animated = false
        }

        selectedHomeTab = .chatList

        if
            let selectedConversationVC = selectedConversationViewController,
            selectedConversationVC.thread.uniqueId == threadUniqueId,
            let navigationController = selectedConversationVC.navigationController
        {
            if navigationController.topViewController !== selectedConversationVC {
                navigationController.popToViewController(selectedConversationVC, animated: animated)
            }

            if let focusMessage {
                selectedConversationVC.ensureInteractionLoadedThenScrollToInteraction(
                    focusMessage.messageId,
                    alignment: .centerIfNotEntirelyOnScreen,
                    isAnimated: animated,
                    shouldHighlight: focusMessage.shouldHighlight,
                )
            }

            selectedConversationVC.performConversationActionWhenVisible(action)
            return
        }

        // Update the last viewed thread on the conversation list so it
        // can maintain its scroll position when navigating back.
        chatListViewController.updateLastViewedThreadUniqueId(
            threadUniqueId,
            animated: animated,
        )
        chatListViewController.lockTableViewContentOffset()

        let conversationViewController = SSKEnvironment.shared.databaseStorageRef.read { tx in
            ConversationViewController.load(
                threadViewModel: ThreadViewModel(
                    threadUniqueId: threadUniqueId,
                    forChatList: false,
                    transaction: tx,
                ),
                action: action,
                focusMessage: focusMessage,
                tx: tx,
            )
        }
        conversationViewController.threadActionProviderDelegate = chatListViewController

        if animated {
            chatsSplitViewController.showDetailViewController(conversationViewController, sender: self)
        } else {
            UIView.performWithoutAnimation {
                chatsSplitViewController.showDetailViewController(conversationViewController, sender: self)
            }
        }
    }

    func closeSelectedConversation(animated: Bool) {
        guard let selectedConversationViewController else { return }

        if chatsSplitViewController.isCollapsed {
            // If we're currently displaying the conversation in the primary nav controller, remove it
            // and everything it pushed to the navigation stack from the nav controller. We don't want
            // to just pop to root as we might have opened this conversation from the archive.
            guard let primaryNavigationController = chatsSplitViewController.primaryNavigationController else {
                owsFailBeta("No primaryNavigationController")
                return
            }
            // Conversation VC might also be wrapped into a separate navigation controller.
            var selectedConversationIndex: Int? = nil
            if let index = primaryNavigationController.viewControllers.firstIndex(of: selectedConversationViewController) {
                selectedConversationIndex = index
            } else if
                let nc = selectedConversationViewController.navigationController,
                let index = primaryNavigationController.viewControllers.firstIndex(of: nc)
            {
                selectedConversationIndex = index
            }
            guard let selectedConversationIndex else {
                owsFailBeta("Could not unwind.")
                return
            }

            let targetViewController = primaryNavigationController.viewControllers[max(0, selectedConversationIndex - 1)]
            primaryNavigationController.popToViewController(targetViewController, animated: animated)
        } else {
            chatsSplitViewController.resetSecondaryViewController()
        }
    }

    // MARK: - App-wide actions

    enum ShowAppSettingsMode {
        enum BackupSettingsPage {
            case landingPage
            case remote(onAppearAction: BackupSettingsViewController.OnAppearAction? = nil)
            case local
        }

        case payments
        case payment(paymentsHistoryItem: PaymentsHistoryItem)
        case paymentsTransferIn
        case appearance
        case avatarBuilder
        case backups(page: BackupSettingsPage = .landingPage)
        case corruptedUsernameResolution
        case corruptedUsernameLinkResolution
        case donate(donateMode: DonateViewController.DonateMode)
        case linkedDevices
        case proxy
        case accountSettings
    }

    func showAppSettingsWithMode(_ mode: ShowAppSettingsMode? = nil, completion: (() -> Void)? = nil) {
        Logger.info("")
        if mode == nil, presentedViewController == nil {
            selectedHomeTab = .settings
            completion?()
            return
        }

        let navigationController = OWSNavigationController()
        let appSettingsViewController = AppSettingsViewController()

        var internalCompletion: (() -> Void)?
        var viewControllers: [UIViewController] = [appSettingsViewController]

        switch mode {
        case nil:
            break

        case .payments:
            let paymentsSettings = PaymentsSettingsViewController(mode: .inAppSettings)
            viewControllers += [paymentsSettings]

        case .payment(let paymentsHistoryItem):
            let paymentsSettings = PaymentsSettingsViewController(mode: .inAppSettings)
            let paymentsDetail = PaymentsDetailViewController(paymentItem: paymentsHistoryItem)
            viewControllers += [paymentsSettings, paymentsDetail]

        case .paymentsTransferIn:
            let paymentsSettings = PaymentsSettingsViewController(mode: .inAppSettings)
            let paymentsTransferIn = PaymentsTransferInViewController()
            viewControllers += [paymentsSettings, paymentsTransferIn]

        case .appearance:
            let appearance = AppearanceSettingsTableViewController()
            viewControllers += [appearance]

        case .avatarBuilder:
            let profile = ProfileSettingsViewController(
                usernameChangeDelegate: appSettingsViewController,
                usernameLinkScanDelegate: appSettingsViewController,
            )
            viewControllers += [profile]
            internalCompletion = { profile.presentAvatarSettingsView() }

        case .backups(let page):
            let backupSettingsVC: UIViewController
            switch page {
            case .landingPage:
                backupSettingsVC = BackupSettingsLandingPageViewController()
            case .remote(let onAppearAction):
                let shouldSkipOnboarding = DependenciesBridge.shared.db.read { tx in
                    if BackupSettingsStore().shouldOverrideShowBackupsOnboarding(tx: tx) {
                        return false
                    }
                    return BackupSettingsStore().haveBackupsEverBeenEnabled(tx: tx)
                }

                backupSettingsVC = BackupOnboardingCoordinator(
                    backupType: .remote,
                ).prepareForPresentation(
                    inNavController: navigationController,
                    onAppearAction: onAppearAction,
                    shouldSkipOnboarding: shouldSkipOnboarding,
                )
            case .local:
                let shouldSkipOnboarding = DependenciesBridge.shared.db.read { tx in
                    if LocalFileBackupStore().shouldOverrideShowLocalBackupsOnboarding(tx: tx) {
                        return false
                    }
                    return LocalFileBackupStore().localBackupsEnabled(tx: tx)
                }

                backupSettingsVC = BackupOnboardingCoordinator(
                    backupType: .local,
                ).prepareForPresentation(
                    inNavController: navigationController,
                    shouldSkipOnboarding: shouldSkipOnboarding,
                )
            }

            viewControllers += [
                backupSettingsVC,
            ]

        case .corruptedUsernameResolution:
            let profile = ProfileSettingsViewController(
                usernameChangeDelegate: appSettingsViewController,
                usernameLinkScanDelegate: appSettingsViewController,
            )
            viewControllers += [profile]
            internalCompletion = { profile.presentUsernameCorruptedResolution() }

        case .corruptedUsernameLinkResolution:
            let profile = ProfileSettingsViewController(
                usernameChangeDelegate: appSettingsViewController,
                usernameLinkScanDelegate: appSettingsViewController,
            )
            viewControllers += [profile]
            internalCompletion = { profile.presentUsernameLinkCorruptedResolution() }

        case .donate:
            completion?()
            return

        case .linkedDevices:
            viewControllers += [LinkedDevicesHostingController()]

        case .proxy:
            viewControllers += [PrivacySettingsViewController(), AdvancedPrivacySettingsViewController(), ProxySettingsViewController()]

        case .accountSettings:
            viewControllers += [AccountSettingsViewController()]
        }

        navigationController.setViewControllers(viewControllers, animated: false)
        DispatchQueue.main.async { [weak self] in
            self?.presentFormSheet(navigationController, animated: true) {
                completion?()
                internalCompletion?()
            }
        }
    }

    func showStories() {
        guard StoryManager.areStoriesEnabled, presentedViewController == nil,
              storiesNavigationController == nil,
              selectedSplitViewController?.primaryNavigationController?.transitionCoordinator == nil else { return }
        presentStories(showingMyStories: false, animated: true)
    }

    private func presentStories(showingMyStories: Bool, animated: Bool) {
        let stories = StoriesViewController(spoilerState: SpoilerRenderState())
        storiesViewController = stories
        storyBadgeCountManager.markAllStoriesRead()
        didUpdateStoryBadge(nil)
        if let split = selectedSplitViewController, let navigation = split.primaryNavigationController {
            stories.hidesBottomBarWhenPushed = split.isCollapsed
            navigation.pushViewController(stories, animated: animated && !showingMyStories)
            if showingMyStories { stories.showMyStories(animated: animated) }
        } else {
            let navigation = OWSNavigationController(rootViewController: stories)
            if showingMyStories { stories.showMyStories(animated: false) }
            presentFullScreen(navigation, animated: animated)
        }
    }

    func showMyStoriesController(animated: Bool) {
        if let stories = storiesViewController, let navigation = stories.navigationController {
            navigation.popToViewController(stories, animated: false)
            stories.showMyStories(animated: animated)
        } else if presentedViewController != nil {
            dismiss(animated: true) { [weak self] in self?.showMyStoriesController(animated: animated) }
        } else {
            presentStories(showingMyStories: true, animated: animated)
        }
    }

    func showProfile() {
        guard presentedViewController == nil else { return }
        let profile = ProfileSettingsViewController(
            usernameChangeDelegate: self,
            usernameLinkScanDelegate: self,
            isStandalone: true,
        )
        if let navigationController = selectedSplitViewController?.primaryNavigationController {
            guard navigationController.topViewController is HomeTabViewController,
                  navigationController.transitionCoordinator?.isInteractive != true else { return }
            profile.hidesBottomBarWhenPushed = selectedSplitViewController?.isCollapsed == true
            navigationController.pushViewController(profile, animated: true)
        } else {
            presentFullScreen(OWSNavigationController(rootViewController: profile), animated: true)
        }
    }

    func showArchiveFromSettings() {
        settingsViewController.navigationItem.searchController?.isActive = false
        selectedHomeTab = .chatList
        let openArchive = { [weak self] in
            guard let self, self.selectedHomeTab == .chatList,
                  self.chatListViewController.presentedChatListViewController == nil else { return }
            self.chatListViewController.showArchivedConversations()
        }
        if let coordinator = transitionCoordinator,
           coordinator.animate(alongsideTransition: nil, completion: { context in
               if !context.isCancelled { openArchive() }
           }) { return }
        openArchive()
    }

    func usernameStateDidChange(newState: Usernames.LocalUsernameState) {}

    func usernameLinkScanned(_ usernameLink: Usernames.UsernameLink) {
        if let navigationController = selectedSplitViewController?.primaryNavigationController,
           let profileIndex = navigationController.viewControllers.firstIndex(where: { $0 is ProfileSettingsViewController }),
           profileIndex > 0 {
            navigationController.popToViewController(navigationController.viewControllers[profileIndex - 1], animated: true) { [weak self] in
                guard let self else { return }
                AppSettingsViewController.openUsernameLink(usernameLink, from: self)
            }
            return
        }
        dismiss(animated: true) { [weak self] in
            guard let self else { return }
            AppSettingsViewController.openUsernameLink(usernameLink, from: self)
        }
    }

    // MARK: - Keyboard Shortcuts

    override var canBecomeFirstResponder: Bool {
        return true
    }

    let appWideKeyCommands = [
        UIKeyCommand(
            action: #selector(showAppSettings),
            input: ",",
            modifierFlags: .command,
            discoverabilityTitle: CommonStrings.openAppSettingsButton,
        ),
    ]

    let chatListKeyCommands = [
        UIKeyCommand(
            action: #selector(showNewConversationView),
            input: "n",
            modifierFlags: .command,
            discoverabilityTitle: OWSLocalizedString(
                "KEY_COMMAND_NEW_MESSAGE",
                comment: "A keyboard command to present the new message dialog.",
            ),
        ),
        UIKeyCommand(
            action: #selector(showNewGroupView),
            input: "g",
            modifierFlags: .command,
            discoverabilityTitle: OWSLocalizedString(
                "KEY_COMMAND_NEW_GROUP",
                comment: "A keyboard command to present the new group dialog.",
            ),
        ),
        UIKeyCommand(
            action: #selector(focusSearch),
            input: "f",
            modifierFlags: .command,
            discoverabilityTitle: OWSLocalizedString(
                "KEY_COMMAND_SEARCH",
                comment: "A keyboard command to begin a search on the conversation list.",
            ),
        ),
        UIKeyCommand(
            action: #selector(selectPreviousConversation),
            input: UIKeyCommand.inputUpArrow,
            modifierFlags: .alternate,
            discoverabilityTitle: OWSLocalizedString(
                "KEY_COMMAND_PREVIOUS_CONVERSATION",
                comment: "A keyboard command to jump to the previous conversation in the list.",
            ),
        ),
        UIKeyCommand(
            action: #selector(selectNextConversation),
            input: UIKeyCommand.inputDownArrow,
            modifierFlags: .alternate,
            discoverabilityTitle: OWSLocalizedString(
                "KEY_COMMAND_NEXT_CONVERSATION",
                comment: "A keyboard command to jump to the next conversation in the list.",
            ),
        ),
    ] + [
        UIKeyCommand(
            action: #selector(selectPreviousConversation),
            input: "\t",
            modifierFlags: [.control, .shift],
            discoverabilityTitle: OWSLocalizedString(
                "KEY_COMMAND_PREVIOUS_CONVERSATION",
                comment: "A keyboard command to jump to the previous conversation in the list.",
            ),
        ),
        UIKeyCommand(
            action: #selector(selectNextConversation),
            input: "\t",
            modifierFlags: .control,
            discoverabilityTitle: OWSLocalizedString(
                "KEY_COMMAND_NEXT_CONVERSATION",
                comment: "A keyboard command to jump to the next conversation in the list.",
            ),
        ),
    ].map {
        $0.wantsPriorityOverSystemBehavior = true
        return $0
    }

    var selectedConversationKeyCommands: [UIKeyCommand] {
        return [
            UIKeyCommand(
                action: #selector(openConversationSettings),
                input: "i",
                modifierFlags: [.command, .shift],
                discoverabilityTitle: OWSLocalizedString(
                    "KEY_COMMAND_CONVERSATION_INFO",
                    comment: "A keyboard command to open the current conversation's settings.",
                ),
            ),
            UIKeyCommand(
                action: #selector(openAllMedia),
                input: "m",
                modifierFlags: [.command, .shift],
                discoverabilityTitle: OWSLocalizedString(
                    "KEY_COMMAND_ALL_MEDIA",
                    comment: "A keyboard command to open the current conversation's all media view.",
                ),
            ),
            UIKeyCommand(
                action: #selector(openGifSearch),
                input: "g",
                modifierFlags: [.command, .shift],
                discoverabilityTitle: OWSLocalizedString(
                    "KEY_COMMAND_GIF_SEARCH",
                    comment: "A keyboard command to open the current conversations GIF picker.",
                ),
            ),
            UIKeyCommand(
                action: #selector(openAttachmentKeyboard),
                input: "u",
                modifierFlags: .command,
                discoverabilityTitle: OWSLocalizedString(
                    "KEY_COMMAND_ATTACHMENTS",
                    comment: "A keyboard command to open the current conversation's attachment picker.",
                ),
            ),
            UIKeyCommand(
                action: #selector(openStickerKeyboard),
                input: "s",
                modifierFlags: [.command, .shift],
                discoverabilityTitle: OWSLocalizedString(
                    "KEY_COMMAND_STICKERS",
                    comment: "A keyboard command to open the current conversation's sticker picker.",
                ),
            ),
            UIKeyCommand(
                action: #selector(archiveSelectedConversation),
                input: "a",
                modifierFlags: [.command, .shift],
                discoverabilityTitle: OWSLocalizedString(
                    "KEY_COMMAND_ARCHIVE",
                    comment: "A keyboard command to archive the current conversation.",
                ),
            ),
            UIKeyCommand(
                action: #selector(unarchiveSelectedConversation),
                input: "u",
                modifierFlags: [.command, .shift],
                discoverabilityTitle: OWSLocalizedString(
                    "KEY_COMMAND_UNARCHIVE",
                    comment: "A keyboard command to unarchive the current conversation.",
                ),
            ),
            UIKeyCommand(
                action: #selector(focusInputToolbar),
                input: "t",
                modifierFlags: [.command, .shift],
                discoverabilityTitle: OWSLocalizedString(
                    "KEY_COMMAND_FOCUS_COMPOSER",
                    comment: "A keyboard command to focus the current conversation's input field.",
                ),
            ),
        ]
    }

    override var keyCommands: [UIKeyCommand]? {
        // If there is a modal presented over us, or another window above us, don't respond to keyboard commands.
        guard presentedViewController == nil, view.window?.isKeyWindow == true else { return nil }

        // Don't allow keyboard commands while presenting context menu.
        guard selectedConversationViewController?.isPresentingContextMenu != true else { return nil }

        var keyCommands = appWideKeyCommands
        if selectedThread != nil {
            keyCommands += selectedConversationKeyCommands
        }
        if selectedHomeTab == .chatList {
            keyCommands += chatListKeyCommands
        } else if selectedSplitViewController?.primaryNavigationController?.topViewController is HomeTabViewController {
            keyCommands.append(UIKeyCommand(
                action: #selector(focusSearch),
                input: "f",
                modifierFlags: .command,
                discoverabilityTitle: CommonStrings.searchPlaceholder,
            ))
        }
        return keyCommands
    }

    @objc
    func showNewConversationView() {
        chatListViewController.showNewConversationView()
    }

    @objc
    func showNewGroupView() {
        chatListViewController.showNewGroupView()
    }

    @objc
    func showAppSettings() {
        showAppSettingsWithMode()
    }

    func showCameraView(completion: ((UINavigationController) -> Void)? = nil) {
        selectedHomeTab = .chatList
        chatListViewController.presentCameraView(completion: completion)
    }

    @objc
    func focusSearch() {
        if selectedHomeTab == .chatList {
            chatListViewController.focusSearch()
        } else {
            focusCurrentTabSearch()
        }
    }

    @objc
    func selectPreviousConversation() {
        chatListViewController.selectPreviousConversation()
    }

    @objc
    func selectNextConversation() {
        chatListViewController.selectNextConversation()
    }

    @objc
    func archiveSelectedConversation() {
        chatListViewController.archiveSelectedConversation()
    }

    @objc
    func unarchiveSelectedConversation() {
        chatListViewController.unarchiveSelectedConversation()
    }

    @objc
    func openConversationSettings() {
        guard let selectedConversationViewController else {
            return owsFailDebug("unexpectedly missing selected conversation")
        }
        selectedConversationViewController.showConversationSettings()
    }

    @objc
    func focusInputToolbar() {
        guard let selectedConversationViewController else {
            return owsFailDebug("unexpectedly missing selected conversation")
        }
        selectedConversationViewController.focusInputToolbar()
    }

    @objc
    func openAllMedia() {
        guard let selectedConversationViewController else {
            return owsFailDebug("unexpectedly missing selected conversation")
        }
        selectedConversationViewController.openAllMedia()
    }

    @objc
    func openStickerKeyboard() {
        guard let selectedConversationViewController else {
            return owsFailDebug("unexpectedly missing selected conversation")
        }
        selectedConversationViewController.openStickerKeyboard()
    }

    @objc
    func openAttachmentKeyboard() {
        guard let selectedConversationViewController else {
            return owsFailDebug("unexpectedly missing selected conversation")
        }
        selectedConversationViewController.openAttachmentKeyboard()
    }

    @objc
    func openGifSearch() {
        guard let selectedConversationViewController else {
            return owsFailDebug("unexpectedly missing selected conversation")
        }
        selectedConversationViewController.openGifSearch()
    }

    // MARK: - UITabBarControllerDelegate

    private func focusCurrentTabSearch() {
        let visibleController = selectedSplitViewController?.primaryNavigationController?.topViewController
        (visibleController as? HomeTabViewController)?.focusHomeTabSearch()
    }

    @available(iOS 18, *)
    func tabBarController(_ tabBarController: UITabBarController, shouldSelectTab tab: UITab) -> Bool {
        if tab === searchTab {
            tabIconAnimator.animateArtwork(tab.image, tab: nil, in: tabBar)
            focusCurrentTabSearch()
            return false
        }

        // Scroll primary to top when user taps on the currently selected tab.
        if
            tab == tabBarController.selectedTab,
            let homeTabBarController = tabBarController as? HomeTabBarController,
            let homeTabSplitViewController = homeTabBarController.selectedSplitViewController
        {
            if let selected = Tabs.allCases.first(where: { $0.tabIdentifier == tab.identifier }) {
                tabIconAnimator.animateArtwork(tab.image, tab: selected, in: tabBar)
            }
            homeTabSplitViewController.scrollPrimaryViewControllerToTop(animated: true)
        }

        return true
    }

    @available(iOS, deprecated: 18)
    func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
        if viewController === legacySearchItemController {
            focusCurrentTabSearch()
            return false
        }

        // Scroll primary to top when user taps on the currently selected tab.
        if
            _selectedViewController === viewController,
            let homeTabBarController = tabBarController as? HomeTabBarController,
            let homeTabSplitViewController = homeTabBarController.selectedSplitViewController
        {
            homeTabSplitViewController.scrollPrimaryViewControllerToTop(animated: true)
        } else if _selectedViewController !== viewController,
                  let index = viewControllers?.firstIndex(where: { $0 === viewController }),
                  let tab = Tabs(rawValue: index),
                  let item = viewController.tabBarItem {
            tabIconAnimator.play(tab, image: tab.filled, scale: traitCollection.displayScale) { [weak item] image in
                item?.selectedImage = image
            }
        }

        return true
    }

    @available(iOS 18, *)
    func tabBarController(_ tabBarController: UITabBarController, didSelectTab selectedTab: UITab, previousTab: UITab?) {
        guard
            previousTab != nil,
            previousTab !== selectedTab,
            let tab = Tabs.allCases.first(where: { $0.tabIdentifier == selectedTab.identifier })
        else {
            return
        }
        tabIconAnimator.stop()
        updateWinterIcons(active: tab)
        WinterSnow.navigationChanged()
        if #available(iOS 26, *) {
            tabIconAnimator.animateArtwork(selectedTab.image, tab: tab, in: tabBar)
            return
        }
        tabIconAnimator.play(tab, image: tab.filled, scale: traitCollection.displayScale) { [weak selectedTab] image in
            selectedTab?.image = image
        }
    }

    // MARK: - UINavigationControllerDelegate

    weak var navigationTransitionDelegate: UINavigationControllerDelegate?

    func navigationController(
        _ navigationController: UINavigationController,
        interactionControllerFor animationController: UIViewControllerAnimatedTransitioning,
    ) -> UIViewControllerInteractiveTransitioning? {
        navigationTransitionDelegate?.navigationController?(
            navigationController,
            interactionControllerFor: animationController,
        )
    }

    func navigationController(
        _ navigationController: UINavigationController,
        animationControllerFor operation: UINavigationController.Operation,
        from fromVC: UIViewController,
        to toVC: UIViewController,
    ) -> UIViewControllerAnimatedTransitioning? {
        navigationTransitionDelegate?.navigationController?(
            navigationController,
            animationControllerFor: operation,
            from: fromVC,
            to: toVC,
        )
    }
}

@available(iOS, deprecated: 18)
public class OWSTabBar: UITabBar {

    public required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public static let backgroundBlurMutingFactor: CGFloat = 0.5
    var blurEffectView: UIVisualEffectView?

    override init(frame: CGRect) {
        super.init(frame: frame)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(themeDidChange),
            name: .themeDidChange,
            object: nil,
        )
    }

    override public var isHidden: Bool {
        didSet {
            if !isHidden {
                applyTheme()
            }
        }
    }

    // MARK: Theme

    var tabBarBackgroundColor: UIColor {
        Theme.navbarBackgroundColor
    }

    fileprivate func applyTheme() {
        guard isHidden == false else { return }

        guard UIAccessibility.isReduceTransparencyEnabled == false else {
            blurEffectView?.isHidden = true
            self.backgroundImage = UIImage.image(color: tabBarBackgroundColor)
            return
        }

        let blurEffect = Theme.barBlurEffect
        let blurEffectView: UIVisualEffectView = {
            if let existingBlurEffectView = self.blurEffectView {
                existingBlurEffectView.isHidden = false
                return existingBlurEffectView
            }

            let blurEffectView = UIVisualEffectView()
            blurEffectView.isUserInteractionEnabled = false

            self.blurEffectView = blurEffectView
            self.insertSubview(blurEffectView, at: 0)
            blurEffectView.autoPinEdgesToSuperviewEdges()

            return blurEffectView
        }()

        blurEffectView.effect = blurEffect

        // remove hairline below bar.
        self.shadowImage = UIImage()

        // Alter the visual effect view's tint to match our background color
        // so the tabbar, when over a solid color background matching tabBarBackgroundColor,
        // exactly matches the background color. This is brittle, but there is no way to get
        // this behavior from UIVisualEffectView otherwise.
        if
            let tintingView = blurEffectView.subviews.first(where: {
                String(describing: type(of: $0)) == "_UIVisualEffectSubview"
            })
        {
            tintingView.backgroundColor = tabBarBackgroundColor.withAlphaComponent(OWSNavigationBar.backgroundBlurMutingFactor)
            self.backgroundImage = UIImage()
        } else {
            if #available(iOS 17, *) { owsFailDebug("Check if this still works on new iOS version.") }

            owsFailDebug("Unexpectedly missing visual effect subview")
            // If we can't find the tinting subview (e.g. a new iOS version changed the behavior)
            // We'll make the tabBar more translucent by setting a background color.
            let color = tabBarBackgroundColor.withAlphaComponent(OWSNavigationBar.backgroundBlurMutingFactor)
            self.backgroundImage = UIImage.image(color: color)
        }
    }

    @objc
    private func themeDidChange() {
        applyTheme()
    }
}

private class SplitViewDetailPlaceholderViewController: OWSViewController {

    struct ContentConfiguration {
        let title: NSAttributedString
        let body: NSAttributedString
    }

    private let contentConfiguration: ContentConfiguration

    init(contentConfiguration: ContentConfiguration) {
        self.contentConfiguration = contentConfiguration
        super.init()
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = UIColor.Signal.background

        let titleLabel = UILabel()
        titleLabel.attributedText = contentConfiguration.title
            .styled(with: .color(.Signal.secondaryLabel))
        titleLabel.isAccessibilityElement = false

        let bodyLabel = UILabel()
        bodyLabel.attributedText = contentConfiguration.body
            .styled(with: .color(.Signal.secondaryLabel))

        let stackView = UIStackView(arrangedSubviews: [titleLabel, bodyLabel])
        stackView.axis = .vertical
        stackView.spacing = 12
        stackView.alignment = .center
        stackView.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(stackView)
        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(greaterThanOrEqualTo: contentLayoutGuide.topAnchor),
            stackView.centerYAnchor.constraint(equalTo: contentLayoutGuide.centerYAnchor),
            stackView.leadingAnchor.constraint(greaterThanOrEqualTo: contentLayoutGuide.leadingAnchor),
            stackView.centerXAnchor.constraint(equalTo: contentLayoutGuide.centerXAnchor),
        ])
    }
}

class HomeTabSplitViewController: UISplitViewController, UISplitViewControllerDelegate, UINavigationControllerDelegate {

    private let placeholderViewController: UIViewController

    private static let minColumnWidth: CGFloat = 280
    private static let maxColumnWidth: CGFloat = 400

    fileprivate init(primary: UIViewController, placeholder: UIViewController) {
        placeholderViewController = placeholder

        super.init(style: .doubleColumn)

        delegate = self
        setViewController(primary, for: .primary)
        setViewController(placeholder, for: .secondary)

        minimumPrimaryColumnWidth = Self.minColumnWidth
        applyMaxColumnWidth()
        preferredPrimaryColumnWidthFraction = 0.42

        // On iOS 26 and later, when navigating between chat list and conversation screen,
        // collapsed UISplitViewController will call `splitViewController(_:willShow:)` and
        // `splitViewController(_:willHide:)` for both columns as one would expect.
        // However, those delegate callbacks are not called for the collapsed split view
        // controller on iOS 15-18. To handle the change from the root view (eg chat list)
        // to detail view (eg convesation view) and back, and update visibility
        // of the tab bar accordingly, we need to monitor UINavigationController
        // for the `primary` column. That navigation controller is the one that responsible
        // for presenting anything that's pushed on top of the root in a collapsed split view.
        if #unavailable(iOS 26) {
            primaryNavigationController?.delegate = self
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - View Controller management

    fileprivate var primaryNavigationController: UINavigationController? {
        let vc = viewController(for: .primary)
        return (vc as? UINavigationController) ?? vc?.navigationController
    }

    fileprivate var secondaryNavigationController: UINavigationController? {
        let vc = viewController(for: .secondary)
        return (vc as? UINavigationController) ?? vc?.navigationController
    }

    /// - returns: When collapsed: top view controller in the primary column's navigation stack.
    /// When expanded: top view controller in the secondary column's navigation stack, falling back to primary column
    /// if secondary is empty.
    var topViewController: UIViewController? {
        if isCollapsed {
            var top: UIViewController? = primaryNavigationController
            // The collapsed detail can arrive as a nested navigation controller
            while let nc = top as? UINavigationController { top = nc.topViewController }
            return top
        }
        return secondaryNavigationController?.topViewController ?? primaryNavigationController?.topViewController
    }

    private var homeTabBarController: HomeTabBarController? {
        tabBarController as? HomeTabBarController
    }

    /// - returns: Root view controller for the primary column as `HomeTabViewController`.
    private var homeTabViewController: HomeTabViewController? {
        primaryNavigationController?.viewControllers.first as? HomeTabViewController
    }

    private func updateTabBar(displayMode mode: DisplayMode? = nil, animated: Bool = false) {
        guard
            let homeTabBarController,
            homeTabBarController.selectedSplitViewController === self
        else { return }

        let isPrimaryVisible: Bool
        if isCollapsed {
            // Collapsed: primary is "showing" when only its root is on the merged stack
            isPrimaryVisible = (primaryNavigationController?.viewControllers.count ?? 1) <= 1
        } else {
            isPrimaryVisible = (mode ?? displayMode) != .secondaryOnly
        }
        if #available(iOS 18, *) {
            let shouldHide = !isPrimaryVisible
            if homeTabBarController.isTabBarHidden != shouldHide {
                homeTabBarController.setTabBarHidden(shouldHide, animated: animated)
            }
        } else {
            homeTabBarController.setTabBar(hidden: !isPrimaryVisible, animated: animated)
        }
    }

    fileprivate func scrollPrimaryViewControllerToTop(animated: Bool) {
        guard let homeTabViewController else {
            owsFailDebug("Could not find homeTabViewController")
            return
        }
        homeTabViewController.scrollToTop(animated: animated && !UIAccessibility.isReduceMotionEnabled)
    }

    fileprivate func resetSecondaryViewController() {
        // This is used primarily to to unload `ConversationViewController`
        // once user navigates back from a conversation view back to the chat list
        // in a collapsed split view controller.
        // While there's no memory leak if we don't do this - keeping an active
        // chat view around might lead to an unwanted behavior if `ConversationViewController`
        // isn't careful about what it is doing while being loaded but not visible on the screen.
        setViewController(placeholderViewController, for: .secondary)
    }

    private func resetSecondaryViewControllerIfNeeded() {
        guard isCollapsed else { return }
        if #available(iOS 26, *) {
            guard isShowing(.primary) else { return }
        } else {
            guard (primaryNavigationController?.viewControllers.count ?? 0) <= 1 else {
                return
            }
        }
        resetSecondaryViewController()
    }

    // MARK: - UISplitViewController overrides

    override func setViewController(_ vc: UIViewController?, for column: UISplitViewController.Column) {
        guard #unavailable(iOS 26) else {
            super.setViewController(vc, for: column)
            return
        }
        guard let vc else {
            super.setViewController(vc, for: column)
            return
        }
        // For proper functioning on pre-iOS 26 devices it is necessary to wrap
        // each view controller in a navigation controller.
        if vc is UINavigationController {
            super.setViewController(vc, for: column)
        } else {
            super.setViewController(OWSNavigationController(rootViewController: vc), for: column)
        }
    }

    override func showDetailViewController(_ vc: UIViewController, sender: Any?) {
        guard #unavailable(iOS 26) else {
            super.showDetailViewController(vc, sender: sender)
            return
        }
        // For proper functioning on pre-iOS 26 devices it is necessary to wrap
        // each view controller in a navigation controller.
        if vc is UINavigationController {
            super.showDetailViewController(vc, sender: sender)
        } else {
            super.showDetailViewController(OWSNavigationController(rootViewController: vc), sender: sender)
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateTabBar(animated: animated) // covers tab switches
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()

        #if !WHISPELO_SDK26
        if #available(iOS 27.1, *) {
            isPartiallyFolded = !view.reservedRegions(kind: .division).isEmpty
        }
        #endif
    }

    // MARK: - Fold

    private var isPartiallyFolded = false {
        didSet {
            if isPartiallyFolded != oldValue {
                applyMaxColumnWidth()
            }
        }
    }

    private func applyMaxColumnWidth() {
        maximumPrimaryColumnWidth = if isPartiallyFolded {
            UISplitViewController.automaticDimension
        } else {
            Self.maxColumnWidth
        }
    }

    // MARK: - UISplitViewControllerDelegate

    func splitViewController(
        _ svc: UISplitViewController,
        topColumnForCollapsingToProposedTopColumn proposedTopColumn: UISplitViewController.Column,
    ) -> UISplitViewController.Column {
        var topColumn = UISplitViewController.Column.primary
        // If there is a conversation selected in expanded state, keep the chat visible by collapsing into the secondary column.
        if
            proposedTopColumn == .secondary,
            let homeTabBarController,
            svc === homeTabBarController.chatsSplitViewController,
            homeTabBarController.selectedConversationViewController != nil
        {
            topColumn = proposedTopColumn
        }
        return topColumn
    }

    func splitViewController(_ svc: UISplitViewController, willShow column: UISplitViewController.Column) {
        guard column == .primary, homeTabBarController?.selectedSplitViewController === svc else { return }

        if let transitionCoordinator = svc.transitionCoordinator {
            transitionCoordinator.animate(alongsideTransition: { _ in self.updateTabBar() }) { context in
                if context.isCancelled { self.updateTabBar() }
            }
        } else {
            updateTabBar()
        }
    }

    func splitViewController(_ svc: UISplitViewController, willHide column: UISplitViewController.Column) {
        guard homeTabBarController?.selectedSplitViewController === svc else { return }

        if let transitionCoordinator = svc.transitionCoordinator {
            transitionCoordinator.animate(
                alongsideTransition: { _ in
                    guard column == .primary else { return }
                    if svc.isCollapsed {
                        UIView.performWithoutAnimation { self.updateTabBar() }
                    } else {
                        self.updateTabBar()
                    }
                },
                completion: { context in
                    if context.isCancelled { self.updateTabBar() }
                    // Unload secondary at the end of transition that wasn't canceled.
                    if column == .secondary, context.isCancelled == false {
                        DispatchQueue.main.async {
                            self.resetSecondaryViewControllerIfNeeded()
                        }
                    }
                },
            )
        } else {
            if column == .primary {
                updateTabBar()
            }
        }
    }

    func splitViewControllerDidCollapse(_ svc: UISplitViewController) {
        // Update appearance of the Settings button on iOS 26 and later.
        // Update because appearance depends on whether the split view controller is expanded or collapsed.
        if
            let homeSplitViewController = svc as? HomeTabSplitViewController,
            let homeTabViewController = homeSplitViewController.homeTabViewController,
            homeTabViewController.isSettingsButtonAppearanceFixed == false
        {
            homeTabViewController.updateSettingsBarButtonItem()
        }

        // Tab bar is not always visible in a collapsed split view controller.
        if homeTabBarController?.selectedSplitViewController === svc {
            updateTabBar()
        }
    }

    func splitViewControllerDidExpand(_ svc: UISplitViewController) {
        // Update appearance of the Settings button on iOS 26 and later.
        // Update because appearance depends on whether the split view controller is expanded or collapsed.
        if
            let homeSplitViewController = svc as? HomeTabSplitViewController,
            let homeTabViewController = homeSplitViewController.homeTabViewController,
            homeTabViewController.isSettingsButtonAppearanceFixed == false
        {
            homeTabViewController.updateSettingsBarButtonItem()
        }

        // Tab bar is always visible in expanded split view controller.
        if homeTabBarController?.selectedSplitViewController === svc {
            updateTabBar()
        }
    }

    func splitViewController(_ svc: UISplitViewController, willChangeTo displayMode: UISplitViewController.DisplayMode) {
        guard homeTabBarController?.selectedSplitViewController === svc else { return }

        if let transitionCoordinator = svc.transitionCoordinator {
            transitionCoordinator.animate { _ in self.updateTabBar(displayMode: displayMode) }
        } else {
            updateTabBar(displayMode: displayMode)
        }
    }

    // MARK: UINavigationController

    func navigationController(
        _ navigationController: UINavigationController,
        willShow viewController: UIViewController,
        animated: Bool,
    ) {
        // iOS 26 and later tracks view changes in a collapsed split view controller
        // via `splitViewController(_:willShow:)` and `splitViewController(_:willHide:)`.
        // Please see the comment in `init` for more info.
        guard #unavailable(iOS 26), isCollapsed else { return }

        // Show hide navigation bar as user navigates between root view in the split view controller
        // and whatever is pushed on top of the root.
        if let transitionCoordinator = navigationController.transitionCoordinator {
            transitionCoordinator.animate(
                alongsideTransition: { _ in self.updateTabBar() },
                completion: { _ in self.updateTabBar() }, // re-check if a swipe is cancelled
            )
        } else {
            updateTabBar()
        }
    }

    func navigationController(
        _ navigationController: UINavigationController,
        didShow viewController: UIViewController,
        animated: Bool,
    ) {
        // iOS 26 and later tracks view changes in a collapsed split view controller
        // via `splitViewController(_:willShow:)` and `splitViewController(_:willHide:)`.
        // Please see the comment in `init` for more info.
        guard #unavailable(iOS 26), isCollapsed else { return }

        // User navigated back to root - reset secondary column to the placeholder.
        // See comment in `resetSecondaryViewController()` about why we do this.
        if viewController === navigationController.viewControllers.first {
            resetSecondaryViewControllerIfNeeded()
        }
    }
}

/**
 * UIKit on iOS 15-18 has this bug when UISplitViewController, when put into a UITabBarController,
 * will not receive proper size class traits and will forever stay in horizontal compact environment,
 * which means the split will not expand into two columns when it should.
 * The workaround is to wrap UISplitViewController into a simple UIViewController and pass that
 * to the tab bar controller.
 */
@available(iOS, deprecated: 26, message: "It is not necessary to wrap UISplitViewController on iOS 26 and newer.")
private class HomeTabSplitContainerViewController: UIViewController {

    fileprivate let splitVC: HomeTabSplitViewController

    init(splitViewController: HomeTabSplitViewController) {
        splitVC = splitViewController
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        addChild(splitVC)
        splitVC.view.frame = view.bounds
        splitVC.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(splitVC.view)
        splitVC.didMove(toParent: self)
    }
}

extension ConversationViewController {
    var homeTabBarController: HomeTabBarController? {
        return tabBarController as? HomeTabBarController
    }
}

private extension UINavigationController {
    /// - returns: First child or a grandchild that is an instance of a provided class.
    ///
    /// Method searches within immediate children, as well as within immediate children of child navigation controllers.
    func findViewController<T: UIViewController>(ofType type: T.Type) -> T? {
        for vc in viewControllers {
            // No recursion, go just one level deep.
            if
                let nc = vc as? UINavigationController,
                let result = nc.viewControllers.first(where: { $0 is T }) as? T
            {
                return result
            } else if let result = vc as? T {
                return result
            }
        }
        return nil
    }
}
