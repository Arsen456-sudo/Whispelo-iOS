// SPDX-License-Identifier: AGPL-3.0-only
import SignalServiceKit
import UIKit

final class WhispIntroduction: UIViewController {
    private let replay: Bool
    private var page: Int
    private var closing = false
    private var pose = WhispPose()
    private var task: Task<Void,Never>?
    private var reduced: Bool { UIAccessibility.isReduceMotionEnabled }
    private let canvas = WhispCanvas()
    private let backdrop = WhispBackdrop()
    private let heading = whispLabel(.title1)
    private let bodyText = whispLabel(.body)
    private let pages = UIPageControl()
    private let scroll = UIScrollView()
    private let demo = UIStackView()
    private lazy var nextButton = whispButton("Далі",primary:true) { [weak self] in self?.advance() }
    private lazy var back = whispButton("Назад") { [weak self] in
        guard let self else { return }
        self.show(self.page-1)
    }
    private lazy var skip = whispButton(replay ? "Закрити" : "Пропустити") { [weak self] in self?.finish(false) }
    private let pagesText = [
        ("Знайомся, це Whisp.", "Маленька жива істота, яка з’являється у ваших розмовах і розвивається разом із вами."),
        ("Спілкуйтеся. Розвивайтеся разом.", "Коли ви обмінюєтеся повідомленнями, Whisp отримує енергію. З кожною спільною взаємодією він поступово розвивається."),
        ("Відпочивайте, коли хочете.", "Не потрібно писати щодня. Якщо ви зробите перерву, Whisp просто засне. Увесь ваш прогрес залишиться з вами."),
        ("Кожен Whisp — унікальний.", "Відкривайте нові кольори, форми та особливості. Створіть персонажа, який відображає саме вашу розмову."),
        ("Більше спільних моментів.", "Розвивайте Whisp удвох або разом із друзями у групах. Кожна розмова може мати власного персонажа. У великих групах достатньо частини учасників."),
        ("Ваші розмови залишаються вашими.", "Whisp не читає змісту повідомлень. Для розвитку враховуються тип і час події та ідентифікатори повідомлень і учасників."),
        ("Готовий оживити свої розмови?", "Ви самі вибираєте чати в їхніх профілях. Поки що Whisp зберігається лише на цьому пристрої. Інші учасники його не бачать.")
    ]


    init(page: Int, replay: Bool) {
        self.page = min(6,max(0,page))
        self.replay = replay
        super.init(nibName: nil,bundle: nil)
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        isModalInPresentation = !replay
        backdrop.frame = view.bounds
        backdrop.autoresizingMask = [.flexibleWidth,.flexibleHeight]
        view.addSubview(backdrop)
        canvas.preview = true
        let bar = UIStackView(arrangedSubviews:[back,UIView(),skip])
        let footer = UIStackView(arrangedSubviews:[pages,nextButton])
        footer.axis = .vertical
        footer.spacing = 8
        let content = UIStackView(arrangedSubviews:[canvas,heading,bodyText,demo])
        content.axis = .vertical
        content.spacing = 16
        demo.alignment = .center
        demo.distribution = .equalSpacing
        bodyText.textColor = .secondaryLabel
        pages.numberOfPages = pagesText.count
        pages.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.show(self.pages.currentPage)
        }, for: .valueChanged)
        for item in [bar,scroll,footer] {
            item.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(item)
        }
        view.bringSubviewToFront(bar)
        if #available(iOS 26, *) {
            let edge = UIScrollEdgeElementContainerInteraction()
            edge.edge = .top
            edge.scrollView = scroll
            bar.addInteraction(edge)
            scroll.topEdgeEffect.style = .soft
            scroll.contentInsetAdjustmentBehavior = .never
            scroll.contentInset.top = 48
            scroll.verticalScrollIndicatorInsets.top = 48
        }
        content.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(content)
        let safe = view.safeAreaLayoutGuide
        let frame = scroll.frameLayoutGuide
        let guide = scroll.contentLayoutGuide
        let width = bar.widthAnchor.constraint(equalTo: safe.widthAnchor,constant:-44)
        width.priority = .defaultHigh
        let height = canvas.heightAnchor.constraint(equalTo:safe.heightAnchor,multiplier:0.36)
        height.priority = .defaultHigh
        NSLayoutConstraint.activate([
            width, height, bar.widthAnchor.constraint(lessThanOrEqualToConstant:520),
            bar.centerXAnchor.constraint(equalTo:safe.centerXAnchor),
            bar.topAnchor.constraint(equalTo:safe.topAnchor,constant:6),
            footer.leadingAnchor.constraint(equalTo:bar.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo:bar.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo:safe.bottomAnchor,constant:-12),
            scroll.leadingAnchor.constraint(equalTo:bar.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo:bar.trailingAnchor),
            scroll.topAnchor.constraint(equalTo:bar.bottomAnchor,constant:4-scroll.contentInset.top),
            scroll.bottomAnchor.constraint(equalTo:footer.topAnchor,constant:-4),
            content.topAnchor.constraint(equalTo:guide.topAnchor,constant:8),
            content.bottomAnchor.constraint(equalTo:guide.bottomAnchor,constant:-14),
            content.leadingAnchor.constraint(equalTo:guide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo:guide.trailingAnchor),
            content.widthAnchor.constraint(equalTo:frame.widthAnchor),
            canvas.heightAnchor.constraint(greaterThanOrEqualToConstant:145),
            canvas.heightAnchor.constraint(lessThanOrEqualToConstant:340)
        ])
        for direction in [UISwipeGestureRecognizer.Direction.left,.right] {
            let swipe = UISwipeGestureRecognizer(target:self,action:#selector(swiped(_:)))
            swipe.direction = direction
            view.addGestureRecognizer(swipe)
        }
        show(page)
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        task?.cancel()
        canvas.active = false
    }
    @objc private func swiped(_ swipe: UISwipeGestureRecognizer) {
        let forward = (swipe.direction == .left) != (view.effectiveUserInterfaceLayoutDirection == .rightToLeft)
        show(page + (forward ? 1 : -1))
    }
    private func advance() {
        if page == 6 { finish(!replay) } else { show(page+1) }
    }

    private func show(_ index: Int) {
        guard !closing, pagesText.indices.contains(index) else { return }
        task?.cancel()
        if !replay && index != page {
            DependenciesBridge.shared.db.write { WhispRepository.setPage(index,tx:$0) }
        }
        page = index
        pages.currentPage = page
        back.isHidden = page == 0
        skip.configuration?.title = replay ? "Закрити" : (page == 6 ? "Можливо, пізніше" : "Пропустити")
        nextButton.configuration?.title = page < 6 ? "Далі" : (replay ? "Готово" : "Увімкнути Whisp")
        scroll.setContentOffset(CGPoint(x:0,y:-scroll.contentInset.top),animated:false)
        for label in [heading,bodyText] {
            UIView.transition(with:label,duration:reduced ? 0 : 0.26,options:[.transitionCrossDissolve,.beginFromCurrentState]) {
                label.text = label === self.heading ? self.pagesText[index].0 : self.pagesText[index].1
            }
        }
        for child in demo.arrangedSubviews { child.removeFromSuperview() }
        demo.isHidden = false
        if page == 3 {
            for i in 0..<4 {
                let p = WhispPalette.get(i)
                let button = whispButton("") { [weak self] in
                    self?.task?.cancel()
                    self?.chooseColor(i)
                }
                button.accessibilityLabel = p.name
                button.configuration?.image = UIImage(systemName:"circle.fill")?.withTintColor(p.body,renderingMode:.alwaysOriginal)
                demo.addArrangedSubview(button)
            }
        } else if page == 1 || page == 2 || page == 4 {
            let label = whispLabel(.headline)
            label.text = page == 1 ? "Привіт!     ·     Вітаю!" : (page == 2 ? "Рівень 2 · 60 XP" : "2 із 2     ·     4 із 8")
            demo.addArrangedSubview(label)
        } else { demo.isHidden = true }
        pose = WhispPose()
        let first: [WhispMotion] = [.birth,.connected,.sleepy,.idle,.connected,.curious,.happy]
        play(first[index])
        UIAccessibility.post(notification:.screenChanged,argument:heading)
        guard !reduced else { return }
        task = Task { [weak self] in
            do {
                switch index {
                case 0:
                    try await Task.sleep(nanoseconds: 4_700_000_000)
                    self?.play(.greeting)
                case 2:
                    try await Task.sleep(nanoseconds: 2_400_000_000)
                    self?.play(.sleeping)
                    try await Task.sleep(nanoseconds: 1_800_000_000)
                    self?.play(.awakening)
                case 3:
                    for color in 1...3 {
                        try await Task.sleep(nanoseconds: 1_200_000_000)
                        self?.chooseColor(color)
                    }
                    try await Task.sleep(nanoseconds: 1_100_000_000)
                    self?.pose.form = 3
                    self?.play(.evolution)
                default: break
                }
            } catch { return }
        }
    }
    private func chooseColor(_ i: Int) {
        guard !closing else { return }
        pose.style.color = i
        play(.colorTransition)
    }
    private func play(_ motion: WhispMotion) {
        pose.rest = motion.duration == 0 ? motion : .idle
        backdrop.apply(pose.style)
        canvas.configure(pose,WhispCue(motions:[motion],replay:true))
        if page == 3 {
            for (index,button) in demo.arrangedSubviews.enumerated() {
                let chosen = index == pose.style.color
                button.accessibilityTraits = chosen ? [.button,.selected] : .button
                (button as? UIButton)?.configuration?.image = UIImage(systemName:chosen ? "checkmark.circle.fill" : "circle.fill")?.withTintColor(WhispPalette.get(index).body,renderingMode:.alwaysOriginal)
            }
        }
    }
    private func finish(_ enable: Bool) {
        guard !closing else { return }
        closing = true
        view.isUserInteractionEnabled = false
        task?.cancel()
        if !replay {
            DependenciesBridge.shared.db.write { tx in
                if enable { WhispRepository.enable(tx) }
                else { WhispRepository.setPage(-1,tx:tx) }
            }
        }
        if enable { play(.happy) }
        DispatchQueue.main.asyncAfter(deadline:.now() + (enable && !reduced ? 1.55 : 0)) { [weak self] in self?.dismiss(animated:true) }
    }
}
