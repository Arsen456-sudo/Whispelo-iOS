// SPDX-License-Identifier: AGPL-3.0-only
import UIKit
import SignalServiceKit

extension WhispMotion {
    var explanation: String {
        switch self {
        case .birth: return "Зі сфери з’являється Вісп."
        case .idle: return "Між подіями він дихає й озирається."
        case .curious: return "Коли ви відкриваєте меню, Вісп нахиляється й придивляється."
        case .greeting: return "Після кількох годин поза чатом махає відростком."
        case .messageReaction: return "Вісп повертається до бульбашки нового повідомлення."
        case .connected: return "Дві точки зустрічаються, коли ви обмінюєтеся повідомленнями."
        case .happy: return "Іноді просто підстрибує від радості."
        case .touched: return "Реагує на дотик. Дотики не дають досвіду."
        case .relaxed: return "Після паузи в меню прикриває очі."
        case .sleepy: return "Після доби тиші починає позіхати."
        case .sleeping: return "За три доби засинає. Досвід зберігається."
        case .deepSleep: return "Після тижня відпочинку тихо дихає."
        case .awakening: return "Нова взаємна розмова будить Whisp."
        case .levelUp: return "Коли досвіду достатньо, Вісп підстрибує вгору."
        case .evolution: return "На рівнях 5, 10, 25, 50 і 100 змінюється форма."
        case .colorTransition: return "Палітра змінює освітлення й матеріал тіла."
        case .celebration: return "Відзначає річницю чи повернення після перерви."
        case .hidden: return "Коли ви приховуєте Whisp, він зберігає прогрес."
        }
    }
}

final class WhispStudio: WhispList {
    private let value: WhispModel?
    private let editingStyle: Bool
    private let guide: Bool
    private var draft: WhispStyle
    private let nameField = UITextField()
    private var selected: WhispMotion = .idle
    var save: ((WhispStyle) -> Void)?
    private let examples: [(WhispMotion, String)] = [
        (.birth, "Whisp живе у конкретній розмові. Це локальна версія без синхронізації з друзями чи іншими пристроями."),
        (.connected, "За взаємну розмову ви отримуєте 20 XP, за обмін медіа — 5 XP, за дзвінок — 10 XP і за повторний обмін — ще 5 XP. Кожна нагорода доступна раз на добу за UTC."),
        (.happy, "У групі з трьох достатньо двох учасників, з чотирьох чи п’яти — трьох, до десяти — чотирьох. У більших групах достатньо від п’яти до десяти."),
        (.evolution, "Рівні відкривають палітри й форми. У розділі зовнішності можна побачити умови для кожного кольору."),
        (.sleeping, "Без взаємної розмови Whisp засинає. Навіть після довгої паузи всі рівні й кольори залишаються."),
        (.awakening, "Взаємна розмова пробуджує Whisp. Писати щодня не потрібно."),
        (.touched, "Для розвитку потрібні час і тип події та ідентифікатори учасників і повідомлень. Текст, фото й аудіо до системи досвіду не потрапляють.")
    ]

    init(value: WhispModel?, editing: Bool, guide: Bool) {
        self.value = value
        self.draft = value?.style ?? WhispStyle()
        self.editingStyle = editing
        self.guide = guide
        super.init(nibName: nil, bundle: nil)
        pinned = true
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        canvas.preview = true
        if editingStyle {
            nameField.font = .preferredFont(forTextStyle: .body)
            nameField.adjustsFontForContentSizeCategory = true
            nameField.clearButtonMode = .whileEditing
            nameField.text = draft.name
            nameField.placeholder = "Whisp"
            nameField.accessibilityLabel = "Ім’я"
            nameField.textAlignment = .right
            nameField.returnKeyType = .done
            nameField.addAction(UIAction { [weak self] _ in self?.updateName() }, for: .editingChanged)
            nameField.addAction(UIAction { [weak self] _ in self?.view.endEditing(true) }, for: .editingDidEndOnExit)
            navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Зберегти", style: .done, target: self, action: #selector(commit))
        }
        rebuild()
        play(.idle)
    }
    private func updateName() {
        guard nameField.markedTextRange == nil else { return }
        let text = nameField.text ?? ""
        if text.count > 32 { nameField.text = String(text.prefix(32)) }
        draft.name = (nameField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        navigationItem.rightBarButtonItem?.isEnabled = !draft.name.isEmpty && draft != value?.style
    }
    @objc private func commit() {
        updateName()
        if !draft.name.isEmpty { save?(draft) }
    }
    private func play(_ motion: WhispMotion) {
        selected = motion
        var pose = value.map { WhispPose($0) } ?? WhispPose()
        if !editingStyle && motion == .colorTransition { draft.color = (draft.color+1)%WhispPalette.all.count }
        pose.style = draft
        pose.rest = motion.duration == 0 && motion != .hidden ? motion : .idle
        if draft.form >= 0 { pose.form = draft.form }
        else { pose.form = WhispRules.forms.lastIndex { $0 <= (value?.level ?? 1) } ?? 0 }
        if !editingStyle && motion == .evolution { pose.form = min(5,pose.form+1) }
        backdrop.apply(draft)
        canvas.configure(pose,WhispCue(motions:[motion],replay:true))
    }
    private func picker(_ title: String, choices: [String], levels: [Int], index: Int, auto: String? = nil, change: @escaping (Int) -> Void) -> Row {
        let button = UIButton(type: .system)
        let current = choices.indices.contains(index) ? choices[index] : (auto ?? title)
        var config = UIButton.Configuration.plain()
        config.title = current
        config.image = UIImage(systemName: "chevron.up.chevron.down")
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .caption2)
        config.imagePlacement = .trailing
        config.imagePadding = 6
        config.titleLineBreakMode = .byWordWrapping
        config.contentInsets = .zero
        button.configuration = config
        button.tintColor = .white
        button.accessibilityLabel = title
        button.accessibilityValue = current
        button.contentHorizontalAlignment = .trailing
        button.titleLabel?.numberOfLines = 0
        button.titleLabel?.lineBreakMode = .byWordWrapping
        button.showsMenuAsPrimaryAction = true
        let first = auto == nil ? 0 : -1
        let items: [UIAction] = (first..<choices.count).map { i in
            let locked = i >= 0 && levels[i] > (value?.level ?? 1)
            let text = i < 0 ? (auto ?? title) : choices[i]
            let label = locked ? "\(text) · рівень \(levels[i])" : text
            let action = UIAction(title: label, image: locked ? UIImage(systemName:"lock") : nil,
                                  attributes: locked ? .disabled : [], state: i == index ? .on : .off) { [weak self] _ in
                change(i)
                self?.rebuild()
            }
            if i >= 0 && choices.count == WhispPalette.all.count && !locked {
                action.image = UIImage(systemName: "circle.fill")?.withTintColor(WhispPalette.get(i).body, renderingMode: .alwaysOriginal)
            }
            return action
        }
        button.menu = UIMenu(children: items)
        return Row(title,control:button)
    }
    private func rebuild() {
        defer { table.reloadData() }
        if guide {
            let rows = examples.map { entry in
                Row(entry.0.title,entry.1,icon:"play.circle") { [weak self] in self?.play(entry.0) }
            }
            sections = [(nil,[Row("Переглянути знайомство",icon:"book",navigates:true) { [weak self] in
                let intro = WhispIntroduction(page:0,replay:true)
                intro.modalPresentationStyle = .fullScreen
                self?.present(intro,animated:true)
            }]),("Приклади",rows)]
        } else if editingStyle {
            let names = WhispPalette.all.map { $0.name }
            let levels = WhispRules.colors
            let body = picker("Колір", choices:names,levels:levels,index:draft.color) { [weak self] i in
                self?.draft.color = i
                self?.play(.colorTransition)
            }
            let blend = picker("Градієнт",choices:names,levels:levels,index:draft.blend,auto:"З палітри") { [weak self] i in
                self?.draft.blend = i
                self?.play(.colorTransition)
            }
            let orb = picker("Сфера",choices:names,levels:levels,index:draft.orb,auto:"З палітри") { [weak self] i in
                self?.draft.orb = i
                self?.play(.colorTransition)
            }
            let form = picker("Форма",choices:formNames,levels:WhispRules.forms,index:draft.form,auto:"За рівнем") { [weak self] i in
                self?.draft.form = i
                self?.play(.evolution)
            }
            let atmosphere = picker("Атмосфера",choices:["Тиша","Сяйво","Потік"],levels:[1,1,1],index:draft.atmosphere) { [weak self] i in
                self?.draft.atmosphere = i
                self?.play(.happy)
            }
            sections = [(nil,[Row("Ім’я",control:nameField)]),("Палітра",[body,blend,orb]),("Образ",[form,atmosphere])]
            updateName()
        } else {
            func group(_ motions: [WhispMotion]) -> [Row] {
                motions.map { motion in
                    Row(motion.title,motion.explanation,icon:selected == motion ? "arrow.clockwise.circle" : "play.circle") { [weak self] in
                        self?.play(motion)
                        self?.rebuild()
                    }
                }
            }
            sections = [
                ("Спілкування",group([.greeting,.curious,.touched,.messageReaction,.connected,.happy])),
                ("Розвиток",group([.birth,.colorTransition,.levelUp,.evolution,.celebration])),
                ("Відпочинок",group([.idle,.relaxed,.sleepy,.sleeping,.deepSleep,.awakening,.hidden]))
            ]
        }
    }
}
