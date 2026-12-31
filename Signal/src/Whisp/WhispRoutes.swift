// SPDX-License-Identifier: AGPL-3.0-only
import SignalServiceKit
import SignalUI
import UIKit

extension WhispMotion {
    var title: String {
        switch self {
        case .birth: return "Народження"
        case .idle: return "У спокої"
        case .curious: return "Цікавість"
        case .greeting: return "Привітання"
        case .messageReaction: return "Відгук"
        case .connected: return "Радіє спілкуванню"
        case .happy: return "Радість"
        case .touched: return "Дотик"
        case .relaxed: return "Відпочиває"
        case .sleepy: return "Дрімає"
        case .sleeping: return "Солодко спить"
        case .deepSleep: return "Глибокий сон"
        case .awakening: return "Прокидається"
        case .levelUp: return "Новий рівень"
        case .evolution: return "Еволюція"
        case .colorTransition: return "Зміна кольору"
        case .celebration: return "Святкування"
        case .hidden: return "Приховано"
        }
    }
}

extension ConversationViewController {
    func startWhispHeader() {
        guard WhispRepository.eligible(thread), !threadViewModel.isBlocked, !threadViewModel.hasPendingMessageRequest else {
            if !headerView.whisp.isHidden {
                headerView.whisp.isHidden = true
                headerView.whisp.stop()
                updateBarButtonItems()
            }
            return
        }
        headerView.whisp.openDetail = { [weak self] in
            guard let self else { return }
            self.showWhisp(self.thread)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(whispChanged(_:)), name: WhispRepository.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(whispForeground), name: UIApplication.didBecomeActiveNotification, object: nil)
        updateWhispHeader(visit: true, activity: false)
    }

    func stopWhispHeader() {
        headerView.whisp.stop()
        NotificationCenter.default.removeObserver(self, name: WhispRepository.changed, object: nil)
        NotificationCenter.default.removeObserver(self, name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    @objc private func whispForeground() { updateWhispHeader(visit: true, activity: false) }
    @objc private func whispChanged(_ note: Notification) {
        guard note.object as? String == thread.uniqueId else { return }
        updateWhispHeader(visit: false, activity: note.userInfo?["activity"] as? Bool == true)
    }

    private func updateWhispHeader(visit: Bool, activity: Bool) {
        let key = thread.uniqueId
        let db = DependenciesBridge.shared.db
        let icon = headerView.whisp
        guard let model = db.read(block: { WhispRepository.load(key, tx: $0) }),
              model.preferences.header, !model.preferences.hidden else {
            let wasVisible = !icon.isHidden
            icon.isHidden = true
            icon.stop()
            if wasVisible { updateBarButtonItems() }
            return
        }
        if icon.isHidden {
            icon.isHidden = false
            updateBarButtonItems()
        }
        var events = model.preferences.reactions ? model.pending.sorted { $0.rawValue < $1.rawValue } : []
        if visit && Date().timeIntervalSince(model.lastVisit ?? model.created) > 21600 && model.rest(at: Date()) == .idle {
            events.append(.greeting)
        }
        if activity && model.preferences.reactions && events.isEmpty { events.append(.messageReaction) }
        icon.configure(WhispPose(model), WhispCue(motions: events))
        if visit || !model.pending.isEmpty {
            let visited = Date()
            db.asyncWrite { tx in
                WhispRepository.update(key, tx: tx, notify: false) { value in
                    guard value.id == model.id else { return }
                    if visit { value.lastVisit = visited }
                    guard model.total == value.total else { return }
                    value.pending.removeAll { model.pending.contains($0) }
                }
            }
        }
        if model.preferences.notices && model.pending.contains(.levelUp) {
            UIAccessibility.post(notification: .announcement, argument: "\(model.style.name) · Рівень \(model.level)")
        }
    }
}

extension ConversationSettingsViewController {
    func addWhispSection(to contents: OWSTableContents) {
        let key = thread.uniqueId
        let model = DependenciesBridge.shared.db.read { WhispRepository.load(key, tx: $0) }
        let canCreate = WhispRepository.mayCreate(thread)
        let section = OWSTableSection()
        section.add(OWSTableItem(customCellBlock: {
            let cell = OWSTableItem.newCell()
            cell.accessoryType = .disclosureIndicator
            let title = UILabel()
            title.font = .preferredFont(forTextStyle: .body)
            title.text = model?.style.name ?? "Whisp"
            let caption = UILabel()
            caption.font = .preferredFont(forTextStyle: .subheadline)
            caption.textColor = .secondaryLabel
            for label in [title, caption] {
                label.adjustsFontForContentSizeCategory = true
                label.numberOfLines = 0
            }
            let info = UIStackView(arrangedSubviews: [title, caption])
            info.axis = .vertical
            info.spacing = 4
            let row = UIStackView()
            row.spacing = 12
            row.alignment = .center
            if model?.preferences.hidden != true {
                let icon = WhispCanvas()
                icon.micro = true
                icon.isUserInteractionEnabled = false
                icon.isAccessibilityElement = false
                icon.configure(model.map { WhispPose($0) } ?? WhispPose(), WhispCue())
                row.addArrangedSubview(icon)
                icon.widthAnchor.constraint(equalToConstant: 40).isActive = true
                icon.heightAnchor.constraint(equalToConstant: 40).isActive = true
            }
            row.addArrangedSubview(info)
            if let model {
                let remaining = WhispRules.cost(model.level) - model.xp
                caption.text = "Рівень \(model.level) · До наступного ще \(remaining) XP"
            } else {
                caption.text = canCreate ? "Створити для цієї розмови" : "Про Whisp у групах"
            }
            cell.contentView.addSubview(row)
            row.autoPinEdgesToSuperviewMargins()
            return cell
        }, actionBlock: { [weak self] in
            guard let self else { return }
            self.showWhisp(self.thread)
        }))
        contents.add(section)
    }
}

extension UIViewController {
    fileprivate func showWhisp(_ thread: TSThread) {
        let screen = WhispDetail(thread: thread)
        screen.title = "Whisp"
        screen.navigationItem.largeTitleDisplayMode = .never
        screen.hidesBottomBarWhenPushed = true
        navigationController?.pushViewController(screen, animated: true)
    }
}

@MainActor
private enum WhispLaunchPreview {
    // Temporary preview switch. The saved onboarding state remains authoritative when disabled.
    static let everyLaunch = true
    static var presented = false
}

extension ChatListViewController {
    func presentWhispIfNeeded() {
        guard !WhispLaunchPreview.presented, viewIfLoaded?.window != nil,
              navigationController?.topViewController === self else { return }
        guard UIApplication.shared.applicationState == .active, presentedViewController == nil else { return }
        let (saved, enabled) = DependenciesBridge.shared.db.read { (WhispRepository.page($0), WhispRepository.enabled($0)) }
        guard WhispLaunchPreview.everyLaunch || (0...6).contains(saved) else { return }
        WhispLaunchPreview.presented = true
        let controller = WhispIntroduction(page: WhispLaunchPreview.everyLaunch ? 0 : saved, replay: enabled)
        controller.modalPresentationStyle = .fullScreen
        present(controller, animated: true)
    }
}
