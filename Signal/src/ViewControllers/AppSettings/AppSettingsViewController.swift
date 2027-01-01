//
// Copyright 2021 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import SignalServiceKit
import SignalUI

class AppSettingsViewController: OWSTableViewController2, HomeTabViewController {

    class func inModalNavigationController() -> OWSNavigationController {
        OWSNavigationController(rootViewController: AppSettingsViewController())
    }

    private let isHomeTab: Bool
    private var unfilteredContents = OWSTableContents()
    private var searchQuery = ""

    init(isHomeTab: Bool = false) {
        self.isHomeTab = isHomeTab
        super.init()
    }

    func updateSettingsBarButtonItem() {
        guard isHomeTab else { return }
        navigationItem.leftBarButtonItem = createProfileBarButtonItem(
            databaseStorage: SSKEnvironment.shared.databaseStorageRef,
        ) { [weak self] in
            self?.homeTabBarController?.showProfile()
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        defer { configureHomeBottomEdge() }

        let profileFetcher = SSKEnvironment.shared.profileFetcherRef
        let tsAccountManager = DependenciesBridge.shared.tsAccountManager

        title = OWSLocalizedString("SETTINGS_NAV_BAR_TITLE", comment: "Title for settings activity")
        if isHomeTab {
            let search = UISearchController(searchResultsController: nil)
            search.obscuresBackgroundDuringPresentation = false
            search.searchResultsUpdater = self
            navigationItem.installListSearchController(search)
            definesPresentationContext = true
            updateSettingsBarButtonItem()
        } else {
            navigationItem.rightBarButtonItem = .doneButton(dismissingFrom: self)
        }

        defaultSeparatorInsetLeading = Self.cellHInnerMargin + 24 + OWSTableItem.iconSpacing

        updateTableContents()

        if let registeredState = try? tsAccountManager.registeredStateWithMaybeSneakyTransaction() {
            Task {
                _ = try? await profileFetcher.fetchProfile(
                    for: registeredState.localIdentifiers.aci,
                    context: .init(isOpportunistic: true),
                )
            }
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(localNumberDidChange),
            name: .localNumberDidChange,
            object: nil,
        )

    }

    @objc
    private func localNumberDidChange() {
        AssertIsOnMainThread()

        updateTableContents()
    }

    func updateTableContents() {
        let db = DependenciesBridge.shared.db
        let tsAccountManager = DependenciesBridge.shared.tsAccountManager
        let isPrimaryDevice = db.read { tx in
            tsAccountManager.registrationState(tx: tx).isPrimaryDevice ?? false
        }

        let contents = OWSTableContents()

        if isHomeTab {
            contents.add(OWSTableSection(items: [.disclosureItem(
                icon: .contextMenuArchive,
                withText: OWSLocalizedString("HOME_VIEW_TITLE_ARCHIVE", comment: "Title for the conversation list's 'archive' mode."),
                actionBlock: { [weak self] in self?.homeTabBarController?.showArchiveFromSettings() },
            )]))
        }

        let section1 = OWSTableSection()
        section1.add(.disclosureItem(
            icon: .settingsAccount,
            withText: OWSLocalizedString("SETTINGS_ACCOUNT", comment: "Title for the 'account' link in settings."),
            actionBlock: { [weak self] in
                let vc = AccountSettingsViewController()
                self?.navigationController?.pushViewController(vc, animated: true)
            },
        ))
        if isPrimaryDevice {
            section1.add(.disclosureItem(
                icon: .settingsLinkedDevices,
                withText: OWSLocalizedString("LINKED_DEVICES_TITLE", comment: "Menu item and navbar title for the device manager"),
                actionBlock: { [weak self] in
                    self?.navigationController?.pushViewController(
                        LinkedDevicesHostingController(),
                        animated: true,
                    )
                },
            ))
        }
        contents.add(section1)

        let section2 = OWSTableSection()
        section2.add(.disclosureItem(
            icon: .settingsAppearance,
            withText: OWSLocalizedString("SETTINGS_APPEARANCE_TITLE", comment: "The title for the appearance settings."),
            actionBlock: { [weak self] in
                let vc = AppearanceSettingsTableViewController()
                self?.navigationController?.pushViewController(vc, animated: true)
            },
        ))
        section2.add(.disclosureItem(
            icon: .profileBadges,
            withText: BadgeMarketController.marketTitle,
            actionBlock: { [weak self] in
                self?.navigationController?.pushViewController(BadgeMarketController(style: .insetGrouped), animated: true)
            },
        ))
        section2.add(.disclosureItem(
            icon: .settingsChats,
            withText: OWSLocalizedString("SETTINGS_CHATS", comment: "Title for the 'chats' link in settings."),
            actionBlock: { [weak self] in
                let vc = ChatsSettingsViewController()
                self?.navigationController?.pushViewController(vc, animated: true)
            },
        ))
        section2.add(.disclosureItem(
            icon: .settingsStories,
            withText: OWSLocalizedString(
                "STORY_SETTINGS_TITLE",
                comment: "Label for the stories section of the settings view",
            ),
            actionBlock: { [weak self] in
                let vc = StoryPrivacySettingsViewController()
                self?.navigationController?.pushViewController(vc, animated: true)
            },
        ))
        section2.add(.disclosureItem(
            icon: .settingsNotifications,
            withText: OWSLocalizedString("SETTINGS_NOTIFICATIONS", comment: "The title for the notification settings."),
            actionBlock: { [weak self] in
                let vc = NotificationSettingsViewController()
                self?.navigationController?.pushViewController(vc, animated: true)
            },
        ))
        section2.add(.disclosureItem(
            icon: .settingsPrivacy,
            withText: OWSLocalizedString("SETTINGS_PRIVACY_TITLE", comment: "The title for the privacy settings."),
            actionBlock: { [weak self] in
                let vc = PrivacySettingsViewController()
                self?.navigationController?.pushViewController(vc, animated: true)
            },
        ))

        if isPrimaryDevice {
            section2.add(.disclosureItem(
                icon: .backup,
                withText: OWSLocalizedString(
                    "SETTINGS_BACKUPS",
                    comment: "Label for the 'backups' section of app settings.",
                ),
                addBetaLabel: false,
                actionBlock: { [weak self] in
                    guard
                        let self,
                        let navigationController
                    else { return }
                    let backupsViewController = BackupSettingsLandingPageViewController()
                    navigationController.pushViewController(
                        backupsViewController,
                        animated: true,
                    )
                },
            ))
        } else {
            section2.add(.disclosureItem(
                icon: .backup,
                withText: OWSLocalizedString(
                    "SETTINGS_BACKUPS",
                    comment: "Label for the 'backups' section of app settings.",
                ),
                addBetaLabel: false,
                actionBlock: { [weak self] in
                    self?.navigationController?.pushViewController(
                        LinkedDeviceBackupSettingsViewController(),
                        animated: true,
                    )
                },
            ))
        }
        section2.add(.disclosureItem(
            icon: .settingsDataUsage,
            withText: OWSLocalizedString("SETTINGS_DATA", comment: "Label for the 'data' section of the app settings."),
            actionBlock: { [weak self] in
                let vc = DataSettingsTableViewController()
                self?.navigationController?.pushViewController(vc, animated: true)
            },
        ))
        contents.add(section2)

        if SUIEnvironment.shared.paymentsRef.shouldShowPaymentsUI {
            let paymentsSection = OWSTableSection()
            let paymentsTitle = OWSLocalizedString(
                "SETTINGS_PAYMENTS_TITLE",
                comment: "Label for the 'payments' section of the app settings.",
            )
            let payments = OWSTableItem(
                customCellBlock: { [weak self] in
                    guard let self else { return UITableViewCell() }
                    let cell = OWSTableItem.newCell()
                    cell.preservesSuperviewLayoutMargins = true
                    cell.contentView.preservesSuperviewLayoutMargins = true

                    var subviews = [UIView]()

                    let iconView = OWSTableItem.imageView(
                        forIcon: .settingsPayments,
                        tintColor: nil,
                        iconSize: OWSTableItem.iconSize,
                    )
                    iconView.setCompressionResistanceHorizontalHigh()
                    subviews.append(iconView)
                    subviews.append(UIView.spacer(withWidth: OWSTableItem.iconSpacing))

                    let nameLabel = UILabel()
                    nameLabel.text = paymentsTitle
                    nameLabel.textColor = .Signal.label
                    nameLabel.font = OWSTableItem.primaryLabelFont
                    nameLabel.adjustsFontForContentSizeCategory = true
                    nameLabel.numberOfLines = 0
                    nameLabel.lineBreakMode = .byWordWrapping
                    nameLabel.setContentHuggingLow()
                    nameLabel.setCompressionResistanceHigh()
                    subviews.append(nameLabel)

                    subviews.append(UIView.hStretchingSpacer())

                    let unreadPaymentsCount = SSKEnvironment.shared.databaseStorageRef.read { transaction in
                        PaymentFinder.unreadCount(transaction: transaction)
                    }
                    if unreadPaymentsCount > 0 {
                        let unreadLabel = UILabel()
                        unreadLabel.text = OWSFormat.formatUInt(min(9, unreadPaymentsCount))
                        unreadLabel.font = .dynamicTypeSubheadlineClamped
                        unreadLabel.textColor = .white

                        let unreadBadge = OWSLayerView.circleView()
                        unreadBadge.backgroundColor = .Signal.accent
                        unreadBadge.addSubview(unreadLabel)
                        unreadLabel.autoCenterInSuperview()
                        unreadLabel.autoPinEdge(toSuperviewEdge: .top, withInset: 3)
                        unreadLabel.autoPinEdge(toSuperviewEdge: .bottom, withInset: 3)
                        unreadBadge.autoPinToSquareAspectRatio()
                        unreadBadge.setContentHuggingHorizontalHigh()
                        unreadBadge.setCompressionResistanceHorizontalHigh()
                        subviews.append(unreadBadge)
                    }

                    let contentRow = UIStackView(arrangedSubviews: subviews)
                    contentRow.alignment = .center
                    cell.contentView.addSubview(contentRow)

                    contentRow.setContentHuggingHigh()
                    contentRow.autoPinEdgesToSuperviewMargins()
                    contentRow.autoSetDimension(.height, toSize: OWSTableItem.iconSize, relation: .greaterThanOrEqual)

                    cell.accessibilityIdentifier = UIView.accessibilityIdentifier(in: self, name: "payments")
                    cell.accessoryType = .disclosureIndicator

                    return cell
                },
                actionBlock: { [weak self] in
                    let vc = PaymentsSettingsViewController(mode: .inAppSettings)
                    self?.navigationController?.pushViewController(vc, animated: true)
                },
            )
            payments.searchText = paymentsTitle
            paymentsSection.add(payments)
            contents.add(paymentsSection)
        }

        let section3 = OWSTableSection()
        section3.add(.disclosureItem(
            icon: .settingsHelp,
            withText: OWSLocalizedString("ABOUT_SECTION_TITLE", comment: "About the application"),
            actionBlock: { [weak self] in
                let vc = HelpViewController()
                self?.navigationController?.pushViewController(vc, animated: true)
            },
        ))
        contents.add(section3)

        let experimentalSection = OWSTableSection()
        let experimental = OWSTableItem.disclosureItem(
            icon: .settingsAdvanced,
            withText: "Experimental",
            actionBlock: { [weak self] in
                let screen = ExperimentalSettingsViewController()
                self?.navigationController?.pushViewController(screen, animated: true)
            },
        )
        experimental.searchText = "Experimental " + ExperimentalSettingsViewController.profileDesignTitle
        experimentalSection.add(experimental)
        contents.add(experimentalSection)

        if DebugFlags.internalSettings {
            let internalSection = OWSTableSection()
            internalSection.add(.disclosureItem(
                icon: .settingsAdvanced,
                withText: "Internal",
                actionBlock: { [weak self] in
                    let vc = InternalSettingsViewController()
                    self?.navigationController?.pushViewController(vc, animated: true)
                },
            ))
            contents.add(internalSection)
        }

        unfilteredContents = contents
        applySearch()
    }

    private func applySearch() {
        guard !searchQuery.isEmpty else {
            contents = unfilteredContents
            return
        }
        let matches = unfilteredContents.sections.flatMap { $0.items }.filter {
            ($0.searchText ?? $0.title ?? "").localizedStandardContains(searchQuery)
        }
        let title = matches.isEmpty ? String.localizedStringWithFormat(
            OWSLocalizedString("HOME_VIEW_SEARCH_NO_RESULTS_FORMAT", comment: "No results found for a search query."),
            searchQuery,
        ) : nil
        contents = OWSTableContents(sections: [OWSTableSection(title: title, items: matches)])
    }

    private func showInviteFlow() {
        let inviteFlow = InviteFlow(presentingViewController: self)
        inviteFlow.present(isAnimated: true, completion: nil)
    }


}

extension AppSettingsViewController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        let query = searchController.searchBar.text?.stripped ?? ""
        guard query != searchQuery else { return }
        searchQuery = query
        applySearch()
    }
}

private final class ExperimentalSettingsViewController: OWSTableViewController2 {
    static let profileDesignTitle = OWSLocalizedString("EXPERIMENTAL_PROFILE_DESIGN", comment: "Settings switch for the new profile design.")

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Experimental"

        let section = OWSTableSection()
        section.add(.switch(
            withText: Self.profileDesignTitle,
            isOn: { ExperimentalProfileDesign.isEnabled },
            actionBlock: { ExperimentalProfileDesign.isEnabled = $0.isOn },
        ))
        let contents = OWSTableContents()
        contents.add(section)
        self.contents = contents
    }
}

extension AppSettingsViewController: UsernameChangeDelegate {
    func usernameStateDidChange(newState: Usernames.LocalUsernameState) {
    }
}

extension AppSettingsViewController: UsernameLinkScanDelegate {
    func usernameLinkScanned(_ usernameLink: Usernames.UsernameLink) {
        guard let presentingViewController else {
            owsFailDebug("Missing presenting view controller!")
            return
        }

        presentingViewController.dismiss(animated: true) {
            Self.openUsernameLink(usernameLink, from: presentingViewController)
        }
    }

    static func openUsernameLink(_ usernameLink: Usernames.UsernameLink, from presentingViewController: UIViewController) {
        Task {
            guard
                let (_, aci) = await UsernameQuerier().queryForUsernameLink(
                    link: usernameLink,
                    fromViewController: presentingViewController,
                )
            else {
                return
            }

            SignalApp.shared.presentConversationForAddress(
                SignalServiceAddress(aci),
                animated: true,
            )
        }
    }
}
