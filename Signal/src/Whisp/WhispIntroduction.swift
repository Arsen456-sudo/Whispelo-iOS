// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI
import SignalServiceKit

struct WhispIntroduction: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.layoutDirection) private var direction
    @State private var page: Int
    @State private var pose = WhispPose()
    @State private var cue = WhispCue()
    @State private var step = 0
    @State private var closing = false
    let replay: Bool
    private let copy = [
        ("Знайомся, це Whisp.", "Маленька жива істота, яка з’являється у ваших розмовах і розвивається разом із вами."),
        ("Спілкуйтеся. Розвивайтеся разом.", "Коли ви обмінюєтеся повідомленнями, Whisp отримує енергію. З кожною спільною взаємодією він поступово розвивається."),
        ("Відпочивайте, коли хочете.", "Не потрібно писати щодня. Якщо ви зробите перерву, Whisp просто засне. Увесь ваш прогрес залишиться з вами."),
        ("Кожен Whisp — унікальний.", "Відкривайте нові кольори, форми та особливості. Створіть персонажа, який відображає саме вашу розмову."),
        ("Більше спільних моментів.", "Розвивайте Whisp удвох або разом із друзями у групах. Кожна розмова може мати власного персонажа. У великих групах достатньо частини учасників."),
        ("Ваші розмови залишаються вашими.", "Whisp не читає змісту повідомлень. Для розвитку враховуються тип і час події та ідентифікатори повідомлень і учасників."),
        ("Готовий оживити свої розмови?", "Ви самі вибираєте чати в їхніх профілях. Поки що Whisp зберігається лише на цьому пристрої. Інші учасники його не бачать.")
    ]

    init(page: Int, replay: Bool) {
        _page = State(initialValue: page)
        self.replay = replay
    }

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 12) {
                HStack {
                    if page > 0 { Button("Назад") { page -= 1 }.frame(minHeight: 44) }
                    Spacer()
                    Button(replay ? "Закрити" : "Пропустити") { finish(false) }.frame(minHeight: 44)
                }
                ScrollView {
                    VStack(spacing: 14) {
                        WhispCharacter(pose: pose, cue: cue)
                            .frame(height: max(142, min(275, proxy.size.height * 0.35)))
                            .scaleEffect(reduced ? 1 : (page == 4 ? 0.78 : page == 6 ? 1.06 : 1))
                            .offset(y: reduced ? 0 : (page == 2 ? 10 : 0))
                            .animation(reduced ? nil : .easeInOut(duration: 0.55), value: page)
                        demonstration
                        VStack(spacing: 12) {
                            Text(copy[page].0).font(.title.bold()).accessibilityAddTraits(.isHeader)
                            Text(copy[page].1).foregroundColor(.secondary)
                        }
                        .id(page)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                HStack(spacing: 7) {
                    ForEach(copy.indices, id: \.self) { i in
                        Capsule().fill(Color.primary.opacity(page == i ? 0.9 : 0.18))
                            .frame(width: page == i ? 20 : 7,height: 7)
                    }
                }.accessibilityElement(children: .ignore).accessibilityLabel("Крок \(page+1) з 7")
                Button {
                    if page < 6 { page += 1 } else { finish(!replay) }
                } label: {
                    Text(page < 6 ? "Далі" : (replay ? "Готово" : "Увімкнути Whisp"))
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 36)
                }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                if page == 6 && !replay { Button("Можливо, пізніше") { finish(false) }.frame(minHeight: 44) }
            }
            .disabled(closing)
            .frame(maxWidth: 540)
            .padding(.horizontal, 24).padding(.bottom, 14)
            .frame(maxWidth: .infinity)
            .background(LinearGradient(colors: [Color(uiColor: WhispPalette.get(pose.style.color).sky).opacity(0.23),
                                                Color.purple.opacity(0.09), .clear], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
            .animation(reduced ? nil : .easeInOut(duration: 0.35), value: page)
            .simultaneousGesture(DragGesture(minimumDistance: 35).onEnded { drag in
                let dx = drag.translation.width * (direction == .rightToLeft ? -1 : 1)
                guard !closing, abs(dx) > 60, abs(dx) > abs(drag.translation.height) else { return }
                page = max(0, min(6, page + (dx < 0 ? 1 : -1)))
            })
        }
        .interactiveDismissDisabled(!replay)
        .onChange(of: page) { index in
            guard !replay, !closing else { return }
            DependenciesBridge.shared.db.write { WhispRepository.setPage(index, tx: $0) }
        }
        .task(id: page) { await animatePage() }
    }

    @ViewBuilder private var demonstration: some View {
        switch page {
        case 1:
            VStack(spacing: 8) {
                HStack {
                    Label("Привіт!", systemImage: "person.circle").opacity(step > 0 ? 1 : 0)
                    Spacer()
                    Label("Вітаю!", systemImage: "person.circle.fill").opacity(step > 1 ? 1 : 0)
                }
                ProgressView(value: step > 1 ? 0.75 : 0.25).animation(reduced ? nil : .easeInOut, value: step)
            }.padding(.horizontal, 22)
        case 2: Text("Рівень 2 · 60 XP").font(.headline).monospacedDigit()
        case 3:
            HStack {
                ForEach(0..<4, id: \.self) { i in
                    Button {
                        step = 9
                        pose.style.color = i
                        cue = WhispCue(motions: [.colorTransition])
                    } label: {
                        Circle().fill(Color(uiColor: WhispPalette.get(i).body))
                            .frame(width: 32,height: 32)
                            .overlay(Image(systemName: "checkmark").foregroundColor(.white).opacity(i == pose.style.color ? 1 : 0))
                            .frame(width: 44,height: 44)
                    }.accessibilityLabel(WhispPalette.get(i).name)
                }
            }
        case 4:
            HStack(spacing: 24) {
                Label("2 із 2", systemImage: "person.2")
                Label("4 із 8", systemImage: "person.3")
            }.font(.headline)
        default: EmptyView()
        }
    }

    @MainActor private func animatePage() async {
        step = 0
        pose = WhispPose()
        func wait(_ milliseconds: UInt64) async -> Bool {
            do { try await Task.sleep(nanoseconds: milliseconds * 1_000_000); return !closing && !Task.isCancelled }
            catch { return false }
        }
        cue = WhispCue(replay: true)
        switch page {
        case 0:
            cue = WhispCue(motions: [.birth], replay: true)
            if await wait(4700) { cue = WhispCue(motions: [.greeting]) }
        case 1:
            guard await wait(450) else { return }
            step = 1
            guard await wait(850) else { return }
            step = 2
            cue = WhispCue(motions: [.connected])
        case 2:
            pose.rest = .sleepy
            guard await wait(1250) else { return }
            pose.rest = .sleeping
            guard await wait(1600) else { return }
            pose.rest = .idle
            cue = WhispCue(motions: [.awakening])
        case 3:
            for color in [1, 2, 3] {
                guard await wait(1150), step != 9 else { break }
                pose.style.color = color
                cue = WhispCue(motions: [.colorTransition])
            }
            guard !Task.isCancelled, !closing else { return }
            pose.form = 3
            cue = WhispCue(motions: [.evolution])
        case 4: cue = WhispCue(motions: [.connected], replay: true)
        case 5: cue = WhispCue(motions: [.curious], replay: true)
        default:
            while await wait(6500) { cue = WhispCue(motions: [.happy]) }
        }
    }

    private func finish(_ enable: Bool) {
        guard !closing else { return }
        closing = true
        if !replay {
            DependenciesBridge.shared.db.write { tx in
                if enable { WhispRepository.enable(tx) }
                else { WhispRepository.setPage(-1, tx: tx) }
            }
        }
        if enable {
            cue = WhispCue(motions: [.happy], replay: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + (reduced ? 0.25 : 1.55)) { dismiss() }
        } else { dismiss() }
    }
}
