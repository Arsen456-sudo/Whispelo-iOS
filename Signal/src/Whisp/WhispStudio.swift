// SPDX-License-Identifier: AGPL-3.0-only
import UIKit
import SignalServiceKit

final class WhispStudio: WhispList {
    private let value: WhispModel?
    private let editingStyle: Bool
    private let guide: Bool
    private var draft: WhispStyle
    private let nameField = UITextField()
    var save: ((WhispStyle) -> Void)?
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
            sections = [(nil,[Row("Переглянути знайомство",icon:"book",navigates:true) { [weak self] in
                let intro = WhispIntroduction(page:0,replay:true)
                intro.modalPresentationStyle = .fullScreen
                self?.present(intro,animated:true)
            }]), ("Правила", [
                Row("Досвід у цій розмові", "Щодня до 00:00 UTC можна отримати 40 XP. Завдання та кількість потрібних учасників показано на головному екрані Whisp."),
                Row("Палітра й форма", "Коли відкриєте колір, виберіть його для тіла, градієнта або сфери в «Зовнішності». Для автоматичної зміни форми виберіть «За рівнем»."),
                Row("Після перерви", "Прогрес зберігається. Щоб знову розбудити Whisp, обміняйтеся повідомленнями в цій розмові."),
                Row("Приватність", "Прогрес живе на цьому пристрої. Для підрахунку враховуються час і тип подій, ідентифікатори учасників та повідомлень. Текст і вміст медіа не аналізуються.")
            ])]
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
        }
    }
}
