//
// Copyright 2023 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import Contacts
public import SignalServiceKit
import UIKit

public protocol ContactPickerDelegate: AnyObject {
    func contactPickerDidCancel(_: ContactPickerViewController)
    func contactPicker(_: ContactPickerViewController, didSelect contact: SystemContact)
    func contactPicker(_: ContactPickerViewController, didSelectMultiple contacts: [SystemContact])
    func contactPicker(_: ContactPickerViewController, shouldSelect contact: SystemContact) -> Bool
}

public enum SubtitleCellValue {
    case phoneNumber
    case email
    case none
}

open class ContactPickerViewController: OWSViewController, OWSNavigationChildController {

    public weak var delegate: ContactPickerDelegate?

    private let allowsMultipleSelection: Bool

    private let subtitleCellType: SubtitleCellValue
    private let isBrowsing: Bool

    public init(allowsMultipleSelection: Bool, subtitleCellType: SubtitleCellValue, isBrowsing: Bool = false) {
        self.allowsMultipleSelection = allowsMultipleSelection
        self.subtitleCellType = subtitleCellType
        self.isBrowsing = isBrowsing

        super.init()
    }

    // MARK: UIViewController

    override open func viewDidLoad() {
        super.viewDidLoad()

        if !isBrowsing {
            navigationItem.leftBarButtonItem = .cancelButton { [weak self] in
                guard let self else { return }
                self.delegate?.contactPickerDidCancel(self)
            }
        }
        if allowsMultipleSelection {
            navigationItem.rightBarButtonItem = .doneButton { [weak self] in
                guard let self else { return }
                self.delegate?.contactPicker(self, didSelectMultiple: self.selectedContacts)
            }
        }

        if isBrowsing {
            navigationItem.installListSearchController(searchController)
            definesPresentationContext = true
        } else {
            navigationItem.searchController = searchController
            navigationItem.hidesSearchBarWhenScrolling = false
        }

        addChild(tableViewController)
        view.addSubview(tableViewController.view)
        tableView.autoPinEdgesToSuperviewEdges()
        tableViewController.didMove(toParent: self)

        if isBrowsing {
            tableView.alwaysBounceVertical = true
            setContentScrollView(tableView, for: .top)
        } else {
            updateTableContents()
        }
        applyTheme()
    }

    // MARK: UI

    private lazy var tableViewController = makeTableViewController()
    private lazy var browseSearchResultsController = makeTableViewController()

    private func makeTableViewController() -> OWSTableViewController2 {
        let viewController = OWSTableViewController2()
        viewController.delegate = self
        // Browsing opens a detail screen. Only the sharing picker toggles selection.
        viewController.selectionBehavior = isBrowsing ? .actionWithAutoDeselect : .toggleSelectionWithAction
        viewController.defaultSeparatorInsetLeading = OWSTableViewController2.cellHInnerMargin
            + CGFloat(AvatarBuilder.smallAvatarSizePoints) + ContactCellView.avatarTextHSpacing
        viewController.tableView.register(ContactCell.self)
        viewController.tableView.allowsMultipleSelection = allowsMultipleSelection
        viewController.view.setCompressionResistanceVerticalHigh()
        viewController.view.setContentHuggingVerticalHigh()
        return viewController
    }

    public var tableView: UITableView { tableViewController.tableView }

    override public func themeDidChange() {
        super.themeDidChange()
        applyTheme()
    }

    private func applyTheme() {
        if let owsNavigationController = navigationController as? OWSNavigationController {
            owsNavigationController.updateNavbarAppearance()
        }
    }

    public var preferredNavigationBarStyle: OWSNavigationBarStyle { isBrowsing ? .blur : .solid }

    public var navbarBackgroundColorOverride: UIColor? { isBrowsing ? nil : OWSTableViewController2.tableBackgroundColor }

    // MARK: Contacts

    private let collation = UILocalizedIndexedCollation.current()

    private let allowedContactKeys: [CNKeyDescriptor] = SystemContact.contactKeys

    private var sortOrder: CNContactSortOrder = CNContactsUserDefaults.shared().sortOrder
    private var browseLoad: Task<Void, Never>?
    private var browseSearch: Task<Void, Never>?

    private let contactStore = CNContactStore()

    private var selectedContacts = [SystemContact]()

    private var canReadContacts: Bool {
        if !isBrowsing {
            return SSKEnvironment.shared.contactManagerImplRef.sharingAuthorization == .authorized
        }
        let status = CNContactStore.authorizationStatus(for: .contacts)
        if #available(iOS 18, *), status == .limited {
            return true
        }
        return status == .authorized
    }

    @concurrent
    private static func fetchContacts(matching query: String? = nil) async throws -> [CNContact] {
        try Task.checkCancellation()
        let store = CNContactStore()
        if let query {
            let predicate = CNContact.predicateForContacts(matchingName: query)
            return try store.unifiedContacts(matching: predicate, keysToFetch: SystemContact.contactKeys)
        }
        let request = CNContactFetchRequest(keysToFetch: SystemContact.contactKeys)
        request.sortOrder = .userDefault
        var contacts = [CNContact]()
        try store.enumerateContacts(with: request) { contact, stop in
            if Task.isCancelled { stop.pointee = true } else { contacts.append(contact) }
        }
        return contacts
    }

    public func reloadContacts() {
        if isBrowsing {
            browseLoad?.cancel()
            browseSearch?.cancel()
            searchController.searchBar.isUserInteractionEnabled = canReadContacts
            guard canReadContacts else {
                updateTableContents()
                return
            }
            sortOrder = CNContactsUserDefaults.shared().sortOrder
            browseLoad = Task { [weak self] in
                do {
                    let contacts = try await Self.fetchContacts()
                    guard !Task.isCancelled, let self else { return }
                    self.updateTableContents(fetched: contacts)
                } catch {
                    guard !Task.isCancelled else { return }
                    Logger.error("Could not load contacts: \(error)")
                    self?.updateTableContents(fetched: [])
                }
            }
            performSearch()
            return
        }
        _searchResults.wrappedValue = nil
        if canReadContacts, searchController.searchBar.text?.stripped.nilIfEmpty != nil {
            performSearch()
        } else {
            updateTableContents()
        }
    }

    private func updateTableContents(fetched: [CNContact]? = nil) {
        guard canReadContacts else {
            guard isBrowsing else { return owsFailDebug("Not authorized.") }
            searchController.isActive = false
            searchResults = nil
            showContactsPermissionMessage()
            return
        }

        let contents: OWSTableContents
        if !isBrowsing, let searchResults {
            // Single section for all search results
            let contacts = searchResults.map({ tableItem(for: $0) })
            contents = OWSTableContents(sections: [OWSTableSection(items: contacts)])
        } else {
            var contacts = fetched ?? []
            if !isBrowsing {
                let request = CNContactFetchRequest(keysToFetch: allowedContactKeys)
                request.sortOrder = .userDefault
                do {
                    try contactStore.enumerateContacts(with: request) { contact, _ in contacts.append(contact) }
                } catch {
                    Logger.error("Failed to fetch contacts with error: \(error)")
                }
            }
            if isBrowsing, contacts.isEmpty {
                let title = OWSLocalizedString(
                    "SELECT_CONTACT_FOR_SHARING_NO_CONTACTS_TITLE",
                    comment: "Title shown on the 'Select Contact' view when the user has no contacts.",
                )
                tableViewController.contents = OWSTableContents(sections: [OWSTableSection(title: title)])
                return
            }
            contents = OWSTableContents(sections: contactsSections(for: contacts))
            contents.sectionForSectionIndexTitleBlock = { [weak self] sectionIndexTitle, index in
                return self?.collation.section(forSectionIndexTitle: index) ?? 0
            }
            contents.sectionIndexTitlesForTableViewBlock = { [weak self] in
                return self?.collation.sectionIndexTitles ?? []
            }
        }

        tableViewController.contents = contents
    }

    private func showContactsPermissionMessage() {
        let section: OWSTableSection
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .notDetermined:
            let allowAccess = OWSTableItem(title: OWSLocalizedString(
                "SELECT_CONTACT_FOR_SHARING_PERMISSION_PROMPT_ALLOW_BUTTON",
                comment: "Button on the 'Select Contact' view's contacts permission prompt that asks iOS for access to the user's contacts.",
            )) { [weak self] in
                Task { [weak self] in
                    _ = try? await CNContactStore().requestAccess(for: .contacts)
                    self?.reloadContacts()
                }
            }
            section = OWSTableSection(items: [allowAccess])
        case .restricted:
            section = OWSTableSection(title: OWSLocalizedString(
                "SELECT_CONTACT_FOR_SHARING_ACCESS_RESTRICTED",
                comment: "Shown on the 'Select Contact' view when access to the user's contacts is restricted, for example by Screen Time or device management.",
            ))
        default:
            let settings = OWSTableItem(title: CommonStrings.openAppSettingsButton) {
                CurrentAppContext().openSystemSettings()
            }
            let message = OWSLocalizedString(
                "SELECT_CONTACT_FOR_SHARING_ALLOW_ACCESS_IN_SETTINGS_FOOTER",
                comment: "Shown on the 'Select Contact' view when the user has denied access to their contacts. Followed by a 'Learn More' link.",
            )
            section = OWSTableSection(title: nil, items: [settings], footerTitle: message)
        }
        tableViewController.contents = OWSTableContents(sections: [section])
    }

    private func contactsSections(for contacts: [CNContact]) -> [OWSTableSection] {
        let selector: Selector
        if sortOrder == .familyName {
            selector = #selector(getter: CNContact.collationNameSortedByFamilyName)
        } else {
            selector = #selector(getter: CNContact.collationNameSortedByGivenName)
        }

        let sections = collation.sectionTitles.map({ OWSTableSection(title: $0) })
        for contact in contacts {
            let sectionNumber = collation.section(for: contact, collationStringSelector: selector)
            sections[sectionNumber].add(tableItem(for: contact))
        }

        // Set section titles to nil for empty sections - that'll prevent those sections from being displayed.
        for section in sections {
            if section.itemCount == 0 {
                section.headerTitle = nil
            }
        }

        return sections
    }

    private func tableItem(for cnContact: CNContact) -> OWSTableItem {
        let systemContact = SystemContact(cnContact: cnContact)
        return OWSTableItem(
            dequeueCellBlock: { [weak self] tableView in
                self?.cell(for: systemContact, tableView: tableView) ?? UITableViewCell()
            },
            actionBlock: { [weak self] in
                self?.tryToSelectContact(systemContact)
            },
        )
    }

    private func cell(for systemContact: SystemContact, tableView: UITableView) -> UITableViewCell? {
        guard let cell = tableView.dequeueReusableCell(ContactCell.self) else { return nil }

        cell.configure(
            systemContact: systemContact,
            sortOrder: sortOrder,
            subtitleType: subtitleCellType,
            showsWhenSelected: allowsMultipleSelection,
        )

        if let delegate, !delegate.contactPicker(self, shouldSelect: systemContact) {
            cell.selectionStyle = .none
            cell.isSelected = false
        } else {
            cell.selectionStyle = .default
            cell.isSelected = selectedContacts.contains(where: { $0.cnContactId == systemContact.cnContactId })
        }

        return cell
    }

    private func tryToSelectContact(_ systemContact: SystemContact) {
        if let delegate, !delegate.contactPicker(self, shouldSelect: systemContact) {
            return
        }

        guard allowsMultipleSelection else {
            if isBrowsing, searchController.isActive, searchController.presentingViewController != nil {
                searchController.dismiss(animated: true) { [weak self] in
                    guard let self, self.canReadContacts, self.viewIfLoaded?.window != nil else { return }
                    self.delegate?.contactPicker(self, didSelect: systemContact)
                }
            } else {
                delegate?.contactPicker(self, didSelect: systemContact)
            }
            return
        }

        let isCellSelected = selectedContacts.contains(where: { $0.cnContactId == systemContact.cnContactId })
        if isCellSelected {
            selectedContacts.removeAll(where: { $0.cnContactId == systemContact.cnContactId })
        } else {
            selectedContacts.append(systemContact)
        }
    }

    // MARK: Search

    private lazy var searchController: UISearchController = {
        let resultsController = isBrowsing ? browseSearchResultsController : nil
        let controller = UISearchController(searchResultsController: resultsController)
        if !isBrowsing {
            controller.obscuresBackgroundDuringPresentation = false
            controller.hidesNavigationBarDuringPresentation = false
        }
        controller.searchResultsUpdater = self
        return controller
    }()

    private var _searchResults = Atomic<[CNContact]?>(wrappedValue: nil)

    private var searchResults: [CNContact]? {
        get {
            _searchResults.wrappedValue
        }
        set {
            guard _searchResults.wrappedValue != newValue else { return }

            _searchResults.wrappedValue = newValue
            if isBrowsing {
                updateBrowseSearchResults(newValue)
            } else {
                updateTableContents()
            }
        }
    }

    private func updateBrowseSearchResults(_ results: [CNContact]?) {
        guard let results else {
            browseSearchResultsController.contents = OWSTableContents(sections: [])
            return
        }
        let title = results.isEmpty ? OWSLocalizedString(
            "SELECT_CONTACT_FOR_SHARING_NO_SEARCH_RESULTS_TITLE",
            comment: "Title shown on the 'Select Contact' view when no contacts match the user's search.",
        ) : nil
        let items = results.map { tableItem(for: $0) }
        browseSearchResultsController.contents = OWSTableContents(sections: [OWSTableSection(title: title, items: items)])
    }

    private func performSearch() {
        browseSearch?.cancel()
        guard canReadContacts else { return }
        let searchText = searchController.searchBar.text?.stripped.nilIfEmpty

        guard let searchText else {
            searchResults = nil
            return
        }

        if isBrowsing {
            browseSearch = Task { [weak self] in
                do {
                    try await Task.sleep(nanoseconds: 120_000_000)
                    let contacts = try await Self.fetchContacts(matching: searchText)
                    guard !Task.isCancelled, let self, self.canReadContacts else { return }
                    self.searchResults = contacts
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.searchResults = []
                }
            }
            return
        }
        let predicate = CNContact.predicateForContacts(matchingName: searchText)
        do {
            let contacts = try contactStore.unifiedContacts(matching: predicate, keysToFetch: allowedContactKeys)
            searchResults = contacts
        } catch {
            Logger.error("updating search results failed with error: \(error)")
            searchResults = nil
        }
    }
}

extension ContactPickerViewController: UISearchResultsUpdating {
    public func updateSearchResults(for searchController: UISearchController) {
        performSearch()
    }
}

extension ContactPickerViewController: OWSTableViewControllerDelegate {
    public func tableViewWillBeginDragging(_ tableView: UITableView) {
        if isBrowsing, tableView === self.tableView, searchController.isActive {
            searchController.isActive = false
        } else {
            searchController.searchBar.resignFirstResponder()
        }
    }
}

extension CNContact {
    @objc
    fileprivate var collationNameSortedByGivenName: String { collationName(sortOrder: .givenName) }

    @objc
    fileprivate var collationNameSortedByFamilyName: String { collationName(sortOrder: .familyName) }

    func collationName(sortOrder: CNContactSortOrder) -> String {
        return (collationContactName(sortOrder: sortOrder) ?? (emailAddresses.first?.value as String?) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func collationContactName(sortOrder: CNContactSortOrder) -> String? {
        let contactNames: [String] = [familyName.nilIfEmpty, givenName.nilIfEmpty].compacted()
        guard !contactNames.isEmpty else {
            return nil
        }
        return ((sortOrder == .familyName) ? contactNames : contactNames.reversed()).joined(separator: " ")
    }
}
