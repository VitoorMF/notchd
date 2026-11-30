import AppKit
import Combine
import ServiceManagement
import SwiftUI

@main
struct NotchdApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            MenuContent()
        } label: {
            Image(systemName: "sun.max.fill")
        }
    }
}

struct MenuContent: View {
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @AppStorage(NotchGeometry.sideLabelsKey) private var sideLabels = false
    @AppStorage(UpdateChecker.enabledKey) private var checkUpdates = true
    @ObservedObject private var updates = UpdateChecker.shared

    var body: some View {
        if let update = updates.available {
            Button(tr("Baixar o notchd \(update.version)…")) { NSWorkspace.shared.open(update.url) }
            Divider()
        }
        Toggle(tr("Abrir ao iniciar o Mac"), isOn: $openAtLogin)
            .onChange(of: openAtLogin) { _, enabled in
                do {
                    if enabled {
                        try SMAppService.mainApp.register()
                    } else {
                        try SMAppService.mainApp.unregister()
                    }
                } catch {
                    NSLog("notchd: não consegui alterar o item de login: \(error)")
                }
                let actual = SMAppService.mainApp.status == .enabled
                if actual != openAtLogin { openAtLogin = actual }
            }
        Toggle(tr("Mostrar resumo ao lado do notch"), isOn: $sideLabels)
        Toggle(tr("Avisar de versões novas"), isOn: $checkUpdates)
            .onChange(of: checkUpdates) { _, _ in UpdateChecker.shared.settingChanged() }
        Button(tr("Editar widgets…")) { AppDelegate.shared?.openEditor() }
            .keyboardShortcut(",")
        Button(tr("Mostrar arquivo de dados")) {
            NSWorkspace.shared.activateFileViewerSelecting([RoutineStore.fileURL])
        }
        Divider()
        Button(tr("Sair")) { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: RoutineStore!
    private let island = IslandModel()
    private var panel: NotchPanel!
    private var tracker: MouseTracker?
    private var screen: NSScreen?
    private var weekendSink: AnyCancellable?
    private var claudeSink: AnyCancellable?
    private var editorWindow: NSWindow?

    static private(set) weak var shared: AppDelegate?
    static let claudeAlertsKey = "claudeAlerts"

    /// Som baixinho para os avisos do Claude.
    static func playSoft() {
        guard let sound = NSSound(named: "Tink")?.copy() as? NSSound else { return }
        sound.volume = 0.25
        sound.play()
    }

    /// Janela normal (com título) para editar hábitos, agenda e datas.
    func openEditor(activate: Bool = true) {
        if editorWindow == nil {
            let window = NSWindow(
                // Depuração: NOTCH_EDITOR_HEIGHT deixa a janela mais alta, para ver tudo na imagem do editor.
                contentRect: NSRect(x: 0, y: 0, width: 780,
                                    height: ProcessInfo.processInfo.environment["NOTCH_EDITOR_HEIGHT"].flatMap(Double.init) ?? 720),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            window.title = tr("Editar widgets")
            // A prévia da ilha sobe até o topo, por baixo da barra de título.
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = NSColor(white: 0.105, alpha: 1)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: EditorView(store: store))
            window.center()
            // Na demonstração o fundo cobre a tela: o editor precisa ficar acima dele.
            if Demo.isOn { window.level = Demo.editorLevel }
            editorWindow = window
        }
        // O app não tem ícone no Dock; precisa se ativar para a janela receber o teclado.
        guard activate else {
            // Só para conferir o desenho: aparece sem pegar o teclado de quem está usando o Mac.
            editorWindow?.orderFrontRegardless()
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        editorWindow?.makeKeyAndOrderFront(nil)
    }

    /// Fecha e abre o app de novo (o idioma só troca ao reabrir).
    static func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    /// Só para a demonstração: onde a janela do editor está (se aberta) e como fechá-la.
    var editorFrame: NSRect? { editorWindow?.isVisible == true ? editorWindow?.frame : nil }
    func closeEditor() { editorWindow?.close() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Modo de verificação: renderiza os três estados da ilha em PNG e sai.
        if let index = CommandLine.arguments.firstIndex(of: "--snapshot"), CommandLine.arguments.count > index + 1 {
            Snapshot.render(to: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
            NSApp.terminate(nil)
            return
        }

        // Depuração: testa a gravação no Keychain com um item de teste e dados falsos.
        if CommandLine.arguments.contains("--keychain-selftest") {
            let service = "notchd-selftest", account = NSUserName()
            func readBack() -> String {
                let process = Process(), output = Pipe()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
                process.arguments = ["find-generic-password", "-a", account, "-s", service, "-w"]
                process.standardOutput = output
                process.standardError = FileHandle.nullDevice
                try? process.run()
                let data = output.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                // O `security` devolve em hexadecimal quando há caracteres fora do ASCII.
                if text.count % 2 == 0, !text.isEmpty, text.allSatisfy(\.isHexDigit) {
                    var bytes = [UInt8](), index = text.startIndex
                    while index < text.endIndex {
                        let next = text.index(index, offsetBy: 2)
                        bytes.append(UInt8(text[index..<next], radix: 16) ?? 0)
                        index = next
                    }
                    return String(decoding: bytes, as: UTF8.self)
                }
                return text
            }
            let small = #"{"claudeAiOauth":{"accessToken":"falso-1","nota":"ç \"aspas\""}}"#
            let big = #"{"claudeAiOauth":{"accessToken":"falso-2"},"enchimento":""# + String(repeating: "x", count: 5000) + "\"}"
            for (name, text) in [("curto (entrada padrão)", small), ("longo (argumentos)", big)] {
                let ok = ClaudeMonitor.save(Data(text.utf8), account: account, service: service)
                print("\(name): gravou=\(ok) confere=\(readBack() == text)")
            }
            let delete = Process()
            delete.executableURL = URL(fileURLWithPath: "/usr/bin/security")
            delete.arguments = ["delete-generic-password", "-a", account, "-s", service]
            delete.standardOutput = FileHandle.nullDevice
            delete.standardError = FileHandle.nullDevice
            try? delete.run()
            delete.waitUntilExit()
            print("item de teste apagado: \(delete.terminationStatus == 0)")
            exit(0)
        }
        if CommandLine.arguments.contains("--claude-force-renew") {
            ClaudeMonitor().debugForceRenew { text in
                print(text)
                exit(0)
            }
            return
        }

        // Depuração: consulta a última Release agora e diz o que achou.
        if CommandLine.arguments.contains("--update-check") {
            let current = UpdateChecker.currentVersion
            for (a, b) in [("1.10", "1.9"), ("1.0.1", "1.0"), ("1.0", "1.0"), ("0.9", "1.0"), ("2", "1.9.9")] {
                print("\(a) mais nova que \(b)? \(UpdateChecker.isNewer(a, than: b))")
            }
            UpdateChecker.shared.check { latest in
                print("instalada=\(current) publicada=\(latest ?? "nenhuma Release")"
                      + (latest.map { " nova=\(UpdateChecker.isNewer($0, than: current))" } ?? ""))
                exit(0)
            }
            return
        }

        // Depuração: imprime o que o monitor do Claude leu e sai.
        if CommandLine.arguments.contains("--claude-print") {
            // Com NOTCH_CLAUDE_ROOT, lê uma pasta de teste em vez dos registros de verdade.
            let testRoot = ProcessInfo.processInfo.environment["NOTCH_CLAUDE_ROOT"].map { URL(fileURLWithPath: $0) }
            let monitor = ClaudeMonitor(root: testRoot)
            monitor.usageEnabled = true
            monitor.onFinished = { event in
                print("TERMINOU titulo=\(event.title ?? "-") projeto=\(event.project ?? "-")")
                fflush(stdout)
            }
            let activitySink = monitor.$activity.sink { activity in
                print("ATIVIDADE \(activity)")
                fflush(stdout)
            }
            monitor.start()
            DispatchQueue.main.asyncAfter(deadline: .now() + (testRoot == nil ? 8 : 20)) {
                _ = activitySink
                print("uso=\(monitor.usage)")
                exit(0)
            }
            return
        }

        NSApp.setActivationPolicy(.accessory)
        Self.shared = self

        if Demo.isOn {
            store = Demo.makeStore()
        } else {
            LegacyMigration.run()
            store = RoutineStore()
        }
        store.onAlert = { [weak self] alert in self?.island.present(alert) }
        island.onEdit = { [weak self] in self?.openEditor() }

        panel = NotchPanel()
        let host = FirstMouseHostingView(rootView: IslandView(model: island, store: store))
        host.sizingOptions = [] // a janela tem tamanho fixo; o SwiftUI não deve redimensioná-la
        host.frame = NSRect(origin: .zero, size: NotchGeometry.panelSize)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host

        placePanel()
        if Demo.isOn, let screen { Demo.showBackdrop(on: screen, store: store, island: island) }
        panel.orderFrontRegardless()

        // A altura expandida acompanha o tipo de dia (útil / fim de semana).
        store.pomodoro.onAlert = { [weak self] alert in self?.island.present(alert) }
        let buddy = island.buddy
        let claudeOn = { UserDefaults.standard.object(forKey: AppDelegate.claudeAlertsKey) as? Bool ?? true }
        // Terminou: só o bichinho cutuca embaixo do notch, a ilha não cresce.
        store.claude.onFinished = { _ in
            MainActor.assumeIsolated {
                guard claudeOn() else { return }
                Self.playSoft()
                buddy.react(.done, for: 2.4)
            }
        }
        // Esperando você (pergunta, plano ou permissão): som suave; o bichinho acena enquanto espera.
        store.claude.onWaiting = {
            MainActor.assumeIsolated {
                guard claudeOn() else { return }
                Self.playSoft()
            }
        }
        store.claude.onLimitEvent = { event in
            MainActor.assumeIsolated {
                guard claudeOn() else { return }
                switch event {
                case .warning: buddy.react(.warning, for: 5)
                case .reached: buddy.react(.error, for: 10)
                case .renewed: buddy.react(.happy, for: 5)
                }
            }
        }
        // Limite: a faixa com o texto continua, porque o número importa.
        store.claude.onAlert = { [weak self] alert in
            MainActor.assumeIsolated {
                guard claudeOn() else { return }
                Self.playSoft()
                self?.island.present(alert)
            }
        }
        claudeSink = store.claude.$activity.sink { activity in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { buddy.setActivity(claudeOn() ? activity : .idle) }
            }
        }
        store.claude.start()
        weekendSink = store.objectWillChange.merge(with: store.pomodoro.objectWillChange, store.spotify.objectWillChange).sink { [weak self] _ in
            DispatchQueue.main.async { self?.syncCompact() }
        }

        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let show = UserDefaults.standard.bool(forKey: NotchGeometry.sideLabelsKey)
                if self.island.geometry.sideLabels != show {
                    withAnimation(IslandModel.closeSpring) { self.island.geometry.sideLabels = show }
                }
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.placePanel() }
        }

        tracker = MouseTracker { [weak self] point in self?.mouseMoved(to: point) }
        store.start()
        // Na demonstração não avisa de versão nova (apareceria na gravação).
        if !Demo.isOn {
            UpdateChecker.shared.onAlert = { [weak self] alert in self?.island.present(alert) }
            UpdateChecker.shared.start()
        }

        // Depuração: salva em PNG o que a janela está desenhando de verdade (estado fechado).
        if let index = CommandLine.arguments.firstIndex(of: "--dump"), CommandLine.arguments.count > index + 1 {
            let url = URL(fileURLWithPath: CommandLine.arguments[index + 1])
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let view = self?.panel.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: url)
            }
        }

        // Depuração: abre o editor e salva a janela dele em PNG.
        if let index = CommandLine.arguments.firstIndex(of: "--dump-editor"), CommandLine.arguments.count > index + 2 {
            let url = URL(fileURLWithPath: CommandLine.arguments[index + 1])
            // "galeria", "geral", "tipo:<widget>" ou "vaga:<n>" (widget n da ilha selecionado).
            UserDefaults.standard.set(CommandLine.arguments[index + 2], forKey: EditorView.focusKey)
            openEditor(activate: false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let view = self?.editorWindow?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: url)
            }
        }

        if let index = CommandLine.arguments.firstIndex(of: "--demo-alert") {
            let kind = CommandLine.arguments.dropFirst(index + 1).first ?? ""
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                switch kind {
                case "claude":
                    // Passa por todos os humores do bichinho, 3 s cada.
                    let moods: [Buddy.Mood] = [.thinking, .working, .talking, .waiting, .done, .warning, .error, .happy, .idle, .sleeping]
                    for (i, mood) in moods.enumerated() {
                        DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 3) {
                            self?.island.buddy.react(mood, for: 3.2)
                        }
                    }
                case "confetti":
                    self?.island.present(IslandAlert(icon: "sparkles", title: tr("Dia completo!"),
                                                     subtitle: tr("Todos os 5 hábitos feitos. Mandou bem."), tint: .sol, mascot: .confetti))
                default:
                    self?.island.present(IslandAlert(icon: "clock.fill", title: tr("Agora: Projeto"),
                                                     subtitle: tr("14:00 · Depois: 17:00 Leitura"), tint: .aqua))
                }
            }
        }
    }

    /// Prefere a tela com notch (a do MacBook); sem ela, usa a tela da barra de menu.
    private func placePanel() {
        let target = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first
        guard let target else { return }
        screen = target
        var geometry = NotchGeometry(screen: target)
        geometry.compact = store.isWeekend
        geometry.fit(widgets: store.data.layout, habitCount: store.todayHabits.count)
        geometry.sideLabels = UserDefaults.standard.bool(forKey: NotchGeometry.sideLabelsKey)
        island.geometry = geometry
        panel.attach(to: target)
        panel.orderFrontRegardless()
    }

    private func syncCompact() {
        if island.geometry.compact != store.isWeekend { island.geometry.compact = store.isWeekend }
        var fitted = island.geometry
        fitted.fit(widgets: store.data.layout, habitCount: store.todayHabits.count)
        fitted.timerActive = store.pomodoro.isActive
        fitted.musicPlaying = store.spotify.showsInIsland
        if fitted != island.geometry {
            withAnimation(IslandModel.closeSpring) { island.geometry = fitted }
        }
    }

    private func mouseMoved(to point: NSPoint) {
        guard let screen else { return }
        let inside = island.holdOpen || island.geometry.hitRect(for: island.state, in: screen.frame).contains(point)
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        island.mouseInside(inside)
    }
}
