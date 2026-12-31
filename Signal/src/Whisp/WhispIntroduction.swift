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
        ("Whisp у вашому чаті", "Для кожної розмови можна створити свого Віспа. Він росте, коли ви спілкуєтеся."),
        ("Як росте Вісп", "Обмінюйтеся повідомленнями й телефонуйте одне одному. Так Вісп отримує досвід і переходить на нові рівні."),
        ("Час відпочити", "Під час паузи Вісп засинає. Коли ви знову обміняєтеся повідомленнями, він прокинеться з тим самим рівнем і кольорами."),
        ("Оберіть колір", "Торкніться кольору, щоб приміряти його. З кожним рівнем ви наближаєтеся до нових палітр і форм."),
        ("Вісп у групах", "Для розвитку Віспа достатньо, щоб поспілкувалася частина групи. Наприклад, у чаті з восьми людей вистачить чотирьох."),
        ("Приватність розмов", "Вісп не читає повідомлень. Для підрахунку досвіду він враховує тип і час події та ідентифікатори повідомлень і учасників."),
        ("Додайте Віспа до чату", "Відкрийте профіль розмови й виберіть Whisp. Вісп зберігається лише на цьому пристрої, тож інші учасники його не бачать."),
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
        let spacer = UIView()
        let bar = UIStackView(arrangedSubviews: [back, spacer, skip])
        bar.distribution = .fill
        bar.alignment = .center
        let footer = UIStackView(arrangedSubviews:[pages,nextButton])
        footer.axis = .vertical
        footer.spacing = 8
        let content = UIStackView(arrangedSubviews:[canvas,heading,bodyText,demo])
        content.axis = .vertical
        scroll.alwaysBounceHorizontal = false
        scroll.showsHorizontalScrollIndicator = false
        heading.font = UIFontMetrics(forTextStyle: .title2).scaledFont(for: .systemFont(ofSize: 24, weight: .semibold))
        for label in [heading, bodyText] {
            label.lineBreakMode = .byWordWrapping
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            label.setContentCompressionResistancePriority(.required, for: .vertical)
        }
        bar.spacing = 8
        skip.configuration?.titleLineBreakMode = .byWordWrapping
        nextButton.configuration?.titleLineBreakMode = .byWordWrapping
        back.configuration?.image = UIImage(systemName: "chevron.backward")
        back.configuration?.title = nil
        back.configuration?.baseForegroundColor = .white
        back.accessibilityLabel = "Назад"
        let square = back.widthAnchor.constraint(equalToConstant: 44)
        square.priority = UILayoutPriority(999)
        square.isActive = true
        back.heightAnchor.constraint(equalToConstant: 44).isActive = true
        back.configuration?.contentInsets = .zero
        for button in [skip, nextButton] {
            button.configuration?.contentInsets = .init(top: 10, leading: 16, bottom: 10, trailing: 16)
            button.titleLabel?.numberOfLines = 0
            button.titleLabel?.textAlignment = .center
        }
        content.spacing = 16
        demo.alignment = .center
        demo.distribution = .equalSpacing
        heading.accessibilityTraits.insert(.header)
        heading.accessibilityIdentifier = "Whisp.Intro.heading"
        bodyText.accessibilityIdentifier = "Whisp.Intro.text"
        nextButton.accessibilityIdentifier = "Whisp.Intro.next"
        skip.accessibilityIdentifier = "Whisp.Intro.skip"
        bodyText.textColor = UIColor(white: 0.84, alpha: 1)
        pages.accessibilityLabel = "Сторінка знайомства"
        pages.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        demo.spacing = 8
        content.setCustomSpacing(8, after: heading)
        content.setCustomSpacing(24, after: bodyText)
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
        let width = bar.widthAnchor.constraint(equalTo: safe.widthAnchor,constant:-48)
        width.priority = UILayoutPriority(999)
        let height = canvas.heightAnchor.constraint(equalTo:safe.heightAnchor,multiplier:0.38)
        height.priority = .defaultHigh
        NSLayoutConstraint.activate([
            width, height,
            bar.widthAnchor.constraint(lessThanOrEqualToConstant: 520),
            bar.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, constant: -48),
            bar.centerXAnchor.constraint(equalTo:safe.centerXAnchor),
            bar.topAnchor.constraint(equalTo:safe.topAnchor,constant:8),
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
            canvas.heightAnchor.constraint(greaterThanOrEqualToConstant:144),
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
        skip.configuration?.title = replay ? "Закрити" : (page == 6 ? "Пізніше" : "Пропустити")
        nextButton.configuration?.title = page < 6 ? "Далі" : (replay ? "Готово" : "Увімкнути Whisp")

        for label in [heading,bodyText] {
            if !reduced && view.window != nil {
                let fade = CATransition()
                fade.type = .fade
                fade.duration = 0.22
                label.layer.add(fade, forKey: "pageText")
            }
            label.text = label === heading ? pagesText[index].0 : pagesText[index].1
        }
        for child in demo.arrangedSubviews { child.removeFromSuperview() }
        demo.isHidden = false
        if page == 3 {
            demo.distribution = .equalSpacing
            for i in 0..<4 {
                let p = WhispPalette.get(i)
                let button = whispButton("") { [weak self] in
                    self?.task?.cancel()
                    self?.chooseColor(i)
                }
                button.accessibilityIdentifier = "Whisp.Intro.color.\(i)"
                button.accessibilityLabel = p.name
                button.configuration?.title = nil
                button.configuration?.contentInsets = .zero
                button.configuration?.preferredSymbolConfigurationForImage = .init(pointSize: 22, weight: .medium)
                button.widthAnchor.constraint(equalToConstant: 48).isActive = true
                button.heightAnchor.constraint(equalTo: button.widthAnchor).isActive = true
                button.configuration?.image = UIImage(systemName:"circle.fill")?.withTintColor(p.body,renderingMode:.alwaysOriginal)
                demo.addArrangedSubview(button)
            }
        } else if page == 1 || page == 2 || page == 4 {
            demo.distribution = .fill
            let label = whispLabel(.subheadline)
            label.lineBreakMode = .byWordWrapping
            label.setContentCompressionResistancePriority(.required, for: .vertical)
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            label.textColor = .white
            if page == 1 { label.text = "Взаємна розмова · +20 XP" }
            if page == 2 { label.text = "Прогрес збережено" }
            if page == 4 { label.text = "4 з 8 учасників" }
            demo.addArrangedSubview(label)
        } else { demo.isHidden = true }
        view.setNeedsLayout()
        scroll.setContentOffset(CGPoint(x: 0, y: -scroll.adjustedContentInset.top), animated: false)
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
