// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI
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

struct WhispDetail: View {
    let thread: TSThread
    @State private var model: WhispModel?
    @State private var enabled = false
    @State private var panel: WhispPanel?
    @State private var cue = WhispCue()
    @State private var error = false
    @State private var notice: String?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    private var db: any DB { DependenciesBridge.shared.db }
    private var key: String { thread.uniqueId }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if let model {
                    if model.preferences.hidden {
                        Text("Whisp приховано на цьому пристрої. Досвід збережено.")
                        Button("Показати Whisp") { change { $0.preferences.hidden = false } }
                            .buttonStyle(.borderedProminent)
                    } else {
                        hero(model)
                        progress(model)
                        actions
                    }
                } else {
                    creation
                }
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 32)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemBackground))
        .onAppear { refresh(first: true) }
        .onChange(of: phase) { if $0 == .active { refresh() } }
        .onReceive(NotificationCenter.default.publisher(for: WhispRepository.changed)) { note in
            guard note.object as? String == key else { return }
            refresh(activity: note.userInfo?["activity"] as? Bool == true)
        }
        .sheet(item: $panel) { item in
            if item == .replay {
                WhispIntroduction(page: 0, replay: true)
            } else {
                NavigationView {
                    panelContent(item)
                        .navigationTitle(item.rawValue)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(item == .style ? "Скасувати" : "Готово") { panel = nil }
                            }
                        }
                }.navigationViewStyle(.stack)
            }
        }
        .alert("Не вдалося зберегти Whisp", isPresented: $error) {
            Button("Закрити", role: .cancel) {}
        } message: { Text("Перевірте доступ до розмови й повторіть спробу.") }
    }

    private var creation: some View {
        VStack(spacing: 18) {
            WhispCharacter(pose: WhispPose(), cue: cue).frame(height: 235)
            Text("Whisp у цій розмові").font(.title2.bold())
            Text("Він росте від взаємних повідомлень і дзвінків. Якщо зробите паузу, просто засне.")
            Text("Локальна версія. Інші учасники й пов’язані пристрої не бачать цього Whisp. Запрошення ще недоступні.")
                .font(.subheadline).foregroundColor(.secondary)
            if !enabled {
                Button("Увімкнути Whisp") {
                    db.write { WhispRepository.enable($0) }
                    enabled = true
                    cue = WhispCue(motions: [.happy])
                }.buttonStyle(.borderedProminent)
            } else if WhispRepository.mayCreate(thread) {
                Button("Створити на цьому пристрої") {
                    model = db.write { WhispRepository.create(key, tx: $0) }
                    if model == nil { error = true }
                    else { cue = WhispCue(motions: [.birth], replay: true) }
                }.buttonStyle(.borderedProminent)
            } else {
                Text("Створити Whisp для групи може адміністратор.").font(.callout)
            }
            Button("Як працює Whisp") { panel = .info }
        }.multilineTextAlignment(.center)
    }

    private func hero(_ value: WhispModel) -> some View {
        let color = Color(uiColor: WhispPalette.get(value.style.color).sky)
        return VStack(spacing: 6) {
            HStack {
                Text(value.style.name).font(.title2.bold())
                Spacer()
                Menu {
                    ForEach([WhispPanel.style, .settings, .info]) { item in
                        Button(item.rawValue) { panel = item }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title2).frame(width: 44,height: 44)
                }.accessibilityLabel("Дії Whisp")
            }
            WhispCharacter(pose: WhispPose(value), cue: cue, paused: panel != nil)
                .frame(height: 254)
                .accessibilityHint("Торкніться, щоб привітатися")
            Text(notice ?? value.rest(at: Date()).title)
                .font(.headline).multilineTextAlignment(.center)
        }
        .background(RadialGradient(colors: [color.opacity(0.18), .clear], center: .center, startRadius: 0, endRadius: 155))
    }

    private func progress(_ value: WhispModel) -> some View {
        let members = WhispRepository.members(thread)
        let count = value.today.number == WhispRules.day(Date()) ? value.today.authors.intersection(members).count : 0
        let required = WhispRules.threshold(members.count)
        let remaining = WhispRules.cost(value.level) - value.xp
        let next = (WhispRules.forms + WhispRules.colors).filter { $0 > value.level }.min()
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Рівень \(value.level)").font(.title3.bold())
                Spacer()
                Text("\(value.total) XP").monospacedDigit()
            }
            ProgressView(value: value.fraction)
                .tint(Color(uiColor: WhispPalette.get(value.style.color).body))
                .animation(reduced ? nil : .easeInOut(duration: 0.45), value: value.fraction)
            Text("До наступного рівня ще \(remaining) XP")
            if let next {
                let award = WhispRules.forms.firstIndex(of: next).map { formNames[$0] }
                    ?? WhispPalette.get(WhispRules.colors.firstIndex(of: next) ?? 0).name
                Text("Рівень \(next) · \(award)").foregroundColor(.secondary)
            }
            Divider().padding(.vertical, 5)
            Text("Сьогодні · UTC").font(.headline)
            Text(count >= required ? "Whisp уже отримав енергію від спілкування." : "Взаємна розмова · \(count) із \(required) учасників")
            Text("Прогрес зберігається на цьому пристрої.").foregroundColor(.secondary)
        }.font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var actions: some View {
        VStack(spacing: 0) {
            ForEach([WhispPanel.style, .gallery, .achievements, .history, .info, .settings]) { item in
                Divider()
                Button { panel = item } label: {
                    HStack(spacing: 14) {
                        Image(systemName: item.icon).frame(width: 24)
                        Text(item.rawValue)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
                    }.padding(.vertical, 16).contentShape(Rectangle())
                }.foregroundColor(.primary)
            }
        }
    }

    @ViewBuilder private func panelContent(_ item: WhispPanel) -> some View {
        if item == .info {
            WhispGuide { panel = .replay }
        } else if let model {
            switch item {
            case .gallery: WhispGallery(value: model)
            case .style:
                WhispEditor(value: model) { style in
                    change { $0.style = style }
                    panel = nil
                }
            case .settings:
                Form {
                    Section {
                        toggle("У списку чатів", \.list)
                        toggle("У заголовку розмови", \.header)
                        toggle("Реакції на повідомлення", \.reactions)
                        toggle("Тактильний відгук", \.haptic)
                        toggle("Сповіщення про досягнення в меню", \.notices)
                    }
                    Section("Декоративні ефекти") {
                        Slider(value: Binding(get: { self.model?.preferences.intensity ?? 0 },
                                              set: { amount in change { $0.preferences.intensity = amount } }),
                               in: 0...1, step: 0.1).accessibilityLabel("Інтенсивність")
                        Text("Нуль вимикає ефекти. Рух враховує системне зменшення руху.").font(.footnote)
                    }
                    Button("Приховати Whisp") {
                        change { $0.preferences.hidden = true }
                        panel = nil
                    }
                }
            case .achievements:
                List(WhispMilestone.allCases, id: \.self) { kind in
                    let date = model.history.first { $0.kind == kind }?.date
                    Label {
                        VStack(alignment: .leading) {
                            Text(kind.title)
                            if let date { Text(date, style: .date).font(.caption) }
                        }
                    } icon: { Image(systemName: date == nil ? "circle" : "checkmark.circle.fill") }
                    .foregroundColor(date == nil ? .secondary : .primary)
                }
            case .history:
                List(Array(model.history.sorted { $0.date > $1.date }.enumerated()), id: \.offset) { entry in
                    VStack(alignment: .leading) {
                        Text(entry.element.label)
                        Text(entry.element.date, style: .date).font(.caption).foregroundColor(.secondary)
                    }
                }
            default: EmptyView()
            }
        }
    }

    private func toggle(_ title: String, _ path: WritableKeyPath<WhispPreferences, Bool>) -> some View {
        Toggle(title, isOn: Binding(get: { model?.preferences[keyPath: path] ?? false },
                                    set: { flag in change { $0.preferences[keyPath: path] = flag } }))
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
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { if notice == text { notice = nil } }
            }
        } else if first && value.rest(at: Date()) == .idle { cue = WhispCue(motions: [.curious]) }
        else if activity && value.preferences.reactions { cue = WhispCue(motions: [.messageReaction]) }
    }
}
