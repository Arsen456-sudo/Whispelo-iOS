//
// Copyright 2019 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import ContactsUI
import SignalServiceKit
import SignalUI

struct ProfileSheetSheetCoordinator {
    private let address: SignalServiceAddress
    private let groupViewHelper: GroupViewHelper?
    private let spoilerState: SpoilerRenderState
    private let memberLabel: MemberLabelForRendering?

    init(
        address: SignalServiceAddress,
        groupViewHelper: GroupViewHelper?,
        spoilerState: SpoilerRenderState,
        memberLabel: MemberLabelForRendering? = nil,
    ) {
        self.address = address
        self.groupViewHelper = groupViewHelper
        self.spoilerState = spoilerState
        self.memberLabel = memberLabel
    }

    /// Present a ``MemberActionSheet`` for other users, and present a
    /// ``ContactAboutSheet`` for the local user.
    func presentAppropriateSheet(from viewController: UIViewController) {
        let threadViewModel = MemberActionSheet.fetchThreadViewModel(address: address)
        let thread = threadViewModel.threadRecord

        if thread.isNoteToSelf, let contactThread = thread as? TSContactThread {
            ContactAboutSheet(thread: contactThread, spoilerState: spoilerState, memberLabel: memberLabel, groupViewHelper: groupViewHelper)
                .present(from: viewController)
            return
        }

        let sheet = MemberActionSheet(
            threadViewModel: threadViewModel,
            address: address,
            groupViewHelper: groupViewHelper,
            spoilerState: spoilerState,
            memberLabel: memberLabel,
        )
        if viewController.overrideUserInterfaceStyle == .dark {
            sheet.overrideUserInterfaceStyle = .dark
        }
        sheet.present(from: viewController)
    }
}

class MemberActionSheet: OWSTableViewController2 {
    private let usesPhotoCover = ExperimentalProfileDesign.isEnabled
    private lazy var cover = ProfilePhotoHeaderView()
    private var groupViewHelper: GroupViewHelper?

    var avatarView: ConversationAvatarView?
    var thread: TSThread { threadViewModel.threadRecord }
    var threadViewModel: ThreadViewModel
    let address: SignalServiceAddress
    let spoilerState: SpoilerRenderState
    let memberLabel: MemberLabelForRendering?

    fileprivate init(
        threadViewModel: ThreadViewModel,
        address: SignalServiceAddress,
        groupViewHelper: GroupViewHelper?,
        spoilerState: SpoilerRenderState,
        memberLabel: MemberLabelForRendering?,
    ) {
        self.threadViewModel = threadViewModel
        self.groupViewHelper = groupViewHelper
        self.address = address
        self.spoilerState = spoilerState
        self.memberLabel = memberLabel

        super.init()

        defaultSeparatorInsetLeading =
            OWSTableViewController2.cellHInnerMargin + 24 + OWSTableItem.iconSpacing

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(recipientUpdated(notification:)),
            name: .OWSContactsManagerSignalAccountsDidChange,
            object: nil,
        )
    }

    fileprivate static func fetchThreadViewModel(address: SignalServiceAddress) -> ThreadViewModel {
        // Avoid opening a write transaction if we can
        guard
            let threadViewModel: ThreadViewModel = SSKEnvironment.shared.databaseStorageRef.read(block: { transaction in
                guard
                    let thread = TSContactThread.getWithContactAddress(
                        address,
                        transaction: transaction,
                    ) else { return nil }
                return ThreadViewModel(
                    thread: thread,
                    forChatList: false,
                    transaction: transaction,
                )
            })
        else {
            return SSKEnvironment.shared.databaseStorageRef.write { transaction in
                let thread = TSContactThread.getOrCreateThread(
                    withContactAddress: address,
                    transaction: transaction,
                )
                return ThreadViewModel(
                    thread: thread,
                    forChatList: false,
                    transaction: transaction,
                )
            }
        }
        return threadViewModel
    }

    override var preferredNavigationBarStyle: OWSNavigationBarStyle {
        usesPhotoCover ? .blur : super.preferredNavigationBarStyle
    }

    override var navbarBackgroundColorOverride: UIColor? {
        usesPhotoCover ? nil : super.navbarBackgroundColorOverride
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if usesPhotoCover {
            cover.install(in: self) { [weak self] in self?.presentAvatarViewController() }
            NotificationCenter.default.addObserver(
                self, selector: #selector(photoVisibilityChanged(_:)),
                name: OWSContactsManager.skipContactAvatarBlurDidChange, object: nil,
            )
        }
        if navigationController?.viewControllers.first === self {
            navigationItem.leftBarButtonItem = .closeButton { [weak self] in self?.closeProfile() }
        }
        updateTableContents()
        if let id = HolidayBadge.accountID(for: thread) {
            Task { [weak self] in
                let old = DependenciesBridge.shared.db.read { WhispCloud.snapshot($0, id: id) }
                guard let fresh = try? await WhispCloud.perform("profile", contact: id),
                      fresh != old, let self, HolidayBadge.accountID(for: self.thread) == id else { return }
                self.updateTableContents()
            }
        }
    }

    @objc private func photoVisibilityChanged(_ notification: Notification) {
        guard let changed = notification.userInfo?[OWSContactsManager.skipContactAvatarBlurAddressKey] as? SignalServiceAddress,
              changed == address else { return }
        cover.updatePhoto(for: thread, force: true)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if usesPhotoCover { cover.layout(in: self) }
    }

    override func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if usesPhotoCover {
            cover.updateScroll(in: self)
        } else {
            super.scrollViewDidScroll(scrollView)
        }
    }

    override func contentSizeCategoryDidChange() {
        super.contentSizeCategoryDidChange()
        updateTableContents()
    }

    func updateTableContents(shouldReload: Bool = true) {
        setContents(tableContents(), shouldReload: shouldReload)
    }

    private weak var fromViewController: UIViewController?

    fileprivate func present(from viewController: UIViewController) {
        fromViewController = viewController
        if let navigation = viewController.navigationController, navigation.topViewController === viewController {
            hidesBottomBarWhenPushed = viewController.splitViewController?.isCollapsed != false
            navigation.pushViewController(self, animated: true)
        } else {
            viewController.presentFullScreen(OWSNavigationController(rootViewController: self), animated: true)
        }
    }

    private func closeProfile(completion: @escaping () -> Void = {}) {
        if let navigationController, navigationController.viewControllers.first !== self {
            guard navigationController.topViewController === self else { return }
            navigationController.popViewController(animated: true, completion: completion)
        } else {
            dismiss(animated: true, completion: completion)
        }
    }

    private func tableContents() -> OWSTableContents {
        let contents = OWSTableContents()

        let section = OWSTableSection()
        var options: ConversationHeaderBuilder.Options = [.message, .videoCall, .audioCall]
        if usesPhotoCover { options.insert(.usesPhotoCover) }
        let identity = ConversationHeaderBuilder.buildHeader(
            for: thread,
            sizeClass: .eighty,
            options: options,
            memberLabel: memberLabel,
            delegate: self,
        )
        if usesPhotoCover {
            cover.updatePhoto(for: thread)
            cover.setIdentity(identity, name: threadViewModel.name)
            view.setNeedsLayout()
            section.customHeaderHeight = 16
        } else {
            let topSpacerSection = OWSTableSection()
            topSpacerSection.customHeaderHeight = 12
            contents.add(topSpacerSection)
            section.headerViewEdgesRespectingLayoutMargins = []
            section.customHeaderView = identity
        }
        if WhispCloud.current?.isOwner == true, let id = HolidayBadge.accountID(for: thread) {
            section.add(HolidayBadge.idRow(id))
        }
        contents.add(section)

        // If the local user, show no options.
        guard !address.isLocalAddress else {
            return contents
        }

        // Nickname
        section.add(.item(
            icon: .buttonEdit,
            tintColor: .Signal.label,
            name: OWSLocalizedString(
                "NICKNAME_BUTTON_TITLE",
                comment: "Title for the table cell in conversation settings for presenting the profile nickname editor.",
            ),
            textColor: .Signal.label,
            actionBlock: { [weak self] in
                guard let self else { return }
                let db = DependenciesBridge.shared.db

                let nicknameEditor = db.read { tx in
                    NicknameEditorViewController.create(
                        for: self.address,
                        context: .init(
                            db: db,
                            nicknameManager: DependenciesBridge.shared.nicknameManager,
                        ),
                        tx: tx,
                    )
                }
                guard let nicknameEditor else { return }
                let navigationController = OWSNavigationController(rootViewController: nicknameEditor)
                self.presentFormSheet(navigationController, animated: true)
            },
        ))

        let isBlocked = threadViewModel.isBlocked
        if isBlocked {
            section.add(.item(
                icon: .chatSettingsBlock,
                tintColor: .Signal.label,
                name: OWSLocalizedString(
                    "BLOCK_LIST_UNBLOCK_BUTTON",
                    comment: "Button label for the 'unblock' button",
                ),
                textColor: .Signal.label,
                actionBlock: { [weak self] in
                    self?.didTapUnblockThread {}
                },
            ))
        } else {
            section.add(.item(
                icon: .chatSettingsBlock,
                tintColor: .Signal.label,
                name: OWSLocalizedString(
                    "BLOCK_LIST_BLOCK_BUTTON",
                    comment: "Button label for the 'block' button",
                ),
                textColor: .Signal.label,
                actionBlock: { [weak self] in
                    guard let self, let fromViewController = self.fromViewController else { return }
                    self.closeProfile {
                        BlockListUIUtils.showBlockAddressActionSheet(
                            self.address,
                            from: fromViewController,
                            completion: nil,
                        )
                    }
                },
            ))
        }

        if let groupViewHelper = self.groupViewHelper, groupViewHelper.isFullOrInvitedMember(address) {
            if groupViewHelper.canRemoveFromGroup(address: address) {
                section.add(.item(
                    icon: .groupMemberRemoveFromGroup,
                    tintColor: .Signal.label,
                    name: OWSLocalizedString(
                        "CONVERSATION_SETTINGS_REMOVE_FROM_GROUP_BUTTON",
                        comment: "Label for 'remove from group' button in conversation settings view.",
                    ),
                    textColor: .Signal.label,
                    actionBlock: { [weak self] in
                        guard let self else { return }
                        self.closeProfile {
                            self.groupViewHelper?.presentRemoveFromGroupActionSheet(address: self.address)
                        }
                    },
                ))
            }
            if groupViewHelper.memberActionSheetCanMakeGroupAdmin(address: address), !isBlocked {
                section.add(.item(
                    icon: .groupMemberMakeGroupAdmin,
                    tintColor: .Signal.label,
                    name: OWSLocalizedString(
                        "CONVERSATION_SETTINGS_MAKE_GROUP_ADMIN_BUTTON",
                        comment: "Label for 'make group admin' button in conversation settings view.",
                    ),
                    textColor: .Signal.label,
                    actionBlock: { [weak self] in
                        guard let self else { return }
                        self.closeProfile {
                            self.groupViewHelper?.memberActionSheetMakeGroupAdminWasSelected(address: self.address)
                        }
                    },
                ))
            }
            if groupViewHelper.memberActionSheetCanRevokeGroupAdmin(address: address) {
                section.add(.item(
                    icon: .groupMemberRevokeGroupAdmin,
                    tintColor: .Signal.label,
                    name: OWSLocalizedString(
                        "CONVERSATION_SETTINGS_REVOKE_GROUP_ADMIN_BUTTON",
                        comment: "Label for 'revoke group admin' button in conversation settings view.",
                    ),
                    textColor: .Signal.label,
                    actionBlock: { [weak self] in
                        guard let self else { return }
                        self.closeProfile {
                            self.groupViewHelper?.memberActionSheetRevokeGroupAdminWasSelected(
                                address: self.address,
                                hasMemberLabel: self.memberLabel != nil,
                            )
                        }
                    },
                ))
            }
        }

        if !isBlocked {
            section.add(.item(
                icon: .groupMemberAddToGroup,
                tintColor: .Signal.label,
                name: OWSLocalizedString(
                    "ADD_TO_GROUP",
                    comment: "Label for button or row which allows users to add to another group.",
                ),
                textColor: .Signal.label,
                actionBlock: { [weak self] in
                    guard let self, let fromViewController = self.fromViewController else { return }
                    self.closeProfile {
                        AddToGroupViewController.presentForUser(self.address, from: fromViewController)
                    }
                },
            ))
        }

        let isSystemContact = SSKEnvironment.shared.databaseStorageRef.read { tx in
            return SSKEnvironment.shared.contactManagerRef.fetchSignalAccount(for: address, transaction: tx) != nil
        }
        if !isBlocked, isSystemContact {
            section.add(.item(
                icon: .contactInfoUserInContacts,
                tintColor: .Signal.label,
                name: OWSLocalizedString(
                    "CONVERSATION_SETTINGS_VIEW_IS_SYSTEM_CONTACT",
                    comment: "Indicates that user is in the system contacts list.",
                ),
                textColor: .Signal.label,
                actionBlock: { [weak self] in
                    guard let self else { return }
                    self.viewSystemContactDetails(contactAddress: self.address)
                },
            ))
        } else if !isBlocked, address.phoneNumber != nil {
            section.add(.item(
                icon: .contactInfoAddToContacts,
                tintColor: .Signal.label,
                name: OWSLocalizedString(
                    "CONVERSATION_SETTINGS_ADD_TO_SYSTEM_CONTACTS",
                    comment: "button in conversation settings view.",
                ),
                textColor: .Signal.label,
                actionBlock: { [weak self] in
                    guard let self else { return }
                    self.showAddToSystemContactsActionSheet(contactAddress: self.address)
                },
            ))
        }

        if !isBlocked {
            section.add(.item(
                icon: .contactInfoSafetyNumber,
                tintColor: .Signal.label,
                name: OWSLocalizedString(
                    "VERIFY_PRIVACY",
                    comment: "Label for button or row which allows users to verify the safety number of another user.",
                ),
                textColor: .Signal.label,
                actionBlock: { [weak self] in
                    guard let self, let fromViewController = self.fromViewController else { return }
                    self.closeProfile {
                        FingerprintViewController.present(for: self.address.aci, from: fromViewController)
                    }
                },
            ))
        }

        return contents
    }

    private func viewSystemContactDetails(contactAddress: SignalServiceAddress) {
        guard let viewController = fromViewController else { return }
        let contactsViewHelper = SUIEnvironment.shared.contactsViewHelperRef

        closeProfile {
            contactsViewHelper.presentSystemContactsFlow(
                CreateOrEditContactFlow(address: contactAddress, editImmediately: false),
                from: viewController,
            )
        }
    }

    private func showAddToSystemContactsActionSheet(contactAddress: SignalServiceAddress) {
        guard let viewController = fromViewController else { return }
        let contactsViewHelper = SUIEnvironment.shared.contactsViewHelperRef

        closeProfile {
            let actionSheet = ActionSheetController()
            let createNewTitle = OWSLocalizedString(
                "CONVERSATION_SETTINGS_NEW_CONTACT",
                comment: "Label for 'new contact' button in conversation settings view.",
            )
            actionSheet.addAction(ActionSheetAction(
                title: createNewTitle,
                style: .default,
                handler: { _ in
                    contactsViewHelper.presentSystemContactsFlow(
                        CreateOrEditContactFlow(address: contactAddress),
                        from: viewController,
                    )
                },
            ))

            let addToExistingTitle = OWSLocalizedString(
                "CONVERSATION_SETTINGS_ADD_TO_EXISTING_CONTACT",
                comment: "Label for 'new contact' button in conversation settings view.",
            )
            actionSheet.addAction(ActionSheetAction(
                title: addToExistingTitle,
                style: .default,
                handler: { _ in
                    contactsViewHelper.presentSystemContactsFlow(
                        AddToExistingContactFlow(address: contactAddress),
                        from: viewController,
                    )
                },
            ))
            actionSheet.addAction(OWSActionSheets.cancelAction)

            viewController.presentActionSheet(actionSheet)
        }
    }

    @objc
    private func recipientUpdated(notification: NSNotification) {
        guard self.isViewLoaded else { return }
        AssertIsOnMainThread()
        updateTableContents()
    }
}

extension MemberActionSheet: ConversationHeaderDelegate {
    var tableViewController: OWSTableViewController2 { self }

    var isGroupV1Thread: Bool { groupViewHelper?.isGroupV1Thread == true }

    func presentStoryViewController() {
        closeProfile {
            let vc = StoryPageViewController(context: self.thread.storyContext, spoilerState: self.spoilerState)
            self.fromViewController?.present(vc, animated: true)
        }
    }

    func presentAvatarViewController() {
        guard (usesPhotoCover ? cover.photoView.image : avatarView?.primaryImage) != nil else { return }
        guard
            let vc = SSKEnvironment.shared.databaseStorageRef.read(block: { readTx in
                AvatarViewController(address: self.address, renderLocalUserAsNoteToSelf: false, readTx: readTx)
            }) else { return }
        present(vc, animated: true)
    }

    func didTapBadge() {
        guard avatarView != nil else { return }
        let (profile, shortName) = SSKEnvironment.shared.databaseStorageRef.read { transaction in
            return (
                SSKEnvironment.shared.profileManagerRef.userProfile(for: address, tx: transaction),
                SSKEnvironment.shared.contactManagerRef.displayName(for: address, tx: transaction).resolvedValue(useShortNameIfAvailable: true),
            )
        }
        guard let primaryBadge = profile?.primaryBadge?.badge else { return }
        let owner: BadgeDetailsSheet.Owner
        if address.isLocalAddress {
            owner = .local(shortName: shortName)
        } else {
            owner = .remote(shortName: shortName)
        }
        let badgeSheet = BadgeDetailsSheet(focusedBadge: primaryBadge, owner: owner)
        present(badgeSheet, animated: true, completion: nil)
    }

    func tappedConversationSearch() {}
    func didTapUnblockThread(completion: @escaping () -> Void) {
        guard let fromViewController else { return }
        closeProfile {
            BlockListUIUtils.showUnblockAddressActionSheet(
                self.address,
                from: fromViewController,
            ) { _ in
                completion()
            }
        }
    }

    func performHeaderAction(_ action: @escaping () -> Void) {
        // The unblock flow already closes the profile. Other actions must wait
        // until the navigation stack is ready to open the destination.
        if threadViewModel.isBlocked {
            action()
        } else {
            closeProfile { [self] in
                withExtendedLifetime(self) { action() }
            }
        }
    }

    func didTapAddGroupDescription() {}
    var canEditConversationAttributes: Bool { false }
    var groupDescriptionDelegate: GroupDescriptionViewControllerDelegate? { nil }

    var canTapThreadName: Bool { true }

    func didTapThreadName() {
        guard let contactThread = self.thread as? TSContactThread else {
            owsFailDebug("How is member sheet not showing a contact?")
            return
        }
        let sheet = ContactAboutSheet(thread: contactThread, spoilerState: spoilerState)
        closeProfile {
            guard let fromViewController = self.fromViewController else { return }
            sheet.present(from: fromViewController)
        }
    }

    func didTapMemberLabel() {
        guard
            let presenter = self.fromViewController as? MemberLabelViewControllerPresenter,
            let groupViewHelper,
            let groupThread = groupViewHelper.thread as? TSGroupThread,
            let groupModel = groupThread.groupModel as? TSGroupModelV2,
            let memberLabelCoordinator = groupViewHelper.memberLabelCoordinator
        else {
            return
        }

        let localUserHasMemberLabel = groupModel.groupMembership.localUserMemberLabel != nil
        closeProfile {
            memberLabelCoordinator.presenter = presenter
            memberLabelCoordinator.presentWithEducationSheet(
                localUserHasMemberLabel: localUserHasMemberLabel,
                canEditMemberLabel: groupViewHelper.canEditMemberLabels,
            )
        }
    }
}

extension MemberActionSheet: AvatarViewPresentationContextProvider {
    var conversationAvatarView: ConversationAvatarView? { avatarView }
}
