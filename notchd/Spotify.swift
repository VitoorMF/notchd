import AppKit
import SwiftUI

/// Música tocando no app do Spotify, lida via AppleScript.
///
/// O Spotify avisa por notificação distribuída sempre que troca de faixa ou pausa,
/// então não fica consultando: só pergunta ao ligar, depois de cada aviso (para pegar a capa)
/// e ao apertar um botão. Só funciona com o widget na ilha (`enabled`), para o macOS
/// não pedir permissão de Automação a quem não usa.
@MainActor
final class SpotifyMonitor: ObservableObject {
    struct Track: Equatable {
        var id: String
        var name: String
        var artist: String
        var album: String
        /// Segundos.
        var duration: Double
        var artworkURL: URL?
    }

    enum Status: Equatable {
        /// Spotify fechado.
        case closed
        /// Aberto, mas sem faixa carregada.
        case idle
        case loaded
        /// O usuário negou a permissão de Automação.
        case denied
    }

    nonisolated static let bundleID = "com.spotify.client"

    @Published private(set) var status: Status = .closed
    @Published private(set) var track: Track?
    @Published private(set) var isPlaying = false
    @Published private(set) var artwork: NSImage?
    /// Posição (s) em `positionDate`; a posição atual é extrapolada enquanto toca.
    private var position: Double = 0
    private var positionDate = Date()
    /// Volume do Spotify (0–100), não o do Mac.
    @Published private(set) var volume = 70
    /// Quando o volume foi mudado por aqui: logo depois, a leitura do Spotify ainda pode trazer o valor antigo.
    private var volumeSetDate = Date.distantPast
    private var volumeSending = false

    var enabled = false {
        didSet {
            guard enabled != oldValue else { return }
            if enabled { refresh() } else { reset() }
        }
    }

    /// Acabou de trocar de música: a ilha fechada abre as laterais por alguns segundos.
    @Published private(set) var announcing = false
    private var announceTask: Task<Void, Never>?
    static let announceDuration: Double = 4

    var showsInIsland: Bool { enabled && status == .loaded && announcing }

    private func announce() {
        announceTask?.cancel()
        withAnimation(.spring(duration: 0.4, bounce: 0.2)) { announcing = true }
        announceTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.announceDuration))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 0.4, bounce: 0)) { self?.announcing = false }
        }
    }

    private let queue = DispatchQueue(label: "notchd.spotify")
    /// Só para o snapshot: dados fixos, sem falar com o Spotify.
    private var previewMode = false

    func setPreview(_ track: Track?, playing: Bool, position: Double, artwork: NSImage?) {
        previewMode = true
        enabled = true
        announcing = track != nil
        status = track == nil ? .closed : .loaded
        self.track = track
        isPlaying = playing
        self.position = position
        positionDate = Date()
        self.artwork = artwork
    }

    /// Demonstração: põe uma faixa de mentira tocando, sem falar com o Spotify.
    /// Com `announced`, aparece na ilha fechada como numa troca de música de verdade.
    func previewChange(to track: Track, artwork: NSImage?, position: Double = 0, announced: Bool) {
        previewMode = true
        enabled = true
        status = .loaded
        self.track = track
        isPlaying = true
        self.position = position
        positionDate = Date()
        self.artwork = artwork
        if announced { announce() } else { announcing = false }
    }

    private var observers: [NSObjectProtocol] = []
    private var artworkFor: URL?

    init() {
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main
        ) { [weak self] note in
            let info = note.userInfo ?? [:]
            MainActor.assumeIsolated { self?.apply(notification: info) }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == SpotifyMonitor.bundleID else { return }
            MainActor.assumeIsolated { self?.reset() }
        })
    }

    func currentPosition(at date: Date = Date()) -> Double {
        guard let track else { return 0 }
        let value = isPlaying ? position + date.timeIntervalSince(positionDate) : position
        return min(max(0, value), track.duration)
    }

    // MARK: Controles

    func playPause() {
        // Atualiza já, sem esperar o aviso do Spotify, para o botão responder na hora.
        if track != nil {
            position = currentPosition()
            positionDate = Date()
            isPlaying.toggle()
            // O Spotify ainda responde com o estado antigo por um instante: sem ignorar isso,
            // o ícone voltaria e trocaria de novo (play e pause brigando no botão).
            playSetDate = Date()
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.playSettle + 0.1) { [weak self] in self?.refresh() }
        }
        send("playpause")
    }

    /// Quando o botão de tocar/pausar foi clicado aqui, e por quanto tempo vale o que ele pôs.
    private var playSetDate = Date.distantPast
    private static let playSettle: TimeInterval = 1

    /// Estado vindo do Spotify; logo depois de um clique aqui, o do clique prevalece.
    private func setPlaying(fromSpotify playing: Bool) {
        guard Date().timeIntervalSince(playSetDate) > Self.playSettle else { return }
        if isPlaying != playing { isPlaying = playing }
    }

    func next() { send("next track") }
    func previous() { send("previous track") }

    /// Muda na hora por aqui e manda ao Spotify; arrastando, só o valor mais recente segue.
    func setVolume(_ value: Int) {
        let value = min(max(value, 0), 100)
        guard value != volume else { return }
        volume = value
        volumeSetDate = Date()
        pushVolume()
    }

    func adjustVolume(by delta: Int) { setVolume(volume + delta) }

    private func pushVolume() {
        guard !previewMode, !volumeSending, Self.isRunning else { return }
        let target = volume
        volumeSending = true
        queue.async {
            var error: NSDictionary?
            NSAppleScript(source: "tell application \"Spotify\" to set sound volume to \(target)")?.executeAndReturnError(&error)
            let code = error?[NSAppleScript.errorNumber] as? Int
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                volumeSending = false
                if code == -1743 { status = .denied } else if volume != target { pushVolume() }
            }
        }
    }

    func openApp() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    static var isInstalled: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil }

    private static var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    // MARK: Leitura

    private func reset() {
        status = .closed
        track = nil
        isPlaying = false
        artwork = nil
        artworkFor = nil
    }

    /// Pergunta tudo ao Spotify. Nunca roda com ele fechado: o AppleScript o abriria.
    func refresh() {
        guard enabled, !previewMode else { return }
        guard Self.isRunning else { reset(); return }
        let source = """
        tell application "Spotify"
            set s to player state as string
            if s is "stopped" then return s
            set t to current track
            return s & linefeed & (id of t) & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (album of t) & linefeed & (duration of t) & linefeed & (player position as string) & linefeed & (artwork url of t) & linefeed & (sound volume as string)
        end tell
        """
        queue.async {
            var error: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue
            let code = error?[NSAppleScript.errorNumber] as? Int
            DispatchQueue.main.async { [weak self] in
                self?.apply(script: result, errorCode: code)
            }
        }
    }

    private func apply(script: String?, errorCode: Int?) {
        if errorCode == -1743 { status = .denied; track = nil; isPlaying = false; return }
        guard let script else { return }
        let lines = script.components(separatedBy: "\n")
        guard lines.count >= 8 else {
            status = .idle; track = nil; isPlaying = false
            return
        }
        let number: (String) -> Double = { Double($0.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        let new = Track(id: lines[1], name: lines[2], artist: lines[3], album: lines[4],
                        duration: number(lines[5]) / 1000, artworkURL: URL(string: lines[7]))
        let playing = lines[0] == "playing"
        // Música nova (não a primeira leitura ao ligar) e tocando: mostra na ilha fechada.
        let changed = new.id != track?.id && (track != nil || status == .idle)
        status = .loaded
        if track != new { track = new }
        setPlaying(fromSpotify: playing)
        if changed && playing { announce() }
        position = number(lines[6])
        positionDate = Date()
        // O Spotify costuma devolver um a menos do que recebeu: diferença de 1 não conta.
        if lines.count >= 9, let read = Int(lines[8]), abs(read - volume) > 1,
           !volumeSending, Date().timeIntervalSince(volumeSetDate) > 1.5 {
            volume = read
        }
        loadArtwork(new.artworkURL)
    }

    private func apply(notification info: [AnyHashable: Any]) {
        guard enabled else { return }
        let state = info["Player State"] as? String ?? ""
        if state == "Stopped" {
            status = Self.isRunning ? .idle : .closed
            track = nil; isPlaying = false
            return
        }
        setPlaying(fromSpotify: state == "Playing")
        if let seconds = info["Playback Position"] as? Double {
            position = seconds
            positionDate = Date()
        }
        // A notificação não traz a capa: pede o resto ao Spotify.
        refresh()
    }

    private func loadArtwork(_ url: URL?) {
        guard url != artworkFor else { return }
        artworkFor = url
        guard let url else { artwork = nil; return }
        Task {
            guard let (data, _) = try? await URLSession.shared.data(from: url), let image = NSImage(data: data) else { return }
            if artworkFor == url { withAnimation(.easeOut(duration: 0.25)) { artwork = image } }
        }
    }

    private func send(_ command: String) {
        guard !previewMode else { return }
        guard Self.isRunning else { openApp(); return }
        let source = "tell application \"Spotify\" to \(command)"
        queue.async {
            var error: NSDictionary?
            NSAppleScript(source: source)?.executeAndReturnError(&error)
            let code = error?[NSAppleScript.errorNumber] as? Int
            DispatchQueue.main.async { [weak self] in
                if code == -1743 { self?.status = .denied } else { self?.refresh() }
            }
        }
    }
}

// MARK: - Widget

/// A logo do Spotify, convertida do SVG oficial (caixa de 64 × 64): círculo com as três
/// faixas vazadas. Pintar com `eoFill` para as faixas ficarem vazadas em qualquer cor.
struct SpotifyLogo: Shape {
    func path(in rect: CGRect) -> Path {
        let size = min(rect.width, rect.height)
        let scale = size / 64
        let ox = rect.midX - size / 2, oy = rect.midY - size / 2
        func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * scale, y: oy + y * scale) }
        var p = Path()
        p.move(to: q(32, 0))
        p.addCurve(to: q(0, 32), control1: q(14.3, 0), control2: q(0, 14.337))
        p.addCurve(to: q(32, 64), control1: q(0, 49.7), control2: q(14.337, 64))
        p.addCurve(to: q(64, 32), control1: q(49.7, 64), control2: q(64, 49.663))
        p.addCurve(to: q(32, 0), control1: q(64, 14.337), control2: q(49.663, 0))
        p.closeSubpath()
        p.move(to: q(46.68, 46.184))
        p.addCurve(to: q(43.927, 46.834), control1: q(46.107, 47.14), control2: q(44.883, 47.407))
        p.addCurve(to: q(15.787, 43.737), control1: q(36.395, 42.246), control2: q(26.952, 41.214))
        p.addCurve(to: q(13.417, 42.247), control1: q(14.717, 43.967), control2: q(13.647, 43.317))
        p.addCurve(to: q(14.907, 39.877), control1: q(13.187, 41.177), control2: q(13.837, 40.107))
        p.addCurve(to: q(45.989, 43.433), control1: q(27.103, 37.087), control2: q(37.577, 38.271))
        p.addCurve(to: q(46.9058, 44.6664), control1: q(46.4467, 43.7056), control2: q(46.7767, 44.1495))
        p.addCurve(to: q(46.677, 46.186), control1: q(47.035, 45.1832), control2: q(46.9526, 45.7301))
        p.closeSubpath()
        p.move(to: q(50.58, 37.467))
        p.addCurve(to: q(47.14, 38.307), control1: q(49.854, 38.652), control2: q(48.324, 38.997))
        p.addCurve(to: q(15.255, 34.56), control1: q(38.538, 33.031), control2: q(25.424, 31.502))
        p.addCurve(to: q(12.158, 32.916), control1: q(13.917, 34.942), control2: q(12.541, 34.216))
        p.addCurve(to: q(13.84, 29.819), control1: q(11.776, 31.578), control2: q(12.502, 30.202))
        p.addCurve(to: q(49.816, 34.063), control1: q(25.462, 26.302), control2: q(39.914, 27.984))
        p.addCurve(to: q(50.581, 37.466), control1: q(50.963, 34.751), control2: q(51.306, 36.28))
        p.closeSubpath()
        p.move(to: q(50.924, 28.367))
        p.addCurve(to: q(13.724, 24.659), control1: q(40.601, 22.25), control2: q(23.588, 21.677))
        p.addCurve(to: q(9.977, 22.671), control1: q(12.156, 25.156), control2: q(10.474, 24.239))
        p.addCurve(to: q(11.965, 18.924), control1: q(9.48, 21.103), control2: q(10.397, 19.421))
        p.addCurve(to: q(53.945, 23.206), control1: q(23.282, 15.484), control2: q(42.092, 16.171))
        p.addCurve(to: q(54.977, 27.296), control1: q(55.36, 24.046), control2: q(55.818, 25.882))
        p.addCurve(to: q(50.924, 28.366), control1: q(54.212, 28.749), control2: q(52.339, 29.208))
        p.closeSubpath()
        return p
    }
}

extension Color {
    static let spotifyGreen = Color(red: 0x1E / 255, green: 0xD7 / 255, blue: 0x60 / 255)
}

/// Texto de uma linha que, se não couber, rola devagar para a esquerda e recomeça,
/// com as bordas esmaecidas. Se couber, fica parado.
struct MarqueeText: View {
    let text: String
    let font: Font
    var speed: Double = 28   // pontos por segundo
    var gap: CGFloat = 36
    var pause: Double = 2.2  // parado no começo de cada volta
    @State private var textWidth: CGFloat = 0
    @State private var start = Date()

    var body: some View {
        GeometryReader { proxy in
            let box = proxy.size.width
            let overflow = textWidth > box + 1
            Group {
                if overflow {
                    TimelineView(.animation(minimumInterval: 1 / 60)) { context in
                        let travel = Double(textWidth + gap) / speed
                        let t = context.date.timeIntervalSince(start).truncatingRemainder(dividingBy: pause + travel)
                        let x = t < pause ? 0 : -CGFloat((t - pause) * speed)
                        // Esmaece a esquerda só enquanto rola, para não comer a primeira letra parada.
                        let left = min(1, -x / 12) * 0.06
                        HStack(spacing: gap) { label; label }
                            .offset(x: x)
                            .frame(width: box, alignment: .leading)
                            .mask(
                                LinearGradient(stops: [
                                    .init(color: left > 0 ? .clear : .black, location: 0),
                                    .init(color: .black, location: max(0.001, left)),
                                    .init(color: .black, location: 0.88), .init(color: .clear, location: 1),
                                ], startPoint: .leading, endPoint: .trailing)
                            )
                    }
                } else {
                    label
                }
            }
            .frame(width: box, alignment: .leading)
        }
        .frame(height: lineHeight)
        .clipped()
        .background(
            label.hidden().fixedSize().background(GeometryReader { p in
                Color.clear.onAppear { textWidth = p.size.width }
                    .onChange(of: p.size.width) { _, w in textWidth = w }
            })
        )
        .onChange(of: text) { _, _ in start = Date() }
        .accessibilityLabel(text)
    }

    private var label: some View {
        Text(text).font(font).lineLimit(1).fixedSize()
    }

    private var lineHeight: CGFloat { 17 }
}

struct SpotifyWidget: View {
    @ObservedObject var spotify: SpotifyMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                SpotifyLogo()
                    .fill(Color.spotifyGreen, style: FillStyle(eoFill: true))
                    .frame(width: 12, height: 12)
                WidgetTitle(text: tr("TOCANDO AGORA"))
                Spacer()
                if spotify.status == .loaded {
                    VolumeControl(spotify: spotify)
                        .padding(.trailing, 4)
                    Equalizer(playing: spotify.isPlaying, tint: .spotifyGreen)
                        .frame(width: 14, height: 10)
                }
            }
            switch spotify.status {
            case .loaded:
                if let track = spotify.track { player(track) }
            case .closed:
                empty(tr("Spotify fechado"), button: SpotifyMonitor.isInstalled ? tr("Abrir Spotify") : nil) { spotify.openApp() }
            case .idle:
                empty(tr("Nada tocando"), button: tr("Tocar")) { spotify.playPause() }
            case .denied:
                empty(tr("Sem permissão para controlar o Spotify"), button: tr("Abrir Ajustes")) { spotify.openAutomationSettings() }
            }
        }
        .widgetTile()
    }

    private func player(_ track: SpotifyMonitor.Track) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Artwork(image: spotify.artwork, size: 50, radius: 8)
                VStack(alignment: .leading, spacing: 2) {
                    MarqueeText(text: track.name, font: .system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(track.artist)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .opensOnClick(tr("Abrir o Spotify")) { spotify.openApp() }
            .padding(.top, 10)

            Spacer(minLength: 6)

            TimelineView(.periodic(from: .now, by: 1)) { context in
                let position = spotify.currentPosition(at: context.date)
                VStack(spacing: 4) {
                    ThinBar(fraction: track.duration > 0 ? position / track.duration : 0, tint: .spotifyGreen)
                    HStack {
                        Text(Self.time(position))
                        Spacer()
                        Text("-" + Self.time(max(0, track.duration - position)))
                    }
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.4))
                }
            }

            HStack(spacing: 14) {
                Spacer()
                control("backward.fill", size: 12) { spotify.previous() }
                Button { spotify.playPause() } label: {
                    Image(systemName: spotify.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.black)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 32, height: 32)
                        .background(Color.white, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(PressStyle())
                control("forward.fill", size: 12) { spotify.next() }
                Spacer()
            }
            .padding(.top, 6)
        }
        // O volume pode ter mudado no próprio Spotify, que não avisa: confere ao abrir.
        .onAppear { spotify.refresh() }
    }

    private func control(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    private func empty(_ text: String, button: String?, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                Artwork(image: nil, size: 40, radius: 8)
                Text(text)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let button {
                Button(action: action) {
                    Text(button)
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.spotifyGreen, in: Capsule())
                }
                .buttonStyle(PressStyle())
            }
            Spacer(minLength: 0)
        }
    }

    static func time(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Volume do Spotify: o alto-falante silencia ao clicar, a barrinha se arrasta, e rolar por cima muda aos poucos.
private struct VolumeControl: View {
    @ObservedObject var spotify: SpotifyMonitor
    @State private var hovering = false
    @State private var beforeMute = 50

    private static let barWidth: CGFloat = 40
    /// A linha do título é baixa: a área de clique sobra este tanto para cima e para baixo.
    private static let reach: CGFloat = 7

    var body: some View {
        let volume = spotify.volume
        let tint = Color.white.opacity(hovering ? 0.9 : 0.45)
        HStack(spacing: 3) {
            Button {
                if volume > 0 { beforeMute = volume; spotify.setVolume(0) } else { spotify.setVolume(beforeMute) }
            } label: {
                Image(systemName: volume == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill", variableValue: Double(volume) / 100)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(tint)
                    .frame(width: 15, height: 10, alignment: .leading)
                    .padding(.vertical, Self.reach)
                    .contentShape(Rectangle())
                    .padding(.vertical, -Self.reach)
            }
            .buttonStyle(PressStyle())

            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule().fill(tint)
                    .frame(width: volume > 0 ? max(3, Self.barWidth * CGFloat(volume) / 100) : 0)
            }
            .frame(width: Self.barWidth, height: 3)
            .frame(height: 10)
            .overlay(alignment: .leading) {
                // Bolinha de arrastar: só aparece com o mouse em cima.
                Circle().fill(Color.white)
                    .frame(width: 7, height: 7)
                    .offset(x: min(max(Self.barWidth * CGFloat(volume) / 100 - 3.5, 0), Self.barWidth - 7))
                    .opacity(hovering ? 1 : 0)
            }
            .padding(.vertical, Self.reach)
            .contentShape(Rectangle())
            .horizontalDrag { fraction in spotify.setVolume(Int((fraction * 100).rounded())) }
            .padding(.vertical, -Self.reach)
        }
        .animation(.snappy(duration: 0.12), value: volume)
        .animation(.easeOut(duration: 0.12), value: hovering)
        .onHover { hovering = $0 }
        .scrubbable(drag: false, cursor: nil) { d, fine in spotify.adjustVolume(by: d * (fine ? 1 : 5)) }
        .help(tr("Volume: role ou arraste · clique no alto-falante para silenciar"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Volume"))
        .accessibilityValue("\(volume)%")
        .accessibilityAdjustableAction { direction in
            spotify.adjustVolume(by: direction == .increment ? 5 : -5)
        }
    }
}

/// Clicar ou arrastar na horizontal por cima dá a posição do cursor na largura, de 0 a 1.
///
/// Pega o mouse direto no AppKit (como o `Scrubbable` faz com a rolagem): o cartão do widget tem
/// um gesto de reordenar com prioridade, que tomaria um `DragGesture` do SwiftUI aqui dentro.
private struct HorizontalDrag: ViewModifier {
    let onChange: (CGFloat) -> Void
    @State private var box = Box()

    final class Box {
        var onChange: ((CGFloat) -> Void)?
        var monitor: Any?
        /// Na janela, com a escala da ilha já aplicada.
        var frame = CGRect.zero
        var hovering = false
        var tracking = false
    }

    func body(content: Content) -> some View {
        let _ = (box.onChange = onChange)
        content
            .background(GeometryReader { proxy in
                let frame = proxy.frame(in: .global)
                Color.clear
                    .onAppear { box.frame = frame }
                    .onChange(of: frame) { _, new in box.frame = new }
            })
            .onHover { inside in
                box.hovering = inside
                if inside { start() } else if !box.tracking { stop() }
            }
            .onDisappear(perform: stop)
    }

    private func start() {
        guard box.monitor == nil else { return }
        let box = self.box
        box.monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { event in
            switch event.type {
            case .leftMouseDown where box.hovering:
                box.tracking = true
            case .leftMouseDragged where box.tracking:
                break
            case .leftMouseUp where box.tracking:
                box.tracking = false
                // Soltou fora da barra: já pode parar de ouvir.
                if !box.hovering, let monitor = box.monitor { NSEvent.removeMonitor(monitor); box.monitor = nil }
                return nil
            default:
                return event
            }
            if box.frame.width > 0 {
                box.onChange?(min(max((event.locationInWindow.x - box.frame.minX) / box.frame.width, 0), 1))
            }
            return nil
        }
    }

    private func stop() {
        if let monitor = box.monitor { NSEvent.removeMonitor(monitor) }
        box.monitor = nil
        box.tracking = false
    }
}

private extension View {
    func horizontalDrag(_ onChange: @escaping (CGFloat) -> Void) -> some View {
        modifier(HorizontalDrag(onChange: onChange))
    }
}

/// Botão que encolhe um pouco ao apertar.
private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(duration: 0.2, bounce: 0.4), value: configuration.isPressed)
    }
}

/// Capa do disco, ou uma nota musical no lugar enquanto ela não chega.
struct Artwork: View {
    let image: NSImage?
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.white.opacity(0.08))
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.35))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// Barrinhas de equalizador: dançam enquanto toca, baixam na pausa.
struct Equalizer: View {
    let playing: Bool
    var tint: Color = .spotifyGreen
    var bars = 4

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !playing)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            GeometryReader { proxy in
                let gap = proxy.size.width * 0.12
                let width = (proxy.size.width - gap * CGFloat(bars - 1)) / CGFloat(bars)
                HStack(alignment: .bottom, spacing: gap) {
                    ForEach(0..<bars, id: \.self) { i in
                        let phase = Double(i) * 1.7
                        let level = playing
                            ? 0.3 + 0.7 * abs(sin(t * (5.1 + Double(i) * 1.3) + phase) * cos(t * 2.3 + phase * 0.5))
                            : 0.18
                        Capsule()
                            .fill(tint)
                            .frame(width: width, height: max(width, proxy.size.height * level))
                    }
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .animation(.easeOut(duration: 0.3), value: playing)
    }
}

/// Ilha fechada ao trocar de música: capa à esquerda do notch, equalizador à direita.
struct SpotifyClosedContent: View {
    @ObservedObject var spotify: SpotifyMonitor
    let sideWidth: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            Artwork(image: spotify.artwork, size: 18, radius: 5)
                .frame(width: sideWidth)
            Spacer(minLength: 0)
            Equalizer(playing: spotify.isPlaying)
                .frame(width: 16, height: 12)
                .frame(width: sideWidth)
        }
        .frame(maxHeight: .infinity)
        .help(spotify.track.map { "\($0.name) · \($0.artist)" } ?? "")
    }
}
