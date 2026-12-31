// SPDX-License-Identifier: AGPL-3.0-only
import UIKit
import SignalServiceKit

private enum WhispPanel: String, Identifiable, CaseIterable {
    case style = "Зовнішність"
    case gallery = "Анімації"
    case achievements = "Досягнення"
    case history = "Історія розвитку"
    case info = "Як працює Whisp"
    case settings = "На цьому пристрої"
    case replay = "Знайомство з Whisp"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .style: return "paintpalette"
        case .gallery: return "play.circle"
        case .achievements: return "rosette"
        case .history: return "clock"
        case .settings: return "slider.horizontal.3"
        case .info: return "info.circle"
        case .replay: return "sparkles"
        }
    }
}

let formNames = ["Народження", "Іскра", "Пробуджена енергія", "Сяйво", "Гармонія", "Особлива форма"]

extension WhispMilestone {
    var title: String {
        switch self {
        case .birth: return "Перше знайомство"
        case .conversation: return "Перша взаємна розмова"
        case .level: return "Перший новий рівень"
        case .call: return "Перший дзвінок"
        case .evolution: return "Перша еволюція"
        case .returnVisit: return "Знову разом"
        case .month: return "Місяць разом"
        case .year: return "Рік разом"
        case .color: return "Нова палітра"
        }
    }
}

private extension WhispMoment {
    var label: String {
        switch kind {
        case .level: return "Рівень \(value)"
        case .evolution: return formNames[WhispRules.forms.firstIndex(of: value) ?? 0]
        case .color: return WhispPalette.get(value).name
        default: return kind.title
        }
    }
}

final class WhispDetail: WhispList {
    private let thread: TSThread
    private let panel: WhispPanel?
    private var model: WhispModel?
    private var enabled = false
    private var cue = WhispCue()
    private var notice: String?
    private var error = false { didSet {
        if error && presentedViewController == nil {
            let alert = UIAlertController(title: "Не вдалося зберегти Whisp", message: "Перевірте доступ до розмови й повторіть спробу.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Закрити", style: .cancel))
            present(alert, animated: true)
        }
    } }
    private var db: any DB { DependenciesBridge.shared.db }
    private var key: String { thread.uniqueId }

    init(thread: TSThread) {
        self.thread = thread
        self.panel = nil
        super.init(nibName: nil, bundle: nil)
    }
    private init(thread: TSThread, panel: WhispPanel) {
        self.thread = thread
        self.panel = panel
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self, selector: #selector(update(_:)), name: WhispRepository.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(update(_:)), name: UIApplication.didBecomeActiveNotification, object: nil)
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refresh(first: model == nil && panel == nil)
        reload()
    }
    @objc private func update(_ note: Notification) {
        guard viewIfLoaded?.window != nil, note.name != WhispRepository.changed || note.object as? String == key else { return }
        refresh(activity: note.userInfo?["activity"] as? Bool == true)
        reload()
    }
    private func open(_ item: WhispPanel) {
        let vc: UIViewController
        switch item {
        case .replay:
            let intro = WhispIntroduction(page: 0, replay: true)
            intro.modalPresentationStyle = .fullScreen
            present(intro, animated: true)
            return
        case .style, .gallery, .info:
            let studio = WhispStudio(value: model, editing: item == .style, guide: item == .info)
            studio.save = { [weak self] style in
                guard let self else { return }
                guard let updated = self.db.write(block: { tx in
                    WhispRepository.update(self.key, tx: tx) { $0.style = style }
                }) else {
                    let alert = UIAlertController(title: "Не вдалося зберегти Whisp", message: nil, preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "Закрити", style: .cancel))
                    self.navigationController?.topViewController?.present(alert, animated: true)
                    return
                }
                self.model = updated
                self.cue = WhispCue(motions: [.colorTransition], replay: true)
                self.navigationController?.popViewController(animated: true)
            }
            vc = studio
        default: vc = WhispDetail(thread: thread, panel: item)
        }
        vc.title = item.rawValue
        vc.hidesBottomBarWhenPushed = true
        navigationController?.pushViewController(vc, animated: true)
    }

    private func row(_ item: WhispPanel) -> Row {
        Row(item.rawValue, icon: item.icon, navigates: true) { [weak self] in self?.open(item) }
    }
    private func toggle(_ title: String, _ path: WritableKeyPath<WhispPreferences,Bool>) -> Row {
        let control = UISwitch()
        control.isOn = model?.preferences[keyPath: path] ?? false
        control.accessibilityLabel = title
        control.addAction(UIAction { [weak self, weak control] _ in
            guard let control else { return }
            self?.change { $0.preferences[keyPath: path] = control.isOn }
        }, for: .valueChanged)
        return Row(title, control: control)
    }

    private func reload() {
        defer { table.reloadData() }
        sections = []
        title = panel?.rawValue ?? model?.style.name ?? "Whisp"
        backdrop.apply(model?.style ?? WhispStyle())
        showHero(panel == nil && model?.preferences.hidden != true)
        if panel == nil { canvas.configure(model.map { WhispPose($0) } ?? WhispPose(), cue) }
        guard let value = model else {
            sections.append((nil, [Row("Whisp у цій розмові", "Він росте від взаємних повідомлень і дзвінків. Якщо зробите паузу, просто засне."),
                Row("Лише на цьому пристрої", "Інші учасники й пов’язані пристрої не бачать цього Whisp.", icon: "iphone")]))
            if !enabled || WhispRepository.mayCreate(thread) {
                let button = whispButton(enabled ? "Створити" : "Увімкнути", primary: true) { [weak self] in
                    guard let self else { return }
                    if self.enabled {
                        self.model = self.db.write { WhispRepository.create(self.key, tx: $0) }
                        if self.model == nil { self.error = true }
                        else { self.cue = WhispCue(motions: [.birth], replay: true) }
                    } else {
                        self.db.write { WhispRepository.enable($0) }
                        self.enabled = true
                        self.cue = WhispCue(motions: [.happy], replay: true)
                    }
                    self.reload()
                }
                button.sizeToFit()
                sections.append((nil,[Row("Whisp", control: button)]))
            } else { sections.append((nil,[Row("Створити Whisp для групи може адміністратор.")])) }
            sections.append((nil,[row(.info)]))
            return
        }
        if value.preferences.hidden {
            sections = [(nil,[Row("Показати Whisp", "Прогрес збережено на цьому пристрої.", icon: "eye") { [weak self] in
                self?.change { $0.preferences.hidden = false }
                self?.cue = WhispCue(motions: [.awakening], replay: true)
                self?.reload()
            }])]
            return
        }
        switch panel {
        case .settings:
            let slider = UISlider()
            slider.value = Float(value.preferences.intensity)
            slider.isContinuous = false
            slider.accessibilityValue = Int((slider.value * 100).rounded()).description + "%"
            slider.accessibilityLabel = "Інтенсивність"
            slider.addAction(UIAction { [weak self,weak slider] _ in
                guard let slider else { return }
                slider.accessibilityValue = Int((slider.value * 100).rounded()).description + "%"
                self?.change { $0.preferences.intensity = Double(round(slider.value*10)/10) }
            }, for: .valueChanged)
            sections = [
                ("Відображення",[toggle("У списку чатів", \.list),toggle("У заголовку розмови", \.header)]),
                ("Взаємодія",[toggle("Реакції на повідомлення", \.reactions),toggle("Тактильний відгук", \.haptic),toggle("Сповіщення про досягнення", \.notices)]),
                ("Ефекти",[Row("Інтенсивність","Нуль вимикає ефекти.",control: slider)]),
                (nil,[Row("Приховати Whisp", "Весь прогрес залишиться на пристрої.", icon: "eye.slash") { [weak self] in
                    self?.change { $0.preferences.hidden = true }
                    self?.navigationController?.popViewController(animated: true)
                }])
            ]
        case .achievements:
            sections = [(nil,WhispMilestone.allCases.map { kind in
                let date = value.history.first { $0.kind == kind }?.date
                return Row(kind.title, date?.formatted(date: .long,time: .omitted) ?? "Ще не отримано", icon: date == nil ? "lock" : "checkmark.seal")
            })]
        case .history:
            sections = [(nil,value.history.sorted { $0.date > $1.date }.map { Row($0.label,$0.date.formatted(date: .long,time: .omitted),icon: "clock") })]
        default:
            let members = WhispRepository.members(thread)
            let count = value.today.number == WhispRules.day(Date()) ? value.today.authors.intersection(members).count : 0
            let required = WhispRules.threshold(members.count)
            let progress = UIProgressView(progressViewStyle: .default)
            progress.accessibilityLabel = "До наступного рівня"
            progress.progressTintColor = WhispPalette.get(value.style.color).light
            progress.setProgress(Float(value.fraction), animated: !UIAccessibility.isReduceMotionEnabled)
            var rows = [Row("Рівень \(value.level) · \(value.total) XP", "До наступного рівня ще \(WhispRules.cost(value.level)-value.xp) XP", control: progress)]
            if let next = (WhispRules.forms + WhispRules.colors).filter({ $0 > value.level }).min() {
                let award = WhispRules.forms.firstIndex(of: next).map { formNames[$0] } ?? WhispPalette.get(WhispRules.colors.firstIndex(of: next) ?? 0).name
                rows.append(Row("На рівні \(next)", award, icon: "sparkles"))
            }
            rows.append(Row("Сьогодні · UTC",count >= required ? "Whisp уже отримав енергію від спілкування." : "Взаємна розмова · \(count) із \(required) учасників",icon:"bubble.left.and.bubble.right"))
            sections = [(notice,rows),(nil,[row(.style),row(.gallery)]),(nil,[row(.achievements),row(.history)]),(nil,[row(.info),row(.settings)])]
        }
    }
    private func change(_ edit: (inout WhispModel) -> Void) {
        if let updated = db.write(block: { WhispRepository.update(key, tx: $0, change: edit) }) {
            model = updated
        } else { error = true }
    }

    private func refresh(first: Bool = false, activity: Bool = false) {
        enabled = db.read { WhispRepository.enabled($0) }
        guard let fresh = db.read(block: { WhispRepository.load(key, tx: $0) }) else {
            if first { cue = WhispCue(motions: [.curious]) }
            return
        }
        if panel != nil { model = fresh; return }
        var value = fresh
        value.anniversaries(at: Date())
        let pending = value.pending
        if !pending.isEmpty || value.history.count != fresh.history.count {
            value = db.write { tx in
                WhispRepository.update(key, tx: tx, notify: false) {
                    $0.anniversaries(at: Date())
                    $0.pending.removeAll { pending.contains($0) }
                }
            } ?? value
        }
        model = value
        if !pending.isEmpty && value.preferences.reactions && !value.preferences.hidden {
            cue = WhispCue(motions: pending.sorted { $0.rawValue < $1.rawValue })
            if value.preferences.notices, let text = value.history.last?.label {
                notice = text
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
                    guard let self, self.notice == text else { return }
                    self.notice = nil
                    self.reload()
                }
            }
        } else if first && value.rest(at: Date()) == .idle { cue = WhispCue(motions: [.curious]) }
        else if activity && value.preferences.reactions { cue = WhispCue(motions: [.messageReaction]) }
    }
}
