import SwiftUI

// MARK: - Bichinho do Claude

/// Humor do bichinho que mora embaixo do notch, a partir do que o Claude está fazendo.
/// `nil` em `Buddy.mood` quer dizer escondido dentro do notch.
@MainActor
final class Buddy: ObservableObject {
    enum Mood: Equatable, CaseIterable {
        /// Esperando o modelo: lâmpada acesa.
        case thinking
        /// Rodando ferramenta: capacete e picareta.
        case working
        /// Escrevendo a resposta: balãozinho.
        case talking
        /// Terminou a vez: cutuca a tela.
        case done
        /// Esperando você (pergunta ou permissão): acena com um "?" piscando.
        case waiting
        /// Parado, piscando.
        case idle
        /// Parado há um tempo: dorme antes de voltar para dentro.
        case sleeping
        /// Bateu o limite: caído, "ERROR".
        case error
        /// O limite renovou: pula de alegria.
        case happy
        /// 80 % do limite: suando.
        case warning
    }

    @Published private(set) var mood: Mood?

    /// Ajuste: "always" fica à mostra enquanto o Claude trabalha; "events" só sai nos avisos.
    static let modeKey = "buddyMode"
    static var alwaysShown: Bool { (UserDefaults.standard.string(forKey: modeKey) ?? "always") == "always" }

    private var activity: ClaudeMonitor.Activity = .idle
    private var event: (mood: Mood, until: Date)?
    private var calmSince: Date?
    private var timer: Timer?

    /// Parado: pisca por um tempo, dorme e depois se esconde.
    static let idleFor: TimeInterval = 40
    static let sleepFor: TimeInterval = 30

    init() {
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func setActivity(_ activity: ClaudeMonitor.Activity) {
        self.activity = activity
        update()
    }

    /// Um acontecimento passageiro (terminou, limite…) por cima do estado de trabalho.
    func react(_ mood: Mood, for seconds: TimeInterval) {
        event = (mood, Date().addingTimeInterval(seconds))
        update()
    }

    /// Força um humor (só para a demonstração).
    func show(_ mood: Mood) {
        react(mood, for: 6)
    }

    private func update() {
        let now = Date()
        var next: Mood?
        if let event, event.until > now {
            next = event.mood
            calmSince = nil
        } else {
            if event != nil {
                event = nil
                // Só nos avisos: acabou o evento, volta para dentro na hora.
                calmSince = Self.alwaysShown ? now : nil
                if !Self.alwaysShown { mood = nil }
            }
            // Esperando você aparece mesmo no modo "só nos avisos": é um aviso que dura.
            switch Self.alwaysShown || activity == .waiting ? activity : .idle {
            case .waiting: next = .waiting; calmSince = nil
            case .working: next = .working; calmSince = nil
            case .thinking: next = .thinking; calmSince = nil
            case .talking: next = .talking; calmSince = nil
            case .idle:
                if (mood == nil && calmSince == nil) || !Self.alwaysShown {
                    next = nil
                    calmSince = nil
                } else {
                    let since = calmSince ?? now
                    calmSince = since
                    let calm = now.timeIntervalSince(since)
                    next = calm < Self.idleFor ? .idle : (calm < Self.idleFor + Self.sleepFor ? .sleeping : nil)
                    if next == nil { calmSince = nil }
                }
            }
        }
        if next != mood { mood = next }
    }
}

/// O bichinho pendurado embaixo do notch. Sempre montado: entra e sai descendo e subindo,
/// e cada humor tem a sua animação em loop.
///
/// Fica atrás da ilha (desenhado antes dela); o topo desta view encosta na borda de baixo do notch.
struct BuddyView: View {
    let mood: Buddy.Mood?
    @State private var shown: Buddy.Mood?
    @State private var drop: CGFloat = 0
    /// Quando entrou no humor atual e quando saiu do notch (para o balanço de chegada).
    @State private var since = Date()
    @State private var appeared = Date()

    /// Só para o snapshot: desenha num instante fixo, já fora do notch.
    static var frozen: TimeInterval?

    var body: some View {
        Group {
            if let frozen = Self.frozen, let mood {
                BuddySprite(mood: mood, t: frozen)
                    .rotationEffect(.degrees(Self.tilt(mood, t: frozen)), anchor: Self.feet)
            } else if let shown {
                TimelineView(.animation(minimumInterval: 1 / 60, paused: drop == 0 && mood == nil)) { timeline in
                    let t = timeline.date.timeIntervalSince(since)
                    let age = timeline.date.timeIntervalSince(appeared)
                    let motion = Self.motion(shown, t: t, age: age)
                    BuddySprite(mood: shown, t: t)
                        .scaleEffect(x: motion.scaleX, y: motion.scaleY, anchor: Self.feet)
                        .rotationEffect(.degrees(motion.tilt), anchor: Self.feet)
                }
                // Sai do notch girando para fora e volta girando para dentro; a mola dá o quique.
                .rotationEffect(.degrees(Double(1 - drop) * -70), anchor: .top)
                .offset(y: (drop - 1) * (BuddySprite.size.height + 4))
            }
        }
        .frame(width: BuddySprite.size.width, height: BuddySprite.size.height, alignment: .top)
        .allowsHitTesting(false)
        .onAppear { apply(mood) }
        .onChange(of: mood) { _, new in apply(new) }
    }

    /// Onde os pés seguram a borda: o meio de cima do corpo.
    static let feet = UnitPoint(x: 0.5, y: 0)

    /// Pendurado no canto, inclinado para dentro e balançando como um pêndulo.
    /// Caído (limite) fica reto no "chão".
    static func tilt(_ mood: Buddy.Mood, t: TimeInterval) -> Double {
        motion(mood, t: t, age: 10).tilt
    }

    /// Movimento do corpo todo num instante:
    /// - ao chegar, um balanço grande que vai amortecendo;
    /// - respiração (estica e encolhe de leve);
    /// - ao trocar de humor, um "pop" que cresce e volta;
    /// - no "terminou", o corpo sacode junto com cada cutucada.
    static func motion(_ mood: Buddy.Mood, t: TimeInterval, age: TimeInterval) -> (tilt: Double, scaleX: CGFloat, scaleY: CGFloat) {
        let pop = 1 + 0.16 * exp(-6 * t) * sin(14 * t)
        if mood == .error {
            let squash = 1 + 0.25 * exp(-5 * t) * sin(18 * t)
            return (0, CGFloat(pop / squash), CGFloat(pop * squash))
        }
        let arrival = 30 * exp(-2.6 * age) * sin(8 * age)
        let swing: Double
        switch mood {
        case .happy: swing = 12 * sin(t * 7)
        case .working: swing = 3 * sin(t * 2.2) + 2.5 * sin(t * 7.85) // acompanha a picareta
        case .done: swing = 4 * sin(t * 1.7) + 7 * BuddySprite.pokeCurve(t)
        case .sleeping: swing = 6 * sin(t * 0.9)
        case .waiting: swing = 5 * sin(t * 2.4) + 6 * BuddySprite.waveCurve(t)
        default: swing = 4 * sin(t * 1.7)
        }
        let breath = mood == .sleeping ? sin(age * 1.6) * 0.06 : sin(age * 3.2) * 0.035
        return (-38 + arrival + swing, CGFloat(pop * (1 - breath * 0.6)), CGFloat(pop * (1 + breath)))
    }

    private func apply(_ new: Buddy.Mood?) {
        if let new {
            if shown != new { since = Date() }
            if shown == nil || drop < 0.5 { appeared = Date() }
            shown = new
            withAnimation(.spring(duration: 0.6, bounce: 0.45)) { drop = 1 }
        } else {
            withAnimation(.easeIn(duration: 0.35)) { drop = 0 } completion: {
                // `mood` aqui é o valor de quando a saída começou; `drop` é o estado atual.
                // Se ele voltou no meio da saída (hover rápido), drop já é 1 e não some.
                if drop == 0 { shown = nil }
            }
        }
    }
}

/// O desenho em pixels de um humor no instante `t` (segundos desde que entrou nele).
struct BuddySprite: View {
    let mood: Buddy.Mood
    let t: TimeInterval

    /// Tamanho de cada pixel, em pontos.
    static let u: CGFloat = 3
    /// A grade: o corpo ocupa as colunas 9…22 e as linhas 0…8; o resto é espaço para
    /// a picareta, a lâmpada, o balão e os textos.
    static let cols = 32
    static let rows = 13
    static let size = CGSize(width: CGFloat(cols) * u, height: CGFloat(rows) * u)
    static let ox = 9

    static let skin = Color(red: 0.80, green: 0.47, blue: 0.36)
    static let hat = Color(red: 0.96, green: 0.76, blue: 0.27)
    static let wood = Color(red: 0.55, green: 0.36, blue: 0.22)
    static let steel = Color(red: 0.72, green: 0.74, blue: 0.78)
    static let bubble = Color(red: 0.36, green: 0.55, blue: 0.94)
    static let bulb = Color(red: 1.0, green: 0.86, blue: 0.36)
    static let red = Color(red: 0.95, green: 0.28, blue: 0.24)

    var body: some View {
        Canvas { context, _ in
            var pen = Pen(context: context)
            switch mood {
            case .error:
                drawFallen(&pen)
            default:
                drawStanding(&pen)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    // MARK: Corpo em pé

    private func drawStanding(_ pen: inout Pen) {
        // Alegria: balança de um lado para o outro, preso pelos pés.
        // Pendurado pelos pés na borda do notch, de cabeça para baixo.
        pen.flip = true

        let x0 = Self.ox
        // Corpo.
        for y in 0...6 { for x in (x0 + 2)...(x0 + 11) { pen.px(x, y, Self.skin) } }

        // Braços: para cima na alegria; o direito cutuca no "terminou".
        let armRows = mood == .happy ? 0...1 : 2...3
        let reach = mood == .done ? 2.4 * Self.pokeCurve(t) : 0
        for y in armRows {
            pen.px(x0, y, Self.skin); pen.px(x0 + 1, y, Self.skin)
            if mood != .waiting { pen.rect(CGFloat(x0 + 12), CGFloat(y), 2 + reach, 1, Self.skin) }
        }
        if mood == .waiting {
            // Braço direito esticado para longe do notch (de ponta-cabeça, "levantar a mão"), abanando.
            let wave = CGFloat(Self.waveCurve(t)) * 0.9
            pen.rect(CGFloat(x0 + 12), 2, 2, 1, Self.skin)
            pen.rect(CGFloat(x0 + 13) + wave * 0.4, -1, 1, 3, Self.skin)
            pen.rect(CGFloat(x0) + 12.7 + wave, -2.6, 1.6, 1.6, Self.skin) // mãozinha
        }

        // Pernas: 3, 5, 8, 10. Mexem no idle e ao cutucar.
        let walking = mood == .done || (mood == .idle && Int(t / 0.25) % 16 < 4)
        let lift = walking && Int(t / 0.18) % 2 == 1
        for (i, dx) in [3, 5, 8, 10].enumerated() {
            pen.px(x0 + dx, 7, Self.skin)
            if !(lift && i % 2 == 0) { pen.px(x0 + dx, 8, Self.skin) }
        }

        // Olhos.
        let eyeRow: CGFloat = mood == .working ? 2.5 : 1.5
        let eyeXs = [x0 + 3, x0 + 10]
        switch mood {
        case .sleeping:
            for x in eyeXs { pen.rect(CGFloat(x), eyeRow + 0.6, 1.4, 0.35, .black) }
        case .waiting:
            // Olhando para você, bem abertos.
            for x in eyeXs { pen.rect(CGFloat(x) - 0.1, eyeRow - 0.1, 1.2, 1.2, .black) }
        case .thinking:
            // Olhando para cima, para a lâmpada.
            for x in eyeXs { pen.rect(CGFloat(x) + 0.3, eyeRow - 0.4, 1, 1, .black) }
        case .happy:
            // Olhinhos felizes: ^ ^
            for x in eyeXs {
                pen.rect(CGFloat(x) - 0.2, eyeRow + 0.3, 0.5, 0.5, .black)
                pen.rect(CGFloat(x) + 0.3, eyeRow - 0.1, 0.5, 0.5, .black)
                pen.rect(CGFloat(x) + 0.8, eyeRow + 0.3, 0.5, 0.5, .black)
            }
        default:
            let open = blinking ? 0.25 : 1
            for x in eyeXs { pen.rect(CGFloat(x), eyeRow + (1 - open) / 2, 1, open, .black) }
        }

        // Acessórios surgem suavemente ao trocar de humor.
        pen.context.opacity = min(1, t / 0.3)
        switch mood {
        case .working: drawHatAndPick(&pen)
        case .thinking: drawBulb(&pen)
        case .talking: drawBubble(&pen)
        case .done: drawTaps(&pen, reach: reach)
        case .waiting: drawQuestion(&pen)
        case .sleeping: drawZs(&pen)
        case .happy: drawSparkles(&pen)
        case .warning: drawSweat(&pen)
        default: break
        }
    }

    /// 0 → 1 → 0 em cada cutucada: duas rápidas e uma pausa, a cada 1,1 s.
    static func pokeCurve(_ t: TimeInterval) -> Double {
        let phase = t.truncatingRemainder(dividingBy: 1.1)
        func bump(_ start: Double, _ length: Double) -> Double {
            guard phase >= start, phase <= start + length else { return 0 }
            return sin(.pi * (phase - start) / length)
        }
        return max(bump(0.05, 0.2), bump(0.32, 0.2))
    }

    /// Aceno: três balançadas rápidas e uma pausa, a cada 1,6 s.
    static func waveCurve(_ t: TimeInterval) -> Double {
        let phase = t.truncatingRemainder(dividingBy: 1.6)
        return phase < 0.9 ? sin(phase / 0.9 * 3 * 2 * .pi) : 0
    }

    private var blinking: Bool {
        t.truncatingRemainder(dividingBy: 3.2) > 3.05
    }

    // MARK: Acessórios

    private func drawHatAndPick(_ pen: inout Pen) {
        let x0 = Self.ox
        // Capacete por cima das duas primeiras linhas, com aba.
        for x in (x0 + 3)...(x0 + 10) { pen.px(x, 0, Self.hat) }
        for x in (x0 + 1)...(x0 + 12) { pen.px(x, 1, Self.hat) }
        pen.rect(CGFloat(x0 + 6), 0.2, 2, 0.6, Self.hat.opacity(0.6)) // reflexo

        // Picareta na mão direita: sobe devagar e desce rápido.
        // Ângulo do cabo: -75° erguida (para cima e para a direita), +35° batendo embaixo.
        let phase = t.truncatingRemainder(dividingBy: 0.8) / 0.8
        let angle = phase < 0.7 ? 35 - 110 * (phase / 0.7) : -75 + 110 * ((phase - 0.7) / 0.3)
        let hit = phase < 0.1
        let pivot = CGPoint(x: CGFloat(x0 + 14) * Self.u, y: (pen.fy(3, 0)) * Self.u)
        var ctx = pen.context
        ctx.translateBy(x: pivot.x, y: pivot.y + pen.dy)
        ctx.rotate(by: .degrees(pen.flip ? -angle : angle))
        let u = Self.u
        ctx.fill(Path(CGRect(x: 0, y: -u / 2, width: 7 * u, height: u)), with: .color(Self.wood))
        ctx.fill(Path(CGRect(x: 6 * u, y: -3 * u, width: u, height: 6 * u)), with: .color(Self.steel))
        ctx.fill(Path(CGRect(x: 5 * u, y: -3 * u, width: u, height: u)), with: .color(Self.steel))
        ctx.fill(Path(CGRect(x: 5 * u, y: 2 * u, width: u, height: u)), with: .color(Self.steel))
        if hit {
            for (dx, dy) in [(0.0, 0.0), (1.5, -1.0), (2.0, 1.0)] {
                pen.rect(CGFloat(x0 + 20) + dx, 6 + dy, 0.6, 0.6, .white.opacity(0.8))
            }
        }
    }

    private func drawBulb(_ pen: inout Pen) {
        let x = Self.ox + 16, y = 1
        let glow = 0.6 + 0.4 * sin(t * 5)
        let shape = [".YYY.", "YYYYY", "YYYYY", ".YYY.", ".GGG.", "..G.."]
        for (row, line) in shape.enumerated() {
            for (col, ch) in line.enumerated() where ch != "." {
                pen.px(x + col, y + row, ch == "Y" ? Self.bulb : Self.steel)
            }
        }
        pen.rect(CGFloat(x + 1), CGFloat(y + 1), 1, 1, .white.opacity(0.9))
        // Raios piscando.
        for (dx, dy) in [(-1.6, 0.4), (5.6, 0.4), (2.0, -1.4), (-1.0, 3.2), (5.0, 3.2)] {
            pen.rect(CGFloat(x) + dx, CGFloat(y) + dy, 0.6, 0.6, Self.bulb.opacity(glow))
        }
    }

    private func drawBubble(_ pen: inout Pen) {
        let x = CGFloat(Self.ox + 15), y: CGFloat = 0.5
        pen.round(x, y, 7.4, 4.6, radius: 1.2, Self.bubble)
        pen.rect(x - 1, y + 3.2, 1.6, 1, Self.bubble) // rabinho apontando para a boca
        for i in 0..<3 {
            let lift = max(0, sin(t * 6 - Double(i) * 0.9)) * 0.7
            pen.rect(x + 1.2 + CGFloat(i) * 1.9, y + 1.8 - lift, 1.1, 1.1, .white)
        }
    }

    /// Balão amarelo com "?", pulsando.
    private func drawQuestion(_ pen: inout Pen) {
        // Embaixo do corpo, ao lado da mão: longe do notch, onde dá para ver.
        let x = CGFloat(Self.ox) + 2.5, y: CGFloat = -4.6
        let pulse = 0.7 + 0.3 * (0.5 + 0.5 * sin(t * 6))
        pen.context.opacity = min(1, t / 0.3) * pulse
        pen.round(x, y, 5.4, 5.2, radius: 1.4, Self.hat)
        pen.rect(x + 2, y + 4.6, 1.2, 1, Self.hat) // rabinho apontando para o corpo
        pen.text("?", x + 2.7, y + 2.6, size: 13, color: .black, weight: .black, centered: true)
    }

    private func drawTaps(_ pen: inout Pen, reach: CGFloat) {
        guard reach > 1.2 else { return }
        let strength = min(1, (reach - 1.2) / 1.0)
        let x = CGFloat(Self.ox + 14) + reach + 0.4, y: CGFloat = 2.5
        let spread = 1 + 0.6 * strength
        for (dx, dy) in [(0.6, -1.4), (1.2, 0.0), (0.6, 1.4)] {
            pen.rect(x + dx * spread, y + dy * spread, 1, 0.45, .white.opacity(0.9 * strength))
        }
    }

    private func drawZs(_ pen: inout Pen) {
        for i in 0..<3 {
            let phase = (t / 2.4 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
            let x = CGFloat(Self.ox + 15) + CGFloat(phase) * 5 + CGFloat(i)
            let y = 7 - CGFloat(phase) * 6
            pen.text("z", x, y, size: 7 + 4 * phase, color: .white.opacity(1 - phase))
        }
    }

    private func drawSparkles(_ pen: inout Pen) {
        for (i, (dx, dy)) in [(-3.0, 2.0), (16.0, 1.0), (17.5, 6.0), (-2.0, 7.0)].enumerated() {
            let on = sin(t * 8 + Double(i) * 1.7) > 0
            guard on else { continue }
            let x = CGFloat(Self.ox) + dx, y = dy
            pen.rect(x, y - 0.6, 0.5, 1.7, Self.bulb)
            pen.rect(x - 0.6, y, 1.7, 0.5, Self.bulb)
        }
    }

    private func drawSweat(_ pen: inout Pen) {
        let fall = (t / 1.2).truncatingRemainder(dividingBy: 1)
        let x = CGFloat(Self.ox + 12) + 0.3, y = 3.4 - CGFloat(fall) * 3
        pen.rect(x, y, 0.8, 1.2, Color(red: 0.55, green: 0.8, blue: 1).opacity(1 - fall))
        pen.text("!", CGFloat(Self.ox + 15), 0.5, size: 13, color: .sol, weight: .heavy)
    }

    // MARK: Caído (limite)

    private func drawFallen(_ pen: inout Pen) {
        let x0 = Self.ox
        // Tremidinha de vez em quando.
        pen.dx = Int(t / 0.06) % 2 == 0 && t.truncatingRemainder(dividingBy: 2) < 0.3 ? 1 : 0
        for y in 6...8 { for x in (x0 + 1)...(x0 + 12) { pen.px(x, y, Self.skin) } }
        for x in [x0, x0 + 13] { pen.px(x, 8, Self.skin) }
        for x in [x0 + 3, x0 + 5] { pen.px(x, 5, Self.skin) } // perninhas para cima
        for x in [x0 + 8, x0 + 10] { pen.px(x, 5, Self.skin) }
        // Olhos em X.
        for ex in [CGFloat(x0 + 3), CGFloat(x0 + 9)] {
            for k in 0..<3 {
                let d = CGFloat(k) * 0.5
                pen.rect(ex + d, 6.4 + d, 0.5, 0.5, .black)
                pen.rect(ex + 1 - d, 6.4 + d, 0.5, 0.5, .black)
            }
        }
        let blink = t.truncatingRemainder(dividingBy: 1) < 0.65
        if blink { pen.text("ERROR", CGFloat(x0 + 7), 3, size: 9, color: Self.red, weight: .black, centered: true) }
    }
}

/// Desenha na grade de pixels do bichinho.
private struct Pen {
    var context: GraphicsContext
    /// Deslocamentos (o `dx` em pixels inteiros, o `dy` em pontos).
    var dx = 0
    var dy: CGFloat = 0
    /// De ponta-cabeça: espelha na vertical dentro das 9 linhas do corpo (os pés ficam em cima).
    var flip = false

    private var u: CGFloat { BuddySprite.u }

    /// Linha (em pixels) já espelhada, para algo que começa em `y` e tem altura `h`.
    func fy(_ y: CGFloat, _ h: CGFloat) -> CGFloat { flip ? 9 - y - h : y }

    func px(_ x: Int, _ y: Int, _ color: Color) {
        let r = CGRect(x: CGFloat(x + dx) * u, y: fy(CGFloat(y), 1) * u + dy, width: u, height: u)
        context.fill(Path(r.insetBy(dx: -0.15, dy: -0.15)), with: .color(color))
    }

    func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: Color) {
        context.fill(Path(CGRect(x: (x + CGFloat(dx)) * u, y: fy(y, h) * u + dy, width: w * u, height: h * u)), with: .color(color))
    }

    func round(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, radius: CGFloat, _ color: Color) {
        let r = CGRect(x: (x + CGFloat(dx)) * u, y: fy(y, h) * u + dy, width: w * u, height: h * u)
        context.fill(Path(roundedRect: r, cornerRadius: radius * u), with: .color(color))
    }

    func text(_ string: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat, color: Color,
              weight: Font.Weight = .bold, centered: Bool = false) {
        let label = Text(string).font(.system(size: size, weight: weight, design: .monospaced)).foregroundColor(color)
        // O texto não vira; só a posição acompanha o espelho.
        let lineHeight = size / u
        let top = centered ? fy(y, 0) : fy(y, lineHeight)
        context.draw(label, at: CGPoint(x: (x + CGFloat(dx)) * u, y: top * u + dy), anchor: centered ? .center : .topLeading)
    }
}

// MARK: - Confete

/// Confete que cai da ilha por uns 2 s (dia completo).
struct ConfettiBurst: View {
    let width: CGFloat
    @State private var start = Date()

    private struct Piece {
        var x: CGFloat, vx: CGFloat, vy: CGFloat, spin: Double, color: Color, wide: Bool
    }

    private static let colors: [Color] = [.aqua, .coral, .sol, .white]
    private static let lifetime: Double = 2.2

    private let pieces: [Piece] = {
        var generator = SystemRandomNumberGenerator()
        return (0..<34).map { i in
            Piece(
                x: CGFloat.random(in: -0.35...0.35, using: &generator),
                vx: CGFloat.random(in: -60...60, using: &generator),
                vy: CGFloat.random(in: 10...90, using: &generator),
                spin: Double.random(in: -8...8, using: &generator),
                color: colors[i % colors.count],
                wide: i % 3 == 0
            )
        }
    }()

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSince(start)
            Canvas { context, size in
                guard t < Self.lifetime else { return }
                let fade = max(0, 1 - t / Self.lifetime)
                for piece in pieces {
                    let x = size.width / 2 + piece.x * width + piece.vx * t
                    let y = piece.vy * t + 0.5 * 260 * t * t
                    var ctx = context
                    ctx.opacity = fade
                    ctx.translateBy(x: x, y: y)
                    ctx.rotate(by: .radians(piece.spin * t))
                    let rect = piece.wide ? CGRect(x: -4, y: -1.5, width: 8, height: 3) : CGRect(x: -2.5, y: -2.5, width: 5, height: 5)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(piece.color))
                }
            }
        }
        .frame(width: width * 1.4, height: 220)
        .frame(width: width, height: 220, alignment: .top)
        .onAppear { start = Date() }
    }
}
