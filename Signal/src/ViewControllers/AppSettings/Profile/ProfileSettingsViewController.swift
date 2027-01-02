//
// Copyright 2021 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import CryptoKit
import PhotosUI
import LibSignalClient
import SignalServiceKit
import SignalUI

private protocol Changeable<Value> {
    associatedtype Value: Equatable

    var oldValue: Value { get }
    var newValue: Value? { get }
}

extension Changeable {
    var currentValue: Value { newValue ?? oldValue }
    var hasUnsavedChanges: Bool { currentValue != oldValue }
}

private struct ChangeableValue<Value: Equatable>: Changeable {
    var oldValue: Value
    var changedValue: OptionalChange<Value>
    var newValue: Value? {
        switch changedValue {
        case .setTo(let newValue):
            return newValue
        case .noChange:
            return nil
        }
    }
}

private struct ChangeableRequiredName: Changeable {
    var oldValue: String?
    var changedValue: OptionalChange<OWSUserProfile.NameComponent>
    var newValue: String?? {
        switch changedValue {
        case .setTo(let newValue):
            return newValue.stringValue.rawValue
        case .noChange:
            return nil
        }
    }
}

private struct ChangeableOptionalName: Changeable {
    var oldValue: String?
    var changedValue: OptionalChange<OWSUserProfile.NameComponent?>
    var newValue: String?? {
        switch changedValue {
        case .setTo(let newValue):
            return newValue?.stringValue.rawValue
        case .noChange:
            return nil
        }
    }
}

class ProfileSettingsViewController: OWSTableViewController2 {

    private let context: ViewControllerContext = .shared

    private var hasUnsavedChanges: Bool { profileValues?.hasUnsavedChanges ?? false }
    private let isStandalone: Bool
    private var phoneNumber: String?
    private var refreshAfterEditing = false

    @objc private func editProfile() {
        guard let usernameChangeDelegate, let usernameLinkScanDelegate,
              let navigationController, navigationController.topViewController === self else { return }
        let editor = ProfileSettingsViewController(
            usernameChangeDelegate: usernameChangeDelegate,
            usernameLinkScanDelegate: usernameLinkScanDelegate,
        )
        refreshAfterEditing = true
        navigationController.pushViewController(editor, animated: true)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        Task { _ = try? await WhispCloud.perform() }
        if showingStories && !refreshAfterEditing { updateTableContents() }
        if refreshAfterEditing {
            refreshAfterEditing = false
            loadProfile()
        }
    }
    private let usesPhotoCover: Bool
    private lazy var profileCover = ProfilePhotoHeaderView()
    private var pickingCover = false
    private var holidayBadges: [HolidayBadge] = []

    @objc private func refreshHolidayBadge(_ notification: Notification) {
        holidayBadges = DependenciesBridge.shared.db.read { tx in
            HolidayBadge.allCases.filter { $0.received(in: tx) != nil }
        }
        updateTableContents()
    }

    private func showHolidayBadge(_ badge: HolidayBadge) {
        badge.inspect(from: self, owned: true)
    }
    private var didLoadProfileCover = false
    private var coverAvatarData: Data?
    private var coverBackdropData: Data?
    private static let coverStore = KeyValueStore(collection: "LocalProfileCover")
    private static let coverPhotoKey = "photo"
    private static let coverBackdropKey = "backdrop"
    private static let coverAvatarDigestKey = "avatarDigest"

    private struct ProfileValues {
        var givenName: ChangeableRequiredName
        var familyName: ChangeableOptionalName
        var bio: ChangeableValue<String?>
        var bioEmoji: ChangeableValue<String?>
        var avatarData: ChangeableValue<Data?>
        var coverPhotoData: ChangeableValue<Data?>
        var coverBackdropData: ChangeableValue<Data?>
        var visibleBadgeIds: ChangeableValue<[String]>

        var hasUnsavedChanges: Bool {
            givenName.hasUnsavedChanges
                || familyName.hasUnsavedChanges
                || bio.hasUnsavedChanges
                || bioEmoji.hasUnsavedChanges
                || avatarData.hasUnsavedChanges
                || coverPhotoData.hasUnsavedChanges
                || coverBackdropData.hasUnsavedChanges
                || visibleBadgeIds.hasUnsavedChanges
        }
    }

    private var profileValues: ProfileValues!
    private var localUsernameState: Usernames.LocalUsernameState?
    private var allBadges: [OWSUserProfileBadgeInfo] = []
    private var displayBadgesOnProfile: Bool = false

    private var shouldShowUsernameLinkTooltip: Bool = false
    private var currentUsernameLinkTooltip: UsernameLinkTooltipView?

    private weak var usernameChangeDelegate: UsernameChangeDelegate?
    private weak var usernameLinkScanDelegate: UsernameLinkScanDelegate?

    init(
        usernameChangeDelegate: UsernameChangeDelegate,
        usernameLinkScanDelegate: UsernameLinkScanDelegate,
        isStandalone: Bool = false,
    ) {
        self.usernameChangeDelegate = usernameChangeDelegate
        self.usernameLinkScanDelegate = usernameLinkScanDelegate
        self.isStandalone = isStandalone
        self.usesPhotoCover = ExperimentalProfileDesign.isEnabled

        super.init()
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        owsAssertDebug(navigationController != nil)

        title = OWSLocalizedString("PROFILE_VIEW_TITLE", comment: "Title for the profile view.")
        if isStandalone, navigationController?.viewControllers.first === self {
            navigationItem.leftBarButtonItem = .cancelButton { [weak self] in
                self?.leaveViewCheckingForUnsavedChanges()
            }
        }
        if usesPhotoCover {
            profileCover.install(in: self) { [weak self] in self?.presentAvatarSettingsView() }
            if isStandalone {
                overrideCellBackgroundColor = UIColor.Signal.secondaryGroupedBackground.withAlphaComponent(1)
                profileCover.tracksIdentityRows = true
            }
        }

        defaultSeparatorInsetLeading = Self.cellHInnerMargin + 24 + OWSTableItem.iconSpacing

        if isStandalone {
            let pencil = UIBarButtonItem(image: UIImage(systemName: "pencil"), style: .plain, target: self, action: #selector(editProfile))
            pencil.accessibilityLabel = CommonStrings.editButton
            navigationItem.rightBarButtonItem = pencil
            NotificationCenter.default.addObserver(self, selector: #selector(refreshHolidayBadge(_:)), name: HolidayBadge.changed, object: nil)
        }
        loadProfile()
    }

    private func loadProfile() {
        let databaseStorage = SSKEnvironment.shared.databaseStorageRef
        let profileManager = SSKEnvironment.shared.profileManagerRef
        let localProfile: OWSUserProfile
        (localProfile, displayBadgesOnProfile) = databaseStorage.read { tx in (
            profileManager.localUserProfile(tx: tx)!,
            DependenciesBridge.shared.donationSubscriptionManager.displayBadgesOnProfile(tx: tx),
        ) }

        allBadges = localProfile.badges
        let visibleBadgeIds = localProfile.visibleBadges.map { $0.badgeId }
        let avatarData = localProfile.loadAvatarData()
        let (coverPhotoData, coverBackdropData) = avatarData.map { data in
            databaseStorage.read { tx -> (Data?, Data?) in
                let digest = Data(SHA256.hash(data: data))
                guard Self.coverStore.getData(Self.coverAvatarDigestKey, transaction: tx) == digest else { return (nil, nil) }
                return (
                    Self.coverStore.getData(Self.coverPhotoKey, transaction: tx),
                    Self.coverStore.getData(Self.coverBackdropKey, transaction: tx),
                )
            }
        } ?? (nil, nil)
        profileValues = ProfileValues(
            givenName: .init(oldValue: localProfile.filteredGivenName, changedValue: .noChange),
            familyName: .init(oldValue: localProfile.filteredFamilyName, changedValue: .noChange),
            bio: .init(oldValue: localProfile.bio, changedValue: .noChange),
            bioEmoji: .init(oldValue: localProfile.bioEmoji, changedValue: .noChange),
            avatarData: .init(oldValue: avatarData, changedValue: .noChange),
            coverPhotoData: .init(oldValue: coverPhotoData, changedValue: .noChange),
            coverBackdropData: .init(oldValue: coverBackdropData, changedValue: .noChange),
            visibleBadgeIds: .init(oldValue: visibleBadgeIds, changedValue: .noChange),
        )

        SSKEnvironment.shared.databaseStorageRef.read { tx -> Void in
            localUsernameState = context.localUsernameManager
                .usernameState(tx: tx)
            shouldShowUsernameLinkTooltip = context.usernameEducationManager
                .shouldShowUsernameLinkTooltip(tx: tx)
        }

        if isStandalone {
            holidayBadges = DependenciesBridge.shared.db.read { tx in
                phoneNumber = DependenciesBridge.shared.tsAccountManager.localIdentifiers(tx: tx)?.phoneNumber
                return HolidayBadge.allCases.filter { $0.received(in: tx) != nil }
            }
        }
        updateTableContents()
    }

    override var preferredNavigationBarStyle: OWSNavigationBarStyle { usesPhotoCover ? .blur : super.preferredNavigationBarStyle }

    override var navbarBackgroundColorOverride: UIColor? {
        usesPhotoCover ? nil : super.navbarBackgroundColorOverride
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if usesPhotoCover { profileCover.layout(in: self) }
    }

    override func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if usesPhotoCover {
            profileCover.updateScroll(in: self)
        } else {
            super.scrollViewDidScroll(scrollView)
        }
    }

    private var fullName: String? {
        let givenName = profileValues.givenName.currentValue
        let familyName = profileValues.familyName.currentValue
        guard givenName != nil || familyName != nil else {
            return nil
        }
        var nameComponents = PersonNameComponents()
        nameComponents.givenName = givenName
        nameComponents.familyName = familyName
        return OWSFormat.formatNameComponents(nameComponents)
    }

    func updateTableContents() {
        hideUsernameLinkTooltip(permanently: false, animated: false)

        let contents = OWSTableContents()

        if isStandalone {
            if usesPhotoCover {
                updateProfileCover()
            } else {
                let section = OWSTableSection()
                section.hasBackground = false
                section.add(OWSTableItem(customCellBlock: { [weak self] in
                    self?.avatarCell() ?? UITableViewCell()
                }, actionBlock: nil))
                section.add(OWSTableItem(customCellBlock: { [weak self] in
                    let cell = UITableViewCell()
                    guard let self else { return cell }
                    cell.selectionStyle = .none
                    cell.backgroundColor = .clear
                    let overview = self.makeOverview(badgeImage: nil)
                    cell.contentView.addSubview(overview)
                    overview.autoPinEdgesToSuperviewEdges()
                    return cell
                }, actionBlock: nil))
                contents.add(section)
            }
            addProfileDetails(to: contents)
            self.contents = contents
            return
        }

        let mainSection = OWSTableSection()
        if usesPhotoCover {
            updateProfileCover()
            mainSection.customHeaderHeight = 16
        } else {
            let avatarSection = OWSTableSection()
            avatarSection.add(OWSTableItem(customCellBlock: { [weak self] in
                self?.avatarCell() ?? UITableViewCell()
            }, actionBlock: nil))
            avatarSection.add(OWSTableItem(customCellBlock: { [weak self] in
                self?.createChangeAvatarCell() ?? UITableViewCell()
            }, actionBlock: nil))
            avatarSection.hasBackground = false
            contents.add(avatarSection)
        }

        if let accountID = DependenciesBridge.shared.db.read(block: { HolidayBadge.localAccountID($0) }) {
            mainSection.add(HolidayBadge.idRow(accountID))
        }
        mainSection.footerTitle = OWSLocalizedString(
            "PROFILE_VIEW_PROFILE_DESCRIPTION",
            comment: "Description of the user profile.",
        )
        mainSection.add(.disclosureItem(
            icon: .profileName,
            withText: (usesPhotoCover ? nil : fullName) ?? OWSLocalizedString(
                "PROFILE_SETTINGS_NAME_PLACEHOLDER",
                comment: "Placeholder when the user doesn't have a 'name' defined for profile settings screen.",
            ),
            actionBlock: { [weak self] in
                guard let self else { return }
                let vc = ProfileNameViewController(
                    givenName: self.profileValues.givenName.currentValue,
                    familyName: self.profileValues.familyName.currentValue,
                    profileDelegate: self,
                )
                self.presentFormSheet(OWSNavigationController(rootViewController: vc), animated: true)
            },
        ))

        mainSection.add(.disclosureItem(
            icon: .profileAbout,
            withText: OWSUserProfile.bioForDisplay(
                bio: profileValues.bio.currentValue,
                bioEmoji: profileValues.bioEmoji.currentValue,
            ) ?? OWSLocalizedString(
                "PROFILE_SETTINGS_BIO_PLACEHOLDER",
                comment: "Placeholder when the user doesn't have an 'about' for profile settings screen.",
            ),
            actionBlock: { [weak self] in
                guard let self else { return }
                let vc = ProfileBioViewController(
                    bio: self.profileValues.bio.currentValue,
                    bioEmoji: self.profileValues.bioEmoji.currentValue,
                    profileDelegate: self,
                )
                self.presentFormSheet(OWSNavigationController(rootViewController: vc), animated: true)
            },
        ))
        if !allBadges.isEmpty {
            mainSection.add(.disclosureItem(
                icon: .profileBadges,
                withText: OWSLocalizedString(
                    "BADGE_CONFIGURATION_TITLE",
                    comment: "The title for the badge configuration page",
                ),
                actionBlock: { [weak self] in
                    guard let self else { return }

                    let avatarImage = SSKEnvironment.shared.databaseStorageRef.read { self.avatarImage(transaction: $0) }

                    let vc = BadgeConfigurationViewController(
                        availableBadges: self.allBadges,
                        shouldDisplayOnProfile: self.displayBadgesOnProfile,
                        avatarImage: avatarImage,
                        delegate: self,
                    )
                    self.presentFormSheet(OWSNavigationController(rootViewController: vc), animated: true)
                },
            ))
        }
        contents.add(mainSection)

        if let localUsernameState {
            let usernameSection = OWSTableSection()

            switch localUsernameState {
            case .unset:
                usernameSection.footerTitle = OWSLocalizedString(
                    "PROFILE_VIEW_USERNAME_UNSET_DESCRIPTION",
                    comment: "Footer below the usernames section of the profile settings when a username has not been set.",
                )
            case .available, .linkCorrupted, .usernameAndLinkCorrupted:
                usernameSection.footerTitle = OWSLocalizedString(
                    "PROFILE_VIEW_USERNAME_DESCRIPTION",
                    comment: "Footer below the usernames section of the profile settings explaining username visibility.",
                )
            }

            appendUsernameRows(localUsernameState, to: usernameSection)
            contents.add(usernameSection)
        }

        self.contents = contents
    }

    func presentAvatarSettingsView() {
        guard presentedViewController == nil, viewIfLoaded?.window != nil else { return }
        let currentAvatarImage: UIImage? = {
            guard let avatarData = (usesPhotoCover ? profileValues.coverPhotoData.currentValue : nil)
                ?? profileValues.avatarData.currentValue else { return nil }
            return UIImage(data: avatarData)
        }()

        let vc = AvatarSettingsViewController(
            context: .profile,
            currentAvatarImage: currentAvatarImage,
            preservesPhotoAspectRatio: usesPhotoCover,
            onCropSaved: { [weak self] image, surroundings in
                self?.saveCover(image, surroundings: surroundings)
            },
        ) { [weak self] newAvatarImage in
            guard let self else { return }
            if self.usesPhotoCover {
                self.saveCover(newAvatarImage, surroundings: nil)
            } else {
                self.setAvatarImage(newAvatarImage)
            }
        }
        presentFormSheet(OWSNavigationController(rootViewController: vc), animated: true)
    }

    // MARK: - Username

    /// A table item for if there is no username set.
    private func usernameUnsetTableItem() -> OWSTableItem {
        return OWSTableItem(
            customCellBlock: {
                return OWSTableItem.buildCell(
                    icon: .profileUsername,
                    itemName: OWSLocalizedString(
                        "PROFILE_SETTINGS_USERNAME_PLACEHOLDER",
                        comment: "A placeholder value shown in the profile settings screen on a tappable item leading to a username selection flow, for when the user doesn't have a username.",
                    ),
                    accessoryType: .disclosureIndicator,
                )
            },
            actionBlock: { [weak self] in
                guard let self else { return }
                self.presentUsernameSelection(
                    currentUsername: nil,
                    isAttemptingRecovery: false,
                )
            },
        )
    }

    /// A table item for an available username.
    private func usernameAvailableTableItem(username: String) -> OWSTableItem {
        let editUsernameAction = UIAction(
            title: OWSLocalizedString(
                "PROFILE_SETTINGS_USERNAME_EDIT_USERNAME_ACTION",
                comment: "Title for a menu action allowing users to edit their existing username.",
            ),
            image: Theme.iconImage(.contextMenuEdit),
            handler: { [weak self] _ in
                self?.presentUsernameSelection(
                    currentUsername: try? LibSignalClient.Username(username),
                    isAttemptingRecovery: false,
                )
            },
        )

        let deleteUsernameAction = UIAction(
            title: CommonStrings.deleteButton,
            image: Theme.iconImage(.contextMenuDelete),
            attributes: .destructive,
            handler: { [weak self] _ in
                self?.offerToDeleteUsername(currentUsername: username)
            },
        )

        return OWSTableItem(
            customCellBlock: {
                let cell = OWSTableItem.buildCell(
                    icon: .profileUsername,
                    itemName: username,
                    accessoryType: .disclosureIndicator,
                )

                /// We want a context menu to present when the user taps this
                /// cell. To that end, we'll lay a context menu button over the
                /// entire cell, which will intercept taps.
                let contextMenuButton = ContextMenuButton(actions: [
                    editUsernameAction,
                    deleteUsernameAction,
                ])
                contextMenuButton.accessibilityLabel = username

                /// We're intentionally not using `cell.contentView` here,
                /// because we don't want the button inset.
                cell.addSubview(contextMenuButton)
                contextMenuButton.autoPinEdgesToSuperviewEdges()

                return cell
            },
        )
    }

    /// A table item for an available username and username link.
    private func usernameLinkAvailableTableItem(
        username: String,
        usernameLink: Usernames.UsernameLink,
    ) -> OWSTableItem {
        return OWSTableItem(
            customCellBlock: {
                return OWSTableItem.buildCell(
                    icon: .qrCodeLight,
                    itemName: OWSLocalizedString(
                        "PROFILE_SETTINGS_USERNAME_LINK_CELL_TITLE",
                        comment: "Title for a table cell that lets the user manage their username link and QR code.",
                    ),
                    accessoryType: .disclosureIndicator,
                )
            },
            willDisplayBlock: { [weak self] cell in
                guard let self else { return }

                if self.shouldShowUsernameLinkTooltip {
                    self.currentUsernameLinkTooltip = UsernameLinkTooltipView(
                        fromView: self.view,
                        referenceView: cell,
                        hInsetFromReferenceView: cell.contentView.bounds.x + 16,
                        onDismiss: { [weak self] in
                            self?.hideUsernameLinkTooltip(
                                permanently: true,
                                animated: true,
                            )
                        },
                    )
                } else {
                    self.hideUsernameLinkTooltip(
                        permanently: false,
                        animated: true,
                    )
                }
            },
            actionBlock: { [weak self] in
                self?.presentUsernameLink(
                    username: username,
                    usernameLink: usernameLink,
                )
            },
        )
    }

    /// A table item for if the username is corrupted.
    private func usernameCorruptedTableItem() -> OWSTableItem {
        return OWSTableItem(
            customCellBlock: { [weak self] in
                return OWSTableItem.buildCell(
                    icon: .profileUsername,
                    itemName: OWSLocalizedString(
                        "PROFILE_SETTINGS_USERNAME_PLACEHOLDER",
                        comment: "A placeholder value shown in the profile settings screen on a tappable item leading to a username selection flow, for when the user doesn't have a username.",
                    ),
                    accessoryType: .disclosureIndicator,
                    accessoryContentView: self?.buildUsernameErrorIconView(),
                )
            },
            actionBlock: { [weak self] in
                self?.presentUsernameCorruptedResolution()
            },
        )
    }

    private func usernameLinkCorruptedTableItem() -> OWSTableItem {
        return OWSTableItem(
            customCellBlock: { [weak self] in
                return OWSTableItem.buildCell(
                    icon: .qrCodeLight,
                    itemName: OWSLocalizedString(
                        "PROFILE_SETTINGS_USERNAME_LINK_CELL_TITLE",
                        comment: "Title for a table cell that lets the user manage their username link and QR code.",
                    ),
                    accessoryType: .disclosureIndicator,
                    accessoryContentView: self?.buildUsernameErrorIconView(),
                )
            },
            actionBlock: { [weak self] in
                self?.presentUsernameLinkCorruptedResolution()
            },
        )
    }

    private func buildUsernameErrorIconView() -> UIView {
        let imageView = UIImageView.withTemplateImageName(
            "error-circle",
            tintColor: .Signal.red,
        )

        imageView.autoPinToSquareAspectRatio()

        return imageView
    }

    // MARK: Username actions

    func presentUsernameCorruptedResolution() {
        guard let localUsernameState else {
            return
        }

        switch localUsernameState {
        case .usernameAndLinkCorrupted:
            break
        case .unset, .available, .linkCorrupted:
            owsFailDebug("Attempted to present username corrupted resolution, but username is not corrupted!")
            return
        }

        let actionSheet = ActionSheetController(message: OWSLocalizedString(
            "PROFILE_SETTINGS_USERNAME_CORRUPTED_RESOLUTION_CONFIRMATION_ALERT_MESSAGE",
            comment: "A message explaining that something is wrong with the username, on a sheet allowing the user to resolve the issue.",
        ))

        actionSheet.addAction(ActionSheetAction(
            title: OWSLocalizedString(
                "PROFILE_SETTINGS_USERNAME_CORRUPTED_RESOLUTION_FIX_ACTION_TITLE",
                comment: "Title for an action sheet button allowing users to fix their username when their current one is corrupted.",
            ),
            handler: { [weak self] _ in
                self?.presentUsernameSelection(
                    currentUsername: nil,
                    isAttemptingRecovery: true,
                )
            },
        ))

        actionSheet.addAction(ActionSheetAction(
            title: OWSLocalizedString(
                "PROFILE_SETTINGS_USERNAME_CORRUPTED_RESOLUTION_DELETE_USERNAME_ACTION_TITLE",
                comment: "Title for an action sheet button allowing users to delete their corrupted username.",
            ),
            style: .destructive,
            handler: { [weak self] _ in
                self?.deleteUsernameBehindModalActivityIndicator()
            },
        ))

        actionSheet.addAction(OWSActionSheets.cancelAction)

        OWSActionSheets.showActionSheet(actionSheet, fromViewController: self)
    }

    func presentUsernameLinkCorruptedResolution() {
        guard let localUsernameState else {
            return
        }

        switch localUsernameState {
        case let .linkCorrupted(username):
            presentUsernameLink(username: username, usernameLink: nil)
        case .unset, .available, .usernameAndLinkCorrupted:
            owsFailDebug("Attempted to present username link corrupted resolution, but username link is not corrupted!")
        }
    }

    private func presentUsernameSelection(
        currentUsername: LibSignalClient.Username?,
        isAttemptingRecovery: Bool,
    ) {
        let usernameSelectionCoordinator = UsernameSelectionCoordinator(
            currentUsername: currentUsername,
            isAttemptingRecovery: isAttemptingRecovery,
            usernameChangeDelegate: self,
            context: .init(
                databaseStorage: SSKEnvironment.shared.databaseStorageRef,
                networkManager: SSKEnvironment.shared.networkManagerRef,
                storageServiceManager: SSKEnvironment.shared.storageServiceManagerRef,
                usernameEducationManager: context.usernameEducationManager,
                localUsernameManager: context.localUsernameManager,
            ),
        )

        usernameSelectionCoordinator.present(fromViewController: self)
    }

    private func offerToDeleteUsername(currentUsername: String) {
        OWSActionSheets.showConfirmationAlert(
            message: String.nonPluralLocalizedStringWithFormat(
                OWSLocalizedString(
                    "PROFILE_SETTINGS_USERNAME_DELETION_CONFIRMATION_ALERT_MESSAGE_FORMAT",
                    comment: "A message asking the user if they are sure they want to remove their username and explaining what will happen. Embeds {{ the user's current username }}.",
                ),
                currentUsername,
            ),
            proceedTitle: OWSLocalizedString(
                "PROFILE_SETTINGS_USERNAME_DELETION_USERNAME_ACTION_TITLE",
                comment: "The title of an action sheet button that will delete a user's username.",
            ),
            proceedStyle: .destructive,
        ) { [weak self] _ in
            guard let self else { return }

            self.deleteUsernameBehindModalActivityIndicator()
        }
    }

    private func deleteUsernameBehindModalActivityIndicator() {
        ModalActivityIndicatorViewController.present(
            fromViewController: self,
            title: CommonStrings.updatingModal,
            canCancel: false,
            asyncBlock: { modal in
                let result = await Result(catching: {
                    try await self.context.localUsernameManager.deleteUsername()
                })

                let newState = self.context.db.read { tx in
                    return self.context.localUsernameManager.usernameState(tx: tx)
                }

                // State may have changed with either success or failure.
                self.usernameStateDidChange(newState: newState)

                switch result {
                case .success:
                    modal.dismiss()
                case .failure(let error):
                    modal.dismiss {
                        OWSActionSheets.showErrorAlert(
                            message: Usernames.localizedDescription(forError: error),
                        )
                    }
                }
            },
        )
    }

    private func presentUsernameLink(
        username: String,
        usernameLink: Usernames.UsernameLink?,
    ) {
        presentFormSheet(
            OWSNavigationController(
                rootViewController: UsernameLinkQRCodeContentController(
                    db: DependenciesBridge.shared.db,
                    localUsernameManager: DependenciesBridge.shared.localUsernameManager,
                    username: username,
                    usernameLink: usernameLink,
                    changeDelegate: self,
                    scanDelegate: self,
                ),
            ),
            animated: true,
        ) {
            self.hideUsernameLinkTooltip(permanently: true, animated: false)
        }
    }

    private func hideUsernameLinkTooltip(
        permanently: Bool,
        animated: Bool,
    ) {
        if let currentUsernameLinkTooltip {
            if animated {
                currentUsernameLinkTooltip.dismissWithAnimation()
            } else {
                currentUsernameLinkTooltip.removeFromSuperview()
            }
            self.currentUsernameLinkTooltip = nil
        }

        if permanently {
            shouldShowUsernameLinkTooltip = false

            SSKEnvironment.shared.databaseStorageRef.write { tx in
                context.usernameEducationManager
                    .setShouldShowUsernameLinkTooltip(false, tx: tx)
            }
        }
    }

    // MARK: - Event Handling

    override func themeDidChange() {
        super.themeDidChange()
        updateTableContents()
    }

    override func contentSizeCategoryDidChange() {
        super.contentSizeCategoryDidChange()
        updateTableContents()
    }

    private func leaveViewCheckingForUnsavedChanges() {
        if !hasUnsavedChanges {
            // If user made no changes, return to conversation settings view.
            profileCompleted()
            return
        }

        OWSActionSheets.showPendingChangesActionSheet(discardAction: { [weak self] in
            self?.profileCompleted()
        })
    }

    private func updateNavigationItem() {
        if isStandalone, navigationController?.viewControllers.first === self {
            navigationController?.isModalInPresentation = hasUnsavedChanges
        }
        if hasUnsavedChanges {
            // If we have a unsaved changes, right item should be a "save" button.
            navigationItem.rightBarButtonItem = .systemItem(.save) { [weak self] in
                self?.updateProfile()
            }
        } else {
            navigationItem.rightBarButtonItem = nil
        }
    }

    private var updatingProfile = false
    private func updateProfile(onlyAvatar: Bool = false) {
        guard !updatingProfile, viewIfLoaded?.window != nil, presentedViewController == nil else { return }

        // Copy this on the main thread before the asynchronous update.
        let profileValues: ProfileValues = self.profileValues
        let displayBadgesOnProfile = self.displayBadgesOnProfile

        guard SSKEnvironment.shared.reachabilityManagerRef.isReachable else {
            OWSActionSheets.showErrorAlert(
                message: OWSLocalizedString(
                    "PROFILE_VIEW_NO_CONNECTION",
                    comment: "Error shown when the user tries to update their profile when the app is not connected to the internet.",
                ),
            )
            return
        }

        updatingProfile = true
        // Show an activity indicator to block the UI during the profile upload.
        ModalActivityIndicatorViewController.present(
            fromViewController: self,
            title: CommonStrings.updatingModal,
            canCancel: false,
            asyncBlock: { [self] modal in
                defer { self.updatingProfile = false }
                let databaseStorage = SSKEnvironment.shared.databaseStorageRef
                do {
                    let updatePromise = await databaseStorage.awaitableWrite { tx in
                        SSKEnvironment.shared.profileManagerRef.updateLocalProfile(
                            profileGivenName: onlyAvatar ? .noChange : profileValues.givenName.changedValue,
                            profileFamilyName: onlyAvatar ? .noChange : profileValues.familyName.changedValue,
                            profileBio: onlyAvatar ? .noChange : profileValues.bio.changedValue,
                            profileBioEmoji: onlyAvatar ? .noChange : profileValues.bioEmoji.changedValue,
                            profileAvatarData: { () -> OptionalAvatarChange<Data?> in
                                switch profileValues.avatarData.changedValue {
                                case .noChange:
                                    return .noChange
                                case .setTo(let newValue):
                                    return .setTo(newValue)
                                }
                            }(),
                            visibleBadgeIds: onlyAvatar ? .noChange : profileValues.visibleBadgeIds.changedValue,
                            unsavedRotatedProfileKey: nil,
                            userProfileWriter: .localUser,
                            authedAccount: .implicit,
                            tx: tx,
                        )
                    }
                    try await updatePromise.awaitable()
                    let digest = profileValues.avatarData.currentValue.map { Data(SHA256.hash(data: $0)) }
                    await databaseStorage.awaitableWrite { transaction in
                        if case .setTo(let coverData) = profileValues.coverPhotoData.changedValue {
                            if let coverData, coverData != profileValues.coverPhotoData.oldValue {
                                _ = AppEnvironment.shared.avatarHistoryManager.recordJPEG(coverData, in: .profile, tx: transaction)
                            }
                            Self.coverStore.setData(coverData, key: Self.coverPhotoKey, transaction: transaction)
                            Self.coverStore.setData(coverData == nil ? nil : digest, key: Self.coverAvatarDigestKey, transaction: transaction)
                            Self.coverStore.setData(profileValues.coverBackdropData.currentValue, key: Self.coverBackdropKey, transaction: transaction)
                        }
                        if !onlyAvatar {
                            DependenciesBridge.shared.donationSubscriptionManager.setDisplayBadgesOnProfile(
                                displayBadgesOnProfile,
                                updateStorageService: true,
                                tx: transaction,
                            )
                        }
                    }
                } catch {
                    Logger.warn("Could not save profile: \(error)")
                    modal.dismiss { OWSActionSheets.showErrorAlert(message: error.localizedDescription) }
                    return
                }
                modal.dismiss { [weak self] in
                    guard let self else { return }
                    if onlyAvatar {
                        self.profileValues.avatarData = .init(oldValue: profileValues.avatarData.currentValue, changedValue: .noChange)
                        self.profileValues.coverPhotoData = .init(oldValue: profileValues.coverPhotoData.currentValue, changedValue: .noChange)
                        self.profileValues.coverBackdropData = .init(oldValue: profileValues.coverBackdropData.currentValue, changedValue: .noChange)
                        self.updateNavigationItem()
                    } else {
                        self.profileCompleted()
                    }
                }
            },
        )
    }

    private func profileCompleted() {
        AssertIsOnMainThread()

        if isStandalone, navigationController?.viewControllers.first === self {
            dismiss(animated: true)
        } else {
            navigationController?.popViewController(animated: true)
        }
    }

    // MARK: - Avatar

    private let avatarSizeClass: ConversationAvatarView.Configuration.SizeClass = .eightyEight

    private func avatarImage(transaction tx: DBReadTransaction) -> UIImage? {
        if let avatarData = profileValues.avatarData.currentValue {
            return UIImage(data: avatarData)
        } else {
            return SSKEnvironment.shared.avatarBuilderRef.defaultAvatarImageForLocalUser(
                diameterPoints: usesPhotoCover ? 432 : avatarSizeClass.diameter,
                transaction: tx,
            )
        }
    }

    private func avatarCell() -> UITableViewCell {
        let cell = OWSTableItem.newCell()

        cell.selectionStyle = .none

        let sizeClass = ConversationAvatarView.Configuration.SizeClass.eightyEight
        let badgedAvatarView = ConversationAvatarView(sizeClass: sizeClass, localUserDisplayMode: .asUser)
        let image = SSKEnvironment.shared.databaseStorageRef.read { avatarImage(transaction: $0) }
        SSKEnvironment.shared.databaseStorageRef.read { readTx in
            let primaryBadge = allBadges.first
            let badgeAssets = primaryBadge?.badge?.assets
            let badgeImage = badgeAssets.flatMap { sizeClass.fetchImageFromBadgeAssets($0) }

            badgedAvatarView.update(readTx) { config in
                config.dataSource = .asset(
                    avatar: image,
                    badge: self.displayBadgesOnProfile ? badgeImage : nil,
                )
            }
        }

        cell.contentView.addSubview(badgedAvatarView)
        badgedAvatarView.autoPinHeightToSuperviewMargins()
        badgedAvatarView.autoHCenterInSuperview()
        return cell
    }

    private func makeOverview(badgeImage: UIImage?) -> UIStackView {
        let stack = ProfilePhotoHeaderView.nameStack(fullName ?? title, badge: badgeImage)
        if let selected = WhispCloud.selected,
           let row = stack.arrangedSubviews.first as? UIStackView {
            let art = WinterBadgeArt(selected)
            art.autoSetDimensions(to: CGSize(square: 30))
            row.addArrangedSubview(art)
        }
        return stack
    }

    private func appendUsernameRows(_ localUsernameState: Usernames.LocalUsernameState, to usernameSection: OWSTableSection) {
        switch localUsernameState {
        case .unset:
            usernameSection.add(usernameUnsetTableItem())
        case let .available(username, usernameLink):
            usernameSection.add(usernameAvailableTableItem(username: username))
            usernameSection.add(usernameLinkAvailableTableItem(
                username: username,
                usernameLink: usernameLink,
            ))
        case let .linkCorrupted(username):
            usernameSection.add(usernameAvailableTableItem(username: username))
            usernameSection.add(usernameLinkCorruptedTableItem())
        case .usernameAndLinkCorrupted:
            usernameSection.add(usernameCorruptedTableItem())
        }
    }

    @objc func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        guard usesPhotoCover, scrollView === tableView else { return }
        profileCover.snap(scrollView, velocity: velocity.y, target: targetContentOffset)
    }

    private var showingStories = false
    private let storySpoilers = SpoilerRenderState()
    private lazy var profilePicker = ChatListFolderPickerView(
        filterTitles: ["Бейджі", OWSLocalizedString("STORIES_TITLE", comment: "Profile stories")],
    ) { [weak self] index in
        guard let self, self.showingStories != (index == 1) else { return }
        self.showingStories = index == 1
        self.updateTableContents()
    }

    private func openStoryCamera() {
        let stories = StoriesViewController(spoilerState: storySpoilers)
        stories.openCameraOnAppearance = true
        navigationController?.pushViewController(stories, animated: true)
    }

    private func addStories(to contents: OWSTableContents) {
        let section = OWSTableSection()
        section.customHeaderHeight = 8
        guard StoryManager.areStoriesEnabled else {
            section.add(.disclosureItem(icon: .genericStories, withText: "Налаштувати історії") { [weak self] in
                self?.navigationController?.pushViewController(StoryPrivacySettingsViewController(), animated: true)
            })
            contents.add(section)
            return
        }
        let model = DependenciesBridge.shared.db.read { tx in
            var messages = [StoryMessage]()
            StoryFinder.enumerateOutgoingStories(transaction: tx) { story, _ in messages.append(story) }
            return MyStoryViewModel(messages: messages, transaction: tx)
        }
        section.add(OWSTableItem(customCellBlock: { [weak self] in
            guard let self else { return UITableViewCell() }
            let cell = MyStoryCell(style: .default, reuseIdentifier: nil)
            cell.configure(with: model, spoilerState: self.storySpoilers) { [weak self] in self?.openStoryCamera() }
            return cell
        }, actionBlock: { [weak self] in
            guard let self else { return }
            if model.messages.isEmpty {
                self.openStoryCamera()
            } else {
                self.navigationController?.pushViewController(MyStoriesViewController(spoilerState: self.storySpoilers), animated: true)
            }
        }))
        contents.add(section)
    }

    private func addProfileDetails(to contents: OWSTableContents) {
        let info = OWSTableSection()
        info.customHeaderHeight = 12
        if let phoneNumber, !phoneNumber.isEmpty {
            let number = PhoneNumber.bestEffortFormatPartialUserSpecifiedTextToLookLikeAPhoneNumber(phoneNumber)
            info.add(OWSTableItem(customCellBlock: {
                OWSTableItem.buildCell(icon: .contactInfoPhone, itemName: number, accessoryType: .none)
            }, actionBlock: nil))
        }
        if let localUsernameState { appendUsernameRows(localUsernameState, to: info) }
        contents.add(info)
        let tabs = OWSTableSection()
        tabs.hasBackground = false
        tabs.customHeaderHeight = 20
        tabs.customFooterHeight = 0.01
        let pickerItem = OWSTableItem(customCellBlock: { [weak self] in
            let cell = UITableViewCell()
            guard let self else { return cell }
            cell.backgroundColor = .clear
            cell.selectionStyle = .none
            let picker = self.profilePicker
            picker.removeFromSuperview()
            cell.contentView.addSubview(picker)
            picker.autoPinEdgesToSuperviewEdges()
            return cell
        }, actionBlock: nil)
        pickerItem.customRowHeight = 48
        tabs.add(pickerItem)
        contents.add(tabs)
        if showingStories {
            addStories(to: contents)
            return
        }
        if holidayBadges.isEmpty {
            let empty = OWSTableSection()
            empty.customHeaderHeight = 8
            empty.hasBackground = false
            empty.add(OWSTableItem(customCellBlock: {
                let cell = UITableViewCell()
                cell.backgroundColor = .clear
                let card = BadgeGlassCard()
                card.isUserInteractionEnabled = false
                card.isAccessibilityElement = false
                cell.contentView.addSubview(card)
                card.autoPinEdgesToSuperviewEdges()
                let icon = UIImageView(image: UIImage(systemName: "gift"))
                icon.contentMode = .scaleAspectFit
                icon.heightAnchor.constraint(equalToConstant: 38).isActive = true
                let title = whispLabel(.headline)
                title.text = "Виберіть перший бейдж"
                let link = whispLabel(.subheadline)
                link.text = BadgeMarketController.marketTitle + " ›"
                link.textColor = .systemBlue
                let panel = UIStackView(arrangedSubviews: [icon, title, link])
                panel.axis = .vertical
                panel.spacing = 10
                card.addSubview(panel)
                panel.autoPinEdgesToSuperviewEdges(with: UIEdgeInsets(top: 28, left: 16, bottom: 28, right: 16))
                return cell
            }, actionBlock: { [weak self] in
                self?.navigationController?.pushViewController(BadgeMarketController(style: .insetGrouped), animated: true)
            }))
            contents.add(empty)
            return
        }
        let badges = holidayBadges
        let collection = OWSTableSection()
        collection.hasBackground = false
        collection.customHeaderHeight = 8
        collection.add(OWSTableItem(customCellBlock: { [weak self] in
            let cell = UITableViewCell()
            cell.selectionStyle = .none
            cell.backgroundColor = .clear
            let grid = WinterBadgeGrid(badges) { [weak self] badge in self?.showHolidayBadge(badge) }
            cell.contentView.addSubview(grid)
            grid.autoPinEdgesToSuperviewEdges()
            return cell
        }, actionBlock: nil))
        contents.add(collection)
    }

    private func updateProfileCover() {
        profileCover.setDecoration(isStandalone ? WhispCloud.selected : nil)
        let coverData = profileValues.coverPhotoData.currentValue
        let data = coverData ?? profileValues.avatarData.currentValue
        let backdropData = profileValues.coverBackdropData.currentValue
        if !didLoadProfileCover || coverAvatarData != data || coverBackdropData != backdropData {
            let image = coverData.flatMap { UIImage(data: $0) }
                ?? SSKEnvironment.shared.databaseStorageRef.read { avatarImage(transaction: $0) }
            profileCover.setPhoto(image, surroundings: backdropData.flatMap { UIImage(data: $0) })
            coverAvatarData = data
            coverBackdropData = backdropData
            didLoadProfileCover = true
        }
        let badgeImage = if displayBadgesOnProfile, let assets = allBadges.first?.badge?.assets {
            avatarSizeClass.fetchImageFromBadgeAssets(assets)
        } else {
            nil as UIImage?
        }
        if isStandalone {
            profileCover.showOverview(makeOverview(badgeImage: badgeImage), name: fullName ?? title)
            view.setNeedsLayout()
            return
        }
        profileCover.setLocalIdentity(
            name: fullName ?? title,
            username: localUsernameState?.username,
            badge: badgeImage,
            selectPhoto: { [weak self] in self?.chooseCoverPhoto() },
        ) { [weak self] in
            self?.presentAvatarSettingsView()
        }
        view.setNeedsLayout()
    }

    private func createChangeAvatarCell() -> UITableViewCell {
        let cell = OWSTableItem.newCell()
        cell.selectionStyle = .none

        let changeButton = UIButton(type: .custom)

        changeButton.setTitle(OWSLocalizedString("CHANGE_AVATAR_BUTTON_LABEL", comment: "Button label to allow user to change avatar"), for: .normal)
        changeButton.titleLabel?.font = .dynamicTypeSubheadline.semibold()
        changeButton.ows_contentEdgeInsets = UIEdgeInsets(hMargin: 16, vMargin: 6)
        changeButton.titleLabel?.adjustsFontForContentSizeCategory = true
        changeButton.titleLabel?.numberOfLines = 0
        changeButton.titleLabel?.textAlignment = .center
        changeButton.autoSetDimension(.height, toSize: 44, relation: .greaterThanOrEqual)
        changeButton.layer.cornerRadius = 22

        changeButton.setTitleColor(Theme.isDarkThemeEnabled ? .ows_gray05 : .ows_gray95, for: .normal)
        changeButton.backgroundColor = self.cellBackgroundColor

        cell.contentView.addSubview(changeButton)
        changeButton.autoPinHeightToSuperviewMargins()
        changeButton.autoPinWidthToSuperviewMargins(relation: .lessThanOrEqual)
        changeButton.autoCenterInSuperview()
        changeButton.setContentHuggingHigh()
        changeButton.addAction(
            UIAction { [weak self] _ in self?.presentAvatarSettingsView() },
            for: .primaryActionTriggered,
        )
        return cell
    }

    @discardableResult
    private func setAvatarImage(_ avatarImage: UIImage?, surroundings: UIImage? = nil) -> Bool {
        AssertIsOnMainThread()
        let avatarData = avatarImage.flatMap { avatarImage in
            // The profile service still uses a square avatar. The standalone cover has its own local copy.
            let serviceAvatar = usesPhotoCover
                ? avatarImage.resizedImage(toFillPixelSize: .square(CGFloat(OWSProfileManager.maxAvatarDiameterPixels)))
                : avatarImage
            return OWSProfileManager.avatarData(avatarImage: serviceAvatar)
        }
        let cover = usesPhotoCover ? avatarImage?.jpegDataSafe(compressionQuality: 0.92) : nil
        guard avatarImage == nil || (avatarData != nil && (!usesPhotoCover || cover != nil)) else {
            OWSActionSheets.showErrorAlert(message: OWSLocalizedString("CHAT_APPEARANCE_WALLPAPER_ERROR", comment: "Photo could not be rendered."))
            return false
        }
        profileValues.coverPhotoData.changedValue = .setTo(cover)
        profileValues.coverBackdropData.changedValue = .setTo(usesPhotoCover ? surroundings?.jpegDataSafe(compressionQuality: 0.90) : nil)
        profileValues.avatarData.changedValue = .setTo(avatarData)
        if usesPhotoCover { updateProfileCover() } else { updateTableContents() }
        updateNavigationItem()
        return true
    }
}

extension ProfileSettingsViewController {

    override var isModalInPresentation: Bool {
        get { hasUnsavedChanges }
        set { /* noop superclass requirement */ }
    }

    var shouldCancelNavigationBack: Bool {
        let result = hasUnsavedChanges
        if result {
            leaveViewCheckingForUnsavedChanges()
        }
        return result
    }
}

extension ProfileSettingsViewController: ProfileBioViewControllerDelegate {
    func profileBioViewDidComplete(bio: String?, bioEmoji: String?) {
        profileValues.bio.changedValue = .setTo(bio)
        profileValues.bioEmoji.changedValue = .setTo(bioEmoji)
        updateTableContents()
        updateNavigationItem()
    }
}

extension ProfileSettingsViewController: ProfileNameViewControllerDelegate {
    func profileNameViewDidComplete(givenName: OWSUserProfile.NameComponent, familyName: OWSUserProfile.NameComponent?) {
        profileValues.givenName.changedValue = .setTo(givenName)
        profileValues.familyName.changedValue = .setTo(familyName)
        updateTableContents()
        updateNavigationItem()
    }
}

extension ProfileSettingsViewController: BadgeConfigurationDelegate {
    func badgeConfiguration(_ vc: BadgeConfigurationViewController, didCompleteWithBadgeSetting setting: BadgeConfiguration) {
        let visibleBadgeIds: [String]
        switch setting {
        case .doNotDisplayPublicly:
            displayBadgesOnProfile = false
            visibleBadgeIds = []
        case .display(featuredBadge: let featuredBadge):
            guard allBadges.contains(where: { $0.badgeId == featuredBadge.badgeId }) else {
                owsFailDebug("Invalid badge")
                return
            }
            let nonPrimaryBadges = allBadges.filter { $0.badgeId != featuredBadge.badgeId }
            allBadges = [featuredBadge] + nonPrimaryBadges
            displayBadgesOnProfile = true
            visibleBadgeIds = allBadges.map { $0.badgeId }
        }

        profileValues.visibleBadgeIds.changedValue = .setTo(visibleBadgeIds)
        updateTableContents()
        updateNavigationItem()

        vc.dismiss(animated: true)
    }

    func badgeConfirmationDidCancel(_ vc: BadgeConfigurationViewController) {
        vc.dismiss(animated: true)
    }
}

extension ProfileSettingsViewController: UsernameChangeDelegate {
    func usernameStateDidChange(newState: Usernames.LocalUsernameState) {
        localUsernameState = newState

        updateTableContents()

        usernameChangeDelegate?.usernameStateDidChange(newState: newState)
    }
}

extension ProfileSettingsViewController: UsernameLinkScanDelegate {
    func usernameLinkScanned(_ usernameLink: Usernames.UsernameLink) {
        usernameLinkScanDelegate?.usernameLinkScanned(usernameLink)
    }
}

extension ProfileSettingsViewController: PHPickerViewControllerDelegate {
    private func saveCover(_ image: UIImage?, surroundings: UIImage?) {
        guard !updatingProfile, setAvatarImage(image, surroundings: surroundings) else { return }
        if profileValues.avatarData.hasUnsavedChanges || profileValues.coverPhotoData.hasUnsavedChanges
            || profileValues.coverBackdropData.hasUnsavedChanges {
            updateProfile(onlyAvatar: true)
        }
    }

    private func chooseCoverPhoto() {
        guard !pickingCover, presentedViewController == nil, viewIfLoaded?.window != nil else { return }
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        present(picker, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true) { [weak self] in
            guard let self, let provider = results.first?.itemProvider else { return }
            self.pickingCover = true
            let spinner = UIActivityIndicatorView(style: .medium)
            self.view.addSubview(spinner)
            spinner.autoCenterInSuperview()
            spinner.startAnimating()
            PickedPhotoLoader.loadPreview(provider) { [weak self] image in
                spinner.removeFromSuperview()
                guard let self else { return }
                self.pickingCover = false
                guard self.viewIfLoaded?.window != nil, self.presentedViewController == nil else { return }
                guard let image else {
                    OWSActionSheets.showErrorAlert(message: OWSLocalizedString("CHAT_APPEARANCE_WALLPAPER_ERROR", comment: "Wallpaper snapshot failed."))
                    return
                }
                let crop = CropScaleImageViewController(srcImage: image, rectangularCropSize: ExperimentalProfileDesign.cropSize) { [weak self] photo, surroundings in
                    guard let self else { return }
                    self.saveCover(photo, surroundings: surroundings)
                }
                self.presentFullScreen(crop, animated: true)
            }
        }
    }
}
