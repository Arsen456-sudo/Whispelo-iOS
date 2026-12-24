//
// SPDX-License-Identifier: AGPL-3.0-only
//

import ContactsUI
import SignalServiceKit
import SignalUI
import UIKit

final class HomeContactsViewController: ContactPickerViewController, HomeTabViewController {
    init() {
        super.init(allowsMultipleSelection: false, subtitleCellType: .phoneNumber, isBrowsing: true)
        delegate = self
        navigationItem.title = HomeTabBarController.Tabs.contacts.title
        navigationItem.largeTitleDisplayMode = .always
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        defer { configureHomeBottomEdge() }
        updateSettingsBarButtonItem()
        NotificationCenter.default.addObserver(
            self, selector: #selector(contactsChanged), name: .CNContactStoreDidChange, object: nil,
        )
        reloadContacts()
    }

    @objc
    private nonisolated func contactsChanged() {
        Task { @MainActor [weak self] in
            self?.reloadContacts()
        }
    }

    override func appWillEnterForeground() {
        super.appWillEnterForeground()
        if isViewLoaded { reloadContacts() }
    }

    func updateSettingsBarButtonItem() {
        navigationItem.leftBarButtonItem = createProfileBarButtonItem(
            databaseStorage: SSKEnvironment.shared.databaseStorageRef,
        ) { [weak self] in self?.homeTabBarController?.showProfile() }
    }

    func focusHomeTabSearch() {
        guard let searchController = navigationItem.searchController else { return }
        guard searchController.searchBar.isUserInteractionEnabled else {
            scrollToTop(animated: !UIAccessibility.isReduceMotionEnabled)
            return
        }
        searchController.searchBar.becomeFirstResponder()
    }
}

extension HomeContactsViewController: ContactPickerDelegate {
    func contactPickerDidCancel(_: ContactPickerViewController) {}

    func contactPicker(_: ContactPickerViewController, didSelectMultiple contacts: [SystemContact]) {}

    func contactPicker(_: ContactPickerViewController, shouldSelect contact: SystemContact) -> Bool { true }

    func contactPicker(_: ContactPickerViewController, didSelect contact: SystemContact) {
        let store = CNContactStore()
        let keys = [CNContactViewController.descriptorForRequiredKeys()]
        guard let systemContact = try? store.unifiedContact(withIdentifier: contact.cnContactId, keysToFetch: keys) else {
            reloadContacts()
            return
        }
        let controller = CNContactViewController(for: systemContact)
        controller.contactStore = store
        controller.allowsEditing = false
        showDetailViewController(controller, sender: self)
    }
}
