//
// Copyright 2023 Signal Messenger, LLC
// SPDX-License-Identifier: AGPL-3.0-only
//

import SignalServiceKit
import SignalUI

/// Hosts a native segmented control in a navigation title slot.
final class HomeSegmentedTitleView: UIView {
    private let control: UISegmentedControl
    var preferredWidth: CGFloat? {
        didSet {
            if oldValue != preferredWidth { invalidateIntrinsicContentSize() }
        }
    }

    init(control: UISegmentedControl, controlHeight: CGFloat?) {
        self.control = control
        super.init(frame: CGRect(x: 0, y: 0, width: max(0, control.intrinsicContentSize.width), height: 44))
        addSubview(control)
        control.autoPinWidthToSuperview()
        control.autoVCenterInSuperview()
        if let controlHeight {
            control.autoSetDimension(.height, toSize: controlHeight)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: preferredWidth ?? control.intrinsicContentSize.width, height: 44)
    }
}

protocol HomeTabViewController: UIViewController {
    var tableView: UITableView { get }
    func focusHomeTabSearch()

    // Split view controller will call this method whenever it transitions
    // in and out of collapsed state so that view controller could
    // update appearance for the navigation bar's settings button.
    func updateSettingsBarButtonItem()
}

extension HomeTabViewController {

    func configureHomeBottomEdge() {
        if #available(iOS 26, *) {
            setContentScrollView(tableView, for: .bottom)
            tableView.bottomEdgeEffect.style = .soft
        }
    }

    var homeTabBarController: HomeTabBarController? {
        tabBarController as? HomeTabBarController
    }

    func focusHomeTabSearch() {
        navigationItem.searchController?.searchBar.becomeFirstResponder()
    }

    func scrollToTop(animated: Bool) {
        let targetContentOffsetY = -tableView.adjustedContentInset.top
        tableView.setContentOffset(
            CGPoint(
                x: tableView.contentOffset.x,
                y: targetContentOffsetY,
            ),
            animated: animated,
        )
    }

    // Settings navigation bar button item has a fixed appearance on legacy iOS versions.
    // This property is how split view controller checks if reload of the Settings button
    // is necessary when transitioning between expanded and collapsed states.
    var isSettingsButtonAppearanceFixed: Bool {
        // Use different sizes and offsets in iOS 26.x only,
        // where side bar in expanded split view controller is a bit odd.
        if #available(iOS 27, *) { return true }
        if #available(iOS 26, *) { return false }
        return true
    }

    @MainActor
    func createProfileBarButtonItem(
        databaseStorage: SDSDatabaseStorage,
        badgeColor: UIColor? = nil,
        showProfile: @escaping () -> Void,
    ) -> UIBarButtonItem {

        let isCompactAvatar: Bool
        if #available(iOS 26, *) {
            isCompactAvatar = !isSettingsButtonAppearanceFixed && splitViewController?.isCollapsed == false
        } else {
            isCompactAvatar = true
        }

        let sizeClass: ConversationAvatarView.Configuration.SizeClass = isCompactAvatar ? .customDiameter(26) : .customDiameter(34)
        let diameter = CGFloat(sizeClass.diameter)
        let avatarView = ConversationAvatarView(sizeClass: sizeClass, localUserDisplayMode: .asUser, useAutolayout: false)
        avatarView.frame = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        databaseStorage.read { transaction in
            avatarView.update(transaction) { config in
                guard let localIdentifiers = DependenciesBridge.shared.tsAccountManager.localIdentifiers(tx: transaction) else { return }
                config.dataSource = .address(localIdentifiers.aciAddress)
                config.applyConfigurationSynchronously()
            }
        }
        avatarView.setNeedsLayout()
        avatarView.layoutIfNeeded()

        let scale = max(1, traitCollection.displayScale)
        let image = if avatarView.primaryImage != nil {
            avatarView.renderAsImage(opaque: false, scale: scale)
        } else {
            UIImage(systemName: "person.crop.circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: diameter))
                ?? UIImage()
        }
        let item: UIBarButtonItem
        if #available(iOS 26, *) {
            item = .button(image: image.withRenderingMode(.alwaysOriginal), action: showProfile)
            if let badgeColor {
                var badge = UIBarButtonItem.Badge.indicator()
                badge.backgroundColor = badgeColor
                item.badge = badge
            }
        } else {
            let legacyImage: UIImage
            if let badgeColor {
                let format = UIGraphicsImageRendererFormat()
                format.scale = scale
                legacyImage = UIGraphicsImageRenderer(size: image.size, format: format).image { renderer in
                    image.draw(at: .zero)
                    let dot = CGRect(x: image.size.width - 7, y: 1, width: 6, height: 6)
                    renderer.cgContext.setFillColor(badgeColor.cgColor)
                    renderer.cgContext.fillEllipse(in: dot)
                }
            } else {
                legacyImage = image
            }
            item = .button(image: legacyImage.withRenderingMode(.alwaysOriginal), action: showProfile)
        }
        #if !WHISPELO_SDK26
        if #available(iOS 27.1, *) {
            item.axisBehavior = .verticalPreferred
        }
        #endif
        item.accessibilityLabel = OWSLocalizedString("PROFILE_VIEW_TITLE", comment: "Title for the profile view.")
        return item
    }
}
