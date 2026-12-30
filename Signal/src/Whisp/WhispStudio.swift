// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI
import SignalServiceKit

struct WhispEditor: View {
    let value: WhispModel
    let save: (WhispStyle) -> Void
    @State private var draft: WhispStyle
    @State private var cue = WhispCue()

    init(value: WhispModel, save: @escaping (WhispStyle) -> Void) {
        self.value = value
        self.save = save
        _draft = State(initialValue: value.style)
    }

    private var preview: WhispPose {
        var copy = value
        copy.style = draft
        return WhispPose(copy)
    }

    private func colors(_ title: String, _ selection: Binding<Int>) -> some View {
        Picker(title, selection: selection) {
            Text("З палітри").tag(-1)
            ForEach(WhispPalette.all.indices, id: \.self) { i in
                if WhispRules.colors[i] <= value.level { Text(WhispPalette.get(i).name).tag(i) }
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            WhispCharacter(pose: preview, cue: cue).frame(maxHeight: 190)
            Form {
                TextField("Ім’я", text: $draft.name)
                Section("Палітра") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84))], spacing: 14) {
                        ForEach(WhispPalette.all.indices, id: \.self) { i in
                            let p = WhispPalette.get(i)
                            let locked = WhispRules.colors[i] > value.level
                            Button {
                                draft.color = i
                                cue = WhispCue(motions: [.colorTransition])
                            } label: {
                                VStack {
                                    Circle().fill(LinearGradient(colors: [Color(uiColor: p.light), Color(uiColor: p.body), Color(uiColor: p.shade)],
                                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                                        .frame(width: 44,height: 44)
                                        .overlay(Image(systemName: locked ? "lock.fill" : "checkmark")
                                            .foregroundColor(.white).opacity(locked || i == draft.color ? 1 : 0))
                                    Text(p.name)
                                    if locked { Text("Рівень \(WhispRules.colors[i])").foregroundColor(.secondary) }
                                }.font(.caption).multilineTextAlignment(.center)
                            }.buttonStyle(.plain).disabled(locked)
                            .accessibilityAddTraits(i == draft.color ? .isSelected : [])
                        }
                    }
                }
                Section {
                    colors("Градієнт", $draft.blend)
                    colors("Сфера", $draft.orb)
                    Picker("Форма", selection: $draft.form) {
                        Text("За рівнем").tag(-1)
                        ForEach(WhispRules.forms.indices, id: \.self) { i in
                            if WhispRules.forms[i] <= value.level { Text(formNames[i]).tag(i) }
                        }
                    }
                    Picker("Атмосфера", selection: $draft.atmosphere) {
                        Text("Тиша").tag(0)
                        Text("Сяйво").tag(1)
                        Text("Потік").tag(2)
                    }
                }
                Button("Зберегти зміни") {
                    draft.name = String(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
                    save(draft)
                }.disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft == value.style)
            }
        }
    }
}

extension WhispMotion {
    var explanation: String {
        switch self {
        case .birth: return "Під час створення сфера розгортається у Whisp."
        case .idle: return "Між подіями він дихає й озирається."
        case .curious: return "Коли ви заходите до меню, Whisp придивляється."
        case .greeting: return "Після кількох годин поза чатом махає відростком."
        case .messageReaction: return "Легкий імпульс після нового повідомлення."
        case .connected: return "Взаємна розмова піднімає його в повітря."
        case .happy: return "Іноді просто підстрибує від радості."
        case .touched: return "Реагує на дотик. Дотики не дають досвіду."
        case .relaxed: return "Після паузи в меню прикриває очі."
        case .sleepy: return "Після доби тиші починає позіхати."
        case .sleeping: return "За три доби засинає. Досвід зберігається."
        case .deepSleep: return "Після тижня відпочинку тихо дихає."
        case .awakening: return "Нова взаємна розмова будить Whisp."
        case .levelUp: return "Коли вистачає досвіду, сфера випускає хвилю."
        case .evolution: return "На рівнях 5, 10, 25, 50 і 100 змінюється форма."
        case .colorTransition: return "Палітра змінює освітлення й матеріал тіла."
        case .celebration: return "Відзначає річницю чи повернення після перерви."
        case .hidden: return "Коли ви приховуєте Whisp, він зберігає прогрес."
        }
    }
}

struct WhispGallery: View {
    let value: WhispModel
    @State private var preview = WhispPose()
    @State private var cue = WhispCue()
    @State private var selected = WhispMotion.idle
    var body: some View {
        VStack {
            WhispCharacter(pose: preview, cue: cue).frame(maxHeight: 226)
            List(WhispMotion.allCases.filter { $0 != .hidden }, id: \.self) { motion in
                Button {
                    selected = motion
                    var pose = WhispPose(value)
                    pose.rest = motion.duration == 0 ? motion : .idle
                    if motion == .evolution { pose.form = min(5, value.form + 1) }
                    if motion == .colorTransition { pose.style.color = (preview.style.color + 1) % WhispPalette.all.count }
                    preview = pose
                    cue = WhispCue(motions: [motion], replay: true)
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: selected == motion ? "arrow.clockwise" : "play.circle")
                        VStack(alignment: .leading, spacing: 4) {
                            Text(motion.title).font(.headline)
                            Text(motion.explanation).font(.subheadline).foregroundColor(.secondary)
                        }
                    }.padding(.vertical, 4)
                }
            }
        }.onAppear { preview = WhispPose(value); preview.rest = .idle }
    }
}

struct WhispGuide: View {
    let replay: () -> Void
    @State private var cue = WhispCue()
    private let examples: [(WhispMotion, String)] = [
        (.birth, "Whisp живе у конкретній розмові. Це локальна версія без синхронізації з друзями чи іншими пристроями."),
        (.connected, "По повідомленню від кожного з двох дає 20 XP на добу UTC. Обмін медіа додає 5, завершений дзвінок 10, ще один обмін 5."),
        (.happy, "У групі з трьох достатньо двох учасників, з чотирьох чи п’яти — трьох, до десяти — чотирьох. У більших групах достатньо від п’яти до десяти."),
        (.evolution, "Рівні відкривають палітри й форми. У розділі зовнішності можна побачити умови для кожного кольору."),
        (.sleeping, "Без взаємної розмови Whisp засинає. Навіть після довгої паузи всі рівні й кольори залишаються."),
        (.awakening, "Взаємна розмова пробуджує Whisp. Писати щодня не потрібно."),
        (.touched, "Для розвитку потрібні час і тип події та ідентифікатори учасників і повідомлень. Текст, фото й аудіо до системи досвіду не потрапляють.")
    ]
    @State private var pose = WhispPose()
    var body: some View {
        VStack {
            WhispCharacter(pose: pose, cue: cue).frame(maxHeight: 164)
            List {
                ForEach(examples.indices, id: \.self) { i in
                    Button {
                        let motion = examples[i].0
                        pose.rest = motion.duration == 0 ? motion : .idle
                        cue = WhispCue(motions: [motion], replay: true)
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "play.circle")
                            Text(examples[i].1).foregroundColor(.primary).font(.callout)
                        }.padding(.vertical, 6)
                    }
                }
                Button("Переглянути знайомство", action: replay)
            }
        }
    }
}
