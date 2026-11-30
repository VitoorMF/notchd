import AppKit
import SwiftUI

/// Modo de demonstração (`--demo`), para gravar vídeos e GIFs do app.
///
/// - A ilha abre com dados de exemplo; o `dados.json`, o Calendário e o Keychain não são tocados.
/// - Um fundo em degradê cobre a tela inteira (área de trabalho, Dock e barra de menus),
///   para a gravação sair limpa.
/// - O teclado dirige o bichinho: 1 pensando, 2 trabalhando, 3 escrevendo, 4 terminou, 5 esperando.
/// - Espaço (ou `pkill -USR1 notchd`, de outro terminal) roda um passeio automático: o cursor
///   vai sozinho até a ilha, marca os hábitos, liga o Pomodoro, troca a música, tira widgets,
///   põe outros pelo editor e o bichinho aparece.
/// - Esc (ou ⌘Q) sai.
@MainActor
enum Demo {
    static var isOn: Bool { CommandLine.arguments.contains("--demo") }

    /// Acima da barra de menus e abaixo da ilha; o editor fica entre os dois.
    static let backdropLevel = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
    static let editorLevel = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)

    private static var backdrop: NSWindow?
    private static var keyMonitor: Any?
    private static var signalSource: DispatchSourceSignal?
    private static var tour: Task<Void, Never>?
    private static weak var store: RoutineStore?
    private static weak var island: IslandModel?
    private static var screen: NSScreen?

    static func makeStore() -> RoutineStore {
        let store = RoutineStore(persist: false)
        store.calendar.muted = true
        // Antes de pôr o widget na ilha: assim ele nunca chega a consultar o Spotify de verdade.
        store.spotify.previewChange(to: tracks[0], artwork: cover(0), position: 47, announced: false)
        store.replace(data(for: store.now))
        // Limite de mentira: sem isso o widget leria o login do Claude Code no Keychain.
        store.claude.setPreview(.ready(
            session: .init(percent: 42, resetsAt: Date().addingTimeInterval(2 * 3600 + 600)),
            week: .init(percent: 61, resetsAt: Date().addingTimeInterval(3 * 86400))
        ))
        return store
    }

    /// Faixas inventadas, com capas em degradê.
    private static let tracks = [
        SpotifyMonitor.Track(id: "demo-1", name: tr("Luzes da Cidade"), artist: tr("Banda Aurora"),
                             album: tr("Noite Clara"), duration: 214, artworkURL: nil),
        SpotifyMonitor.Track(id: "demo-2", name: tr("Madrugada em Claro"), artist: tr("Os Satélites"),
                             album: tr("Órbita"), duration: 187, artworkURL: nil),
    ]

    private static func cover(_ index: Int) -> NSImage {
        let palettes: [[NSColor]] = [[.systemPink, .systemOrange, .systemPurple], [.systemTeal, .systemBlue, .systemIndigo]]
        let colors = palettes[index % palettes.count]
        return NSImage(size: NSSize(width: 128, height: 128), flipped: false) { rect in
            NSGradient(colors: colors)?.draw(in: rect, angle: 45)
            return true
        }
    }

    private static func data(for now: Date) -> AppData {
        var data = AppData.default
        let habits = [
            Habit(id: "treino", name: tr("Treino"), nameAfterExam: nil, icon: "figure.run"),
            Habit(id: "leitura", name: tr("Ler 20 páginas"), nameAfterExam: nil, icon: "book.fill"),
            Habit(id: "agua", name: tr("Beber água"), nameAfterExam: nil, icon: "drop.fill"),
            Habit(id: "ingles", name: tr("Estudar inglês"), nameAfterExam: nil, icon: "bubble.left.fill"),
            Habit(id: "dormir", name: tr("Dormir cedo"), nameAfterExam: nil, icon: "moon.zzz.fill"),
        ]
        // A mesma rotina todo dia, cobrindo o dia inteiro: sempre há um bloco "agora" para mostrar.
        let schedule: [ScheduleBlock] = [
            .init(time: "07:00", title: tr("Acordar"), duration: 60),
            .init(time: "08:00", title: tr("Treino"), duration: 60),
            .init(time: "09:00", title: tr("Foco no projeto"), duration: 180),
            .init(time: "12:00", title: tr("Almoço"), duration: 90),
            .init(time: "13:30", title: tr("Reuniões"), duration: 90),
            .init(time: "15:00", title: tr("Código"), duration: 180),
            .init(time: "18:00", title: tr("Leitura"), duration: 60),
            .init(time: "19:00", title: tr("Jantar"), duration: 60),
            .init(time: "20:00", title: tr("Descanso"), duration: 180),
        ]
        let inDays = { (n: Int) in Day.key(Day.calendar.date(byAdding: .day, value: n, to: now) ?? now) }
        data.weekdayHabits = habits
        data.weekendHabits = habits
        data.weekdaySchedule = schedule
        data.weekendSchedule = schedule
        // Três de cinco feitos: marcar os dois que faltam solta o confete.
        data.completions = [Day.key(now): habits.prefix(3).map(\.id)]
        data.examLabel = tr("Viagem")
        data.examDate = inDays(12)
        data.periodLabel = tr("Férias")
        data.vacationStart = inDays(-9)
        data.vacationEnd = inDays(20)
        data.widgets = [WidgetConfig(.habits), WidgetConfig(.agenda), WidgetConfig(.pomodoro), WidgetConfig(.spotify)]
        return data
    }

    /// Cobre a tela da ilha com o fundo e liga os atalhos do teclado.
    static func showBackdrop(on screen: NSScreen, store: RoutineStore, island: IslandModel) {
        let buddy = island.buddy
        self.store = store
        self.island = island
        self.screen = screen
        // Dispara o passeio de fora, sem precisar do teclado: pkill -USR1 notchd
        signal(SIGUSR1, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { startTour() } }
        source.resume()
        signalSource = source
        let window = BackdropWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = backdropLevel
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        window.isReleasedWhenClosed = false
        window.hasShadow = false
        window.backgroundColor = .black
        window.contentView = NSHostingView(rootView: DemoBackdrop())
        window.setFrame(screen.frame, display: true)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        backdrop = window

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { handle(event, buddy: buddy) } ? nil : event
        }
    }

    /// Devolve `true` se a tecla era um atalho da demonstração.
    private static func handle(_ event: NSEvent, buddy: Buddy) -> Bool {
        if event.keyCode == 53 { NSApp.terminate(nil); return true } // Esc
        // Com um campo de texto em foco (editor), as teclas são dele.
        if NSApp.keyWindow?.firstResponder is NSTextView { return false }
        switch event.charactersIgnoringModifiers {
        case "q" where event.modifierFlags.contains(.command): NSApp.terminate(nil)
        case "1": buddy.react(.thinking, for: 6)
        case "2": buddy.react(.working, for: 8)
        case "3": buddy.react(.talking, for: 6)
        case "4":
            AppDelegate.playSoft()
            buddy.react(.done, for: 2.4)
        case "5": buddy.react(.waiting, for: 6)
        case " ": startTour()
        default: return false
        }
        return true
    }

    // MARK: Passeio automático

    /// Começa (ou recomeça do zero) o passeio.
    static func startTour() {
        tour?.cancel()
        tour = Task { await runTour() }
    }

    private static func runTour() async {
        guard let store, let island, let screen else { return }
        // Volta ao começo, para o passeio poder ser repetido.
        AppDelegate.shared?.closeEditor()
        store.spotify.previewChange(to: tracks[0], artwork: cover(0), position: 47, announced: false)
        store.replace(data(for: store.now))
        store.pomodoro.reset()

        let g = island.geometry
        let size = g.size(for: .expanded)
        let layout = Array(store.data.layout.prefix(WidgetLayout.maxCount))
        let scale = WidgetLayout.scale(for: layout, islandWidth: size.width)
        let left = screen.frame.midX - size.width / 2
        let top = screen.frame.maxY - g.topInset
        /// Ponto da ilha aberta: `dx` a partir da esquerda dela, `dy` a partir do topo da tela.
        func at(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint { CGPoint(x: left + dx, y: top - dy) }
        let notch = at(size.width / 2, 14)
        let away = CGPoint(x: screen.frame.midX + 240, y: top - size.height - 130)
        func habitRow(_ index: Int) -> CGPoint {
            at(WidgetLayout.margin + 12 + 76 * scale, g.contentTop + 49 + 24 * CGFloat(index))
        }
        // O Pomodoro é o terceiro widget; o play ocupa a esquerda da fileira de botões.
        let pomodoroX = WidgetLayout.margin
            + (WidgetLayout.preferredWidth(.habits) + WidgetLayout.preferredWidth(.agenda)) * scale
            + 2 * WidgetLayout.spacing
        let play = at(pomodoroX + 12 + 46 * scale, size.height - 50)

        await move(to: away, duration: 0.01)
        guard await pause(0.8) else { return }

        // 1. Abre a ilha e marca os dois hábitos que faltam.
        await move(to: notch, duration: 0.9)
        guard await pause(1.1) else { return }
        for index in 3...4 {
            await move(to: habitRow(index), duration: 0.55)
            guard await pause(0.25) else { return }
            if store.todayHabits.indices.contains(index) {
                withAnimation(.spring(duration: 0.35, bounce: 0.35)) { store.toggle(store.todayHabits[index]) }
            }
            guard await pause(0.55) else { return }
        }
        // 2. Sai da ilha: ela fecha e o aviso de dia completo solta o confete.
        await move(to: away, duration: 0.7)
        guard await pause(4.6) else { return }

        // 3. Liga o Pomodoro e sai de novo: o tempo aparece ao lado do notch.
        await move(to: notch, duration: 0.8)
        guard await pause(0.9) else { return }
        await move(to: play, duration: 0.7)
        guard await pause(0.3) else { return }
        withAnimation(.spring(duration: 0.3, bounce: 0.3)) { store.pomodoro.toggle() }
        guard await pause(1.6) else { return }
        await move(to: away, duration: 0.7)
        guard await pause(2.5) else { return }
        store.pomodoro.reset()
        guard await pause(0.9) else { return }

        // 4. Troca de música: capa e equalizador ao lado do notch; depois o widget tocando.
        store.spotify.previewChange(to: tracks[1], artwork: cover(1), announced: true)
        guard await pause(2.4) else { return }
        await move(to: notch, duration: 0.8)
        guard await pause(2.6) else { return }

        // Daqui em diante a ilha muda de largura: as posições são calculadas na hora.
        func islandWidth() -> CGFloat {
            WidgetLayout.islandWidth(for: Array(store.data.layout.prefix(WidgetLayout.maxCount)),
                                     atLeast: g.hasNotch ? g.notchWidth + 140 : 320)
        }
        /// O meio do cartão do widget `kind` na ilha aberta.
        func card(_ kind: WidgetKind) -> CGPoint {
            let list = Array(store.data.layout.prefix(WidgetLayout.maxCount))
            let width = islandWidth()
            let scale = WidgetLayout.scale(for: list, islandWidth: width)
            var x = screen.frame.midX - width / 2 + WidgetLayout.margin
            for config in list {
                let w = WidgetLayout.preferredWidth(config.type) * scale
                if config.type == kind { x += w / 2; break }
                x += w + WidgetLayout.spacing
            }
            return CGPoint(x: x, y: top - g.contentTop - 110)
        }
        func setWidgets(_ change: ([WidgetConfig]) -> [WidgetConfig]) {
            var updated = store.data
            updated.widgets = change(updated.layout)
            withAnimation(.spring(duration: 0.45, bounce: 0.25)) { store.replace(updated) }
        }

        // 5. Tira widgets um a um: a ilha encolhe até sobrar só os hábitos.
        for kind in [WidgetKind.pomodoro, .agenda, .spotify] {
            await move(to: card(kind), duration: 0.6)
            guard await pause(0.35) else { return }
            setWidgets { $0.filter { $0.type != kind } }
            guard await pause(1.0) else { return }
        }
        guard await pause(0.8) else { return }

        // 6. Abre o editor pelo botão da ilha e põe widgets de volta por lá.
        await move(to: CGPoint(x: screen.frame.midX + islandWidth() / 2 - 28, y: top - g.contentTop / 2), duration: 0.6)
        guard await pause(0.4) else { return }
        AppDelegate.shared?.openEditor()
        guard await pause(1.0) else { return }
        if let frame = AppDelegate.shared?.editorFrame {
            for (index, kind) in [WidgetKind.claude, .pomodoro, .spotify].enumerated() {
                let spot = CGPoint(x: frame.minX + frame.width * (0.28 + 0.22 * CGFloat(index)),
                                   y: frame.minY + frame.height * 0.36)
                await move(to: spot, duration: 0.7)
                guard await pause(0.35) else { return }
                setWidgets { $0 + [WidgetConfig(kind)] }
                if kind == .spotify {
                    // Voltou para a ilha: a faixa de mentira precisa ser posta de novo.
                    store.spotify.previewChange(to: tracks[1], artwork: cover(1), position: 38, announced: false)
                }
                guard await pause(1.1) else { return }
            }
            guard await pause(1.2) else { return }
        }
        AppDelegate.shared?.closeEditor()
        await move(to: away, duration: 0.7)
        guard await pause(1.0) else { return }

        // 6. O bichinho do Claude: pensa, trabalha, pede permissão, escreve e cutuca quando termina.
        island.buddy.react(.thinking, for: 2.2)
        guard await pause(2.2) else { return }
        island.buddy.react(.working, for: 2.8)
        guard await pause(2.8) else { return }
        // Pediu permissão: levanta a mão até você responder.
        AppDelegate.playSoft()
        island.buddy.react(.waiting, for: 2.8)
        guard await pause(2.8) else { return }
        island.buddy.react(.talking, for: 2.2)
        guard await pause(2.2) else { return }
        AppDelegate.playSoft()
        island.buddy.react(.done, for: 2.6)
        guard await pause(3.2) else { return }

        // 7. Fecha com a ilha aberta, mostrando tudo.
        await move(to: notch, duration: 0.8)
        guard await pause(3) else { return }
        await move(to: away, duration: 0.7)
    }

    /// Espera; devolve `false` se o passeio foi cancelado no meio.
    private static func pause(_ seconds: Double) async -> Bool {
        try? await Task.sleep(for: .seconds(seconds))
        return !Task.isCancelled
    }

    /// Leva o cursor de verdade até `target` (coordenadas da tela, origem embaixo), acelerando
    /// e freando. O cursor chega mesmo lá, então a ilha abre pelo hover normal.
    private static func move(to target: CGPoint, duration: Double) async {
        let start = NSEvent.mouseLocation
        let flip = NSScreen.screens.first?.frame.maxY ?? 0
        let steps = max(1, Int(duration * 60))
        for step in 1...steps {
            if Task.isCancelled { return }
            let t = Double(step) / Double(steps)
            let eased = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
            let x = start.x + (target.x - start.x) * eased
            let y = start.y + (target.y - start.y) * eased
            CGWarpMouseCursorPosition(CGPoint(x: x, y: flip - y))
            try? await Task.sleep(for: .seconds(1.0 / 60))
        }
        CGAssociateMouseAndMouseCursorPosition(1)
    }
}

/// Sem borda, mas aceita o teclado (para os atalhos) e pode cobrir a barra de menus.
private final class BackdropWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Degradê escuro com manchas nas cores do app: a ilha preta se destaca sem o fundo competir com ela.
private struct DemoBackdrop: View {
    @State private var hint = true

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            ZStack {
                LinearGradient(colors: [Color(red: 0.10, green: 0.15, blue: 0.28), Color(red: 0.22, green: 0.15, blue: 0.36)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().fill(Color.aqua.opacity(0.55))
                    .frame(width: w * 0.55).blur(radius: 170)
                    .position(x: w * 0.18, y: h * 0.78)
                Circle().fill(Color.coral.opacity(0.5))
                    .frame(width: w * 0.5).blur(radius: 180)
                    .position(x: w * 0.85, y: h * 0.42)
                Circle().fill(Color.sol.opacity(0.28))
                    .frame(width: w * 0.35).blur(radius: 160)
                    .position(x: w * 0.55, y: h * 1.02)

                if hint {
                    Text(tr("Demonstração · Espaço roda o passeio · 1 a 5 mudam o bichinho · Esc sai"))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Color.black.opacity(0.35), in: Capsule())
                        .position(x: w / 2, y: h - 80)
                        .transition(.opacity)
                }
            }
        }
        .ignoresSafeArea()
        .task {
            // Some sozinho, para não aparecer na gravação.
            try? await Task.sleep(for: .seconds(5))
            withAnimation(.easeOut(duration: 0.6)) { hint = false }
        }
    }
}
