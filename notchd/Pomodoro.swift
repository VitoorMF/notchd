import AppKit
import SwiftUI

/// Timer de pomodoro: foco → pausa curta, e a cada 4 focos uma pausa longa.
/// Vive no app (não no widget), então continua contando com a ilha fechada.
@MainActor
final class PomodoroTimer: ObservableObject {
    enum Phase {
        case focus, shortBreak, longBreak

        var label: String {
            switch self {
            case .focus: return tr("Foco")
            case .shortBreak: return tr("Pausa")
            case .longBreak: return tr("Pausa longa")
            }
        }

        var tint: Color {
            switch self {
            case .focus: return .coral
            case .shortBreak: return .aqua
            case .longBreak: return .sol
            }
        }

        var icon: String { self == .focus ? "flame.fill" : "cup.and.saucer.fill" }
    }

    /// Durações em minutos.
    struct Settings: Equatable {
        var focus = 25
        var shortBreak = 5
        var longBreak = 15
    }

    static let rounds = 4

    @Published private(set) var phase: Phase = .focus
    @Published private(set) var isRunning = false
    /// Segundos que faltam na fase atual.
    @Published private(set) var remaining: Int
    /// Focos concluídos no ciclo atual (0...4).
    @Published private(set) var completedRounds = 0

    var settings = Settings() {
        didSet { if settings != oldValue { refreshIdle() } }
    }

    var onAlert: ((IslandAlert) -> Void)?

    private var total: Int
    private var endDate: Date?
    private var timer: Timer?

    init() {
        total = Settings().focus * 60
        remaining = total
    }

    /// Há um pomodoro em andamento (rodando ou pausado no meio)?
    var isActive: Bool { isRunning || remaining < total || completedRounds > 0 || phase != .focus }
    var fraction: Double { total > 0 ? 1 - Double(remaining) / Double(total) : 0 }
    var timeText: String { String(format: "%02d:%02d", remaining / 60, remaining % 60) }

    var statusText: String {
        if isRunning { return phase.label }
        return remaining < total ? tr("\(phase.label) · pausado") : tr("\(phase.label) · pronto")
    }

    private func seconds(for phase: Phase) -> Int {
        let minutes: Int
        switch phase {
        case .focus: minutes = settings.focus
        case .shortBreak: minutes = settings.shortBreak
        case .longBreak: minutes = settings.longBreak
        }
        return max(1, minutes) * 60
    }

    /// Mudou a duração no editor: só aplica se a fase ainda não começou.
    private func refreshIdle() {
        guard !isRunning, remaining == total else { return }
        total = seconds(for: phase)
        remaining = total
    }

    // MARK: Controles

    func toggle() {
        if isRunning { pause() } else { start() }
    }

    func reset() {
        stopClock()
        phase = .focus
        completedRounds = 0
        total = seconds(for: .focus)
        remaining = total
    }

    /// Pula para a próxima fase, mantendo rodando se já estava.
    func skip() {
        advance(autoStart: isRunning)
    }

    private func start() {
        // Conta a partir de um horário final: não atrasa se o Mac dormir ou o app engasgar.
        endDate = Date().addingTimeInterval(TimeInterval(remaining))
        isRunning = true
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        // Modo comum: continua contando enquanto um menu está aberto ou um widget é arrastado.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func pause() {
        tick()
        stopClock()
    }

    private func stopClock() {
        timer?.invalidate()
        timer = nil
        endDate = nil
        isRunning = false
    }

    private func tick() {
        guard let endDate else { return }
        let left = Int(endDate.timeIntervalSinceNow.rounded(.up))
        if left <= 0 {
            let finished = phase
            // A pausa começa sozinha; o próximo foco espera você apertar o play.
            advance(autoStart: finished == .focus)
            announce(finished: finished)
        } else if left != remaining {
            remaining = left
        }
    }

    private func advance(autoStart: Bool) {
        stopClock()
        switch phase {
        case .focus:
            completedRounds += 1
            phase = completedRounds >= Self.rounds ? .longBreak : .shortBreak
        case .shortBreak:
            phase = .focus
        case .longBreak:
            phase = .focus
            completedRounds = 0
        }
        total = seconds(for: phase)
        remaining = total
        if autoStart { start() }
    }

    private func announce(finished: Phase) {
        NSSound(named: "Glass")?.play()
        if finished == .focus {
            let minutes = phase == .longBreak ? settings.longBreak : settings.shortBreak
            onAlert?(IslandAlert(icon: "cup.and.saucer.fill", title: tr("Foco concluído"),
                                 subtitle: tr("\(phase.label) de \(minutes) min começou · \(completedRounds) de \(Self.rounds) focos"),
                                 tint: phase.tint))
        } else {
            onAlert?(IslandAlert(icon: "flame.fill", title: tr("Pausa acabou"),
                                 subtitle: tr("Abra a ilha e aperte o play para o próximo foco"), tint: .coral))
        }
    }
}

// MARK: - Widget

struct PomodoroWidget: View {
    @ObservedObject var timer: PomodoroTimer

    var body: some View {
        let tint = timer.phase.tint
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                WidgetTitle(text: tr("POMODORO"))
                Spacer()
                // Um ponto por foco do ciclo.
                HStack(spacing: 3) {
                    ForEach(0..<PomodoroTimer.rounds, id: \.self) { index in
                        Circle()
                            .fill(index < timer.completedRounds ? Color.coral : Color.white.opacity(0.16))
                            .frame(width: 5, height: 5)
                    }
                }
            }

            Spacer(minLength: 0)

            Text(timer.timeText)
                .font(.system(size: 36, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(timer.isRunning ? tint : tint.opacity(0.75))
                .contentTransition(.numericText(countsDown: true))
                .animation(.spring(duration: 0.3), value: timer.remaining)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(height: 38)
            Text(timer.statusText)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                TimerButton(symbol: timer.isRunning ? "pause.fill" : "play.fill", tint: tint, prominent: true,
                            help: timer.isRunning ? tr("Pausar") : tr("Iniciar")) {
                    withAnimation(.spring(duration: 0.3, bounce: 0.3)) { timer.toggle() }
                }
                TimerButton(symbol: "forward.end.fill", tint: .white, prominent: false, help: tr("Pular fase")) {
                    withAnimation(.spring(duration: 0.3, bounce: 0.2)) { timer.skip() }
                }
                TimerButton(symbol: "arrow.counterclockwise", tint: .white, prominent: false, help: tr("Zerar")) {
                    withAnimation(.spring(duration: 0.3, bounce: 0.2)) { timer.reset() }
                }
            }
            ThinBar(fraction: timer.fraction, tint: tint)
                .padding(.top, 9)
        }
        .widgetTile()
    }
}

private struct TimerButton: View {
    let symbol: String
    let tint: Color
    let prominent: Bool
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: prominent ? 11 : 10, weight: .bold))
                .foregroundStyle(prominent ? Color.black : .white.opacity(hovering ? 0.95 : 0.6))
                .contentTransition(.symbolEffect(.replace))
                .frame(maxWidth: prominent ? .infinity : 28)
                .frame(height: 26)
                .background(
                    prominent ? tint.opacity(hovering ? 1 : 0.9) : Color.white.opacity(hovering ? 0.18 : 0.09),
                    in: Capsule()
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.12)) { hovering = inside }
        }
    }
}

/// O que aparece ao lado do notch, com a ilha fechada, enquanto há um pomodoro em andamento.
struct PomodoroClosedContent: View {
    @ObservedObject var timer: PomodoroTimer
    let sideWidth: CGFloat

    var body: some View {
        let tint = timer.phase.tint
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: timer.isRunning ? timer.phase.icon : "pause.fill")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(tint)
                Text(timer.phase == .focus ? tr("Foco") : tr("Pausa"))
                    .foregroundStyle(.white.opacity(0.75))
            }
            .frame(width: sideWidth)

            Spacer(minLength: 0)

            Text(timer.timeText)
                .foregroundStyle(tint.opacity(timer.isRunning ? 1 : 0.6))
                .contentTransition(.numericText(countsDown: true))
                .animation(.spring(duration: 0.3), value: timer.remaining)
                .frame(width: sideWidth)
        }
        .font(.system(size: 12, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .frame(maxHeight: .infinity)
    }
}
