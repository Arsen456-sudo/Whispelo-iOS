// SPDX-License-Identifier: AGPL-3.0-only
import UIKit
import SignalServiceKit

private enum WhispPanel: String, Identifiable, CaseIterable {
    case style = "Зовнішність"
    case achievements = "Досягнення"
    case history = "Історія розвитку"
    case info = "Як працює Whisp"
    case settings = "На цьому пристрої"
    case replay = "Знайомство з Whisp"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .style: return "paintpalette"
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
    private var midnight: Timer?
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        scheduleReset()
    }
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        midnight?.invalidate()
        midnight = nil
    }
    private func scheduleReset() {
        midnight?.invalidate()
        let reset = Date(timeIntervalSince1970: Double(WhispRules.day(Date()) + 1) * 86400)
        let timer = Timer(fireAt: reset, interval: 0, target: self, selector: #selector(dayChanged(_:)), userInfo: nil, repeats: false)
        RunLoop.main.add(timer, forMode: .common)
        midnight = timer
    }
    @objc private func dayChanged(_ timer: Timer) {
        guard viewIfLoaded?.window != nil else { return }
        refresh()
        reload()
        scheduleReset()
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
        case .style, .info:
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
        showGoal(nil)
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
                let event = value.history.first { $0.kind == kind }
                let date = event?.date.formatted(date: .long, time: .omitted)
                let hint = event.map { self.earned($0) } ?? self.requirement(kind, value)
                return Row(kind.title, [date, hint].compactMap { $0 }.joined(separator: "\n"),
                           icon: event == nil ? "lock" : "checkmark.seal.fill")
            })]
        case .history:
            sections = [(nil,value.history.sorted { $0.date > $1.date }.map { Row($0.label,$0.date.formatted(date: .long,time: .omitted),icon: "clock") })]
        default:
            showGoal(levelGoal(value))
            sections = [(notice ?? "Завдання на сьогодні", daily(value)),
                        (nil, [row(.style), row(.achievements), row(.history)]),
                        (nil, [row(.info), row(.settings)])]
        }
    }

    private func earned(_ moment: WhispMoment) -> String {
        switch moment.kind {
        case .birth: return "Створено Whisp і відкрито чотири стартові кольори."
        case .conversation: return "Ви вперше виконали завдання «Розмова» й отримали 20 XP."
        case .level: return "Ви набрали 40 XP та перейшли на рівень 2."
        case .call: return "Ви завершили перший спільний дзвінок і отримали 10 XP."
        case .evolution: return "Відкрито форму «\(moment.label)». Виберіть її в «Зовнішності»."
        case .color: return "Відкрито колір «\(moment.label)» для тіла, градієнта й сфери."
        case .returnVisit: return "Ви відновили розмову після перерви щонайменше на сім діб."
        case .month, .year: return "Відзнаку за час разом додано до історії Whisp."
        }
    }

    private func requirement(_ kind: WhispMilestone, _ value: WhispModel) -> String {
        let required = WhispRules.threshold(WhispRepository.members(thread).count)
        switch kind {
        case .birth: return "Whisp з’явився в цій розмові. Доступні чотири стартові кольори."
        case .conversation: return "За одну добу UTC щонайменше \(required) різних учасників мають надіслати по повідомленню. Це дає 20 XP."
        case .call: return "Завершіть дзвінок із співрозмовником у цьому чаті. Перший за добу дає 10 XP."
        case .level: return "Наберіть перші 40 XP, щоб перейти на рівень 2 та відкрити колір «\(WhispPalette.get(4).name)»."
        case .evolution: return "На рівні 5 відкриється форма «\(formNames[1])». Її можна вибрати в «Зовнішності»."
        case .color: return "Перший додатковий колір відкривається на рівні 2. Застосуйте його до тіла, градієнта або сфери."
        case .returnVisit: return "Після семи повних діб без взаємної розмови знову обміняйтеся повідомленнями. Отримаєте відзнаку в історії."
        case .month, .year:
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
            let due = calendar.date(byAdding: .month, value: kind == .month ? 1 : 12, to: value.created) ?? value.created
            return "Відзнака за час разом з’явиться автоматично \(due.formatted(date: .long, time: .shortened)). Щодня писати не потрібно."
        }
    }

    private func daily(_ value: WhispModel) -> [Row] {
        let members = WhispRepository.members(thread)
        let required = WhispRules.threshold(members.count)
        let day = WhispRules.day(Date())
        let today = value.today.number == day ? value.today : nil
        let reset = Date(timeIntervalSince1970: Double(day + 1) * 86400)
        func task(_ title: String, _ text: String, _ authors: Set<String>, _ done: Bool, _ xp: Int) -> Row {
            let count = authors.intersection(members).count
            let action = authors.contains("me") ? "Ваша частина виконана. Залишилося дочекатися інших учасників." : text
            let progress = "Учасників \(min(count, required)) із \(required). "
            return Row("\(title) · +\(xp) XP", done ? "Виконано, досвід зараховано." : progress + action,
                       icon: done ? "checkmark.circle.fill" : "circle")
        }
        let called = today?.call == true
        return [
            Row("Зараховано \(today?.points ?? 0) із 40 XP", "Кожна дія дає досвід раз на добу. Нові завдання о \(reset.formatted(date: .omitted, time: .shortened)) за місцевим часом (00:00 UTC).", icon: "clock"),
            task("Розмова", "Надішліть по одному повідомленню в цей чат.", today?.authors ?? [], today?.mutual == true, 20),
            task("Продовження", "Надішліть щонайменше по два повідомлення за сьогодні.", today?.second ?? [], today?.extra == true, 5),
            task("Обмін медіа", "Надішліть по фото або відео в цю розмову.", today?.media ?? [], today?.exchanged == true, 5),
            Row("Дзвінок · +10 XP", called ? "Дзвінок завершено, досвід зараховано." : "Зателефонуйте в цьому чаті. Досвід нарахується після завершення розмови з іншим учасником.",
                icon: called ? "checkmark.circle.fill" : "phone"),
        ]
    }

    private func levelGoal(_ value: WhispModel) -> UIView {
        let level = value.level
        let cost = WhispRules.cost(level)
        let next = (WhispRules.forms + WhispRules.colors).filter { $0 > level }.min()
        let heading = whispLabel(.headline)
        heading.text = "До рівня \(level + 1) ще \(cost - value.xp) XP"
        let reward = whispLabel(.subheadline)
        reward.textColor = UIColor(white: 0.86, alpha: 1)
        if let next {
            var unlocks = [String]()
            if let form = WhispRules.forms.firstIndex(of: next) { unlocks.append("форму «\(formNames[form])»") }
            if let color = WhispRules.colors.firstIndex(of: next) { unlocks.append("колір «\(WhispPalette.get(color).name)»") }
            let remaining = (level..<next).reduce(-value.xp) { $0 + WhispRules.cost($1) }
            let distance = next == level + 1 ? "" : " Ще \(remaining) XP до нагороди."
            reward.text = "Рівень \(next) відкриє " + unlocks.joined(separator: " і ") + "." + distance
        } else {
            reward.text = "Усі форми й кольори відкрито. Наступний рівень додасть запис в історію."
        }
        let ring = WhispLevelRing(value)
        let numbers = whispLabel(.caption1)
        numbers.text = "\(value.xp) / \(cost) XP   ·   За весь час \(value.total) XP"
        let labels = UIStackView(arrangedSubviews: [heading, reward, numbers])
        labels.axis = .vertical
        labels.spacing = 6
        let vertical = traitCollection.preferredContentSizeCategory.isAccessibilityCategory || view.bounds.width < 350
        for label in [heading, reward, numbers] { label.textAlignment = vertical ? .center : .natural }
        let stack = UIStackView(arrangedSubviews: [ring, labels])
        stack.axis = vertical ? .vertical : .horizontal
        stack.spacing = 14
        stack.alignment = .center
        if vertical { labels.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        return stack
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


private final class WhispLevelRing: UIView {
    init(_ value: WhispModel) {
        super.init(frame: .zero)
        widthAnchor.constraint(equalToConstant: 76).isActive = true
        heightAnchor.constraint(equalToConstant: 76).isActive = true
        let path = UIBezierPath(arcCenter: CGPoint(x: 38, y: 38), radius: 33,
                                startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: true)
        for filled in [false, true] {
            let arc = CAShapeLayer()
            arc.path = path.cgPath
            arc.fillColor = nil
            arc.lineWidth = 6
            arc.lineCap = .round
            arc.strokeColor = (filled ? WhispPalette.get(value.style.color).light : UIColor.white.withAlphaComponent(0.14)).cgColor
            arc.strokeEnd = filled ? CGFloat(value.fraction) : 1
            layer.addSublayer(arc)
        }
        let number = UILabel(frame: CGRect(x: 10, y: 10, width: 56, height: 56))
        number.font = .monospacedDigitSystemFont(ofSize: 24, weight: .bold)
        number.adjustsFontSizeToFitWidth = true
        number.textAlignment = .center
        number.text = String(value.level)
        addSubview(number)
        isAccessibilityElement = true
        accessibilityLabel = "Рівень \(value.level)"
        accessibilityValue = "\(Int(value.fraction * 100))%"
    }
    required init?(coder: NSCoder) { nil }
}
