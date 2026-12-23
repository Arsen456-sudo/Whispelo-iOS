//
// Copyright 2020 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import SafariServices
import SignalServiceKit
import SignalUI

final class HelpViewController: OWSTableViewController2 {

    override func viewDidLoad() {
        super.viewDidLoad()
        updateTableContents()
    }

    private func updateTableContents() {
        title = OWSLocalizedString("ABOUT_SECTION_TITLE", comment: "About the application")
        let section = OWSTableSection()
        section.headerTitle = "Whispelo"
        section.footerTitle = OWSLocalizedString("ABOUT_SECTION_FOOTER", comment: "Copyright and license for the fork.")
        section.add(.copyableItem(label: OWSLocalizedString("SETTINGS_VERSION", comment: ""), value: AppVersionImpl.shared.prettyAppVersion))
        let project = "https://github.com/Arsen456-sudo/Whispelo-iOS"
        let revision = Bundle.main.object(forInfoDictionaryKey: "WhispeloSourceRevision") as? String ?? "main"
        let links = [
            ("Whispelo · GitHub", project + "/tree/" + revision),
            ("GNU AGPLv3", project + "/blob/" + revision + "/LICENSE"),
            ("Signal iOS · GitHub", "https://github.com/signalapp/Signal-iOS"),
            (OWSLocalizedString("SETTINGS_LEGAL_TERMS_CELL", comment: "") + " · Signal", TSConstants.legalTermsUrl.absoluteString),
        ]
        for (label, link) in links {
            section.add(.disclosureItem(withText: label, actionBlock: { [weak self] in
                guard let url = URL(string: link) else { return }
                self?.present(SFSafariViewController(url: url), animated: true)
            }))
        }
        let contents = OWSTableContents()
        contents.add(section)
        self.contents = contents
    }
}
