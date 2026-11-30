import SwiftUI

/// Desenha o widget certo para cada item configurado.
struct WidgetView: View {
    let config: WidgetConfig
    @ObservedObject var store: RoutineStore

    var body: some View {
        switch config.type {
        case .today: TodayWidget(store: store)
        case .habits: HabitsWidget(store: store)
        case .agenda: AgendaWidget(store: store)
        case .week: WeekWidget(store: store)
        case .clock: ClockWidget(store: store)
        case .pomodoro: PomodoroWidget(timer: store.pomodoro)
        case .claude: ClaudeWidget(monitor: store.claude, now: store.now)
        case .spotify: SpotifyWidget(spotify: store.spotify)
        case .note: NoteWidget(config: config)
        case .countdown: CountdownWidget(config: config, now: store.now)
        case .water: WaterWidget(store: store)
        }
    }
}

// MARK: Abrir o app ligado ao widget

enum AppLink {
    /// O app do Claude, se estiver instalado; senão, a página de uso no navegador.
    static var claude: URL {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop")
            ?? URL(string: "https://claude.ai/settings/usage")!
    }
    static let clockApp = URL(fileURLWithPath: "/System/Applications/Clock.app")

    static func open(_ url: URL) {
        if url.isFileURL {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(url)
        }
    }
}

extension View {
    /// Área clicável com mãozinha: abre o app (ou a página) ligado ao widget.
    func opensOnClick(_ help: String, action: @escaping () -> Void) -> some View {
        modifier(OpensOnClick(help: help, action: action))
    }
}

private struct OpensOnClick: ViewModifier {
    let help: String
    let action: () -> Void
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
            .onHover { inside in
                guard inside != hovering else { return }
                hovering = inside
                if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }
            // A ilha pode fechar com o mouse em cima: devolve o cursor normal.
            .onDisappear {
                if hovering { NSCursor.pop(); hovering = false }
            }
            .help(help)
    }
}

// MARK: Semana

/// Uma coluna por dia dos últimos 7: a altura é a parte dos hábitos feita naquele dia.
struct WeekWidget: View {
    @ObservedObject var store: RoutineStore

    /// De domingo a sábado, no idioma da interface: "D S T Q Q S S" ou "S M T W T F S".
    private static let initials = Day.calendar.veryShortWeekdaySymbols

    var body: some View {
        let days = store.weekDays
        let done = days.map(\.done).reduce(0, +)
        let total = days.map(\.total).reduce(0, +)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                WidgetTitle(text: tr("SEMANA"))
                Spacer()
                Text("\(done)/\(total)")
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.aqua)
            }

            HStack(alignment: .bottom, spacing: 5) {
                ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                    let isToday = index == days.count - 1
                    let fraction = day.total > 0 ? Double(day.done) / Double(day.total) : 0
                    VStack(spacing: 5) {
                        GeometryReader { proxy in
                            ZStack(alignment: .bottom) {
                                Capsule().fill(Color.white.opacity(0.08))
                                Capsule()
                                    .fill(fraction >= 1 ? Color.sol : Color.aqua)
                                    .frame(height: fraction > 0 ? max(proxy.size.width, proxy.size.height * fraction) : 0)
                            }
                        }
                        .animation(.spring(duration: 0.55, bounce: 0.25), value: fraction)
                        Text(Self.initials[(Day.calendar.component(.weekday, from: day.date) - 1) % 7])
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(isToday ? 0.95 : 0.4))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 10)
        }
        .widgetTile()
    }
}

// MARK: Relógio

struct ClockWidget: View {
    @ObservedObject var store: RoutineStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WidgetTitle(text: tr("AGORA"))

            Spacer(minLength: 0)

            Text(store.clockText)
                .font(.system(size: 38, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText())
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(store.currentTitle)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.aqua)
                .lineLimit(1)

            Spacer(minLength: 0)

            Text(tr("\(Int((store.dayFraction * 100).rounded()))% do dia"))
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
            ThinBar(fraction: store.dayFraction, tint: .aqua)
                .padding(.top, 5)
        }
        .widgetTile()
        .opensOnClick(tr("Abrir o Relógio")) { AppLink.open(AppLink.clockApp) }
    }
}

// MARK: Nota

struct NoteWidget: View {
    let config: WidgetConfig

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(config.color).frame(width: 6, height: 6)
                WidgetTitle(text: (config.title ?? tr("Nota")).uppercased(), tint: config.color)
            }
            Text(config.text ?? tr("Escreva sua nota em Editar widgets."))
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(config.text == nil ? 0.4 : 0.9))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
        }
        .widgetTile()
    }
}

// MARK: Contagem

/// Contagem até (ou desde) uma data escolhida, com nome e cor próprios.
struct CountdownWidget: View {
    let config: WidgetConfig
    let now: Date

    var body: some View {
        let target = config.date.flatMap(Day.date)
        let days = target.map { Day.days(from: now, to: $0) }
        VStack(alignment: .leading, spacing: 0) {
            WidgetTitle(text: (config.title ?? tr("Contagem")).uppercased())

            Spacer(minLength: 0)

            Text(days.map { "\(abs($0))" } ?? "–")
                .font(.system(size: 46, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(config.color)
                .contentTransition(.numericText())
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .frame(height: 46)
            Text(caption(days))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))

            Spacer(minLength: 0)

            Text(target.map(Day.dayMonth) ?? tr("Escolha a data no editor"))
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
        }
        .widgetTile()
    }

    private func caption(_ days: Int?) -> String {
        guard let days else { return tr("sem data") }
        if days == 0 { return tr("é hoje") }
        let unit = abs(days) == 1 ? "dia" : "dias"
        return days > 0 ? tr("\(unit) até lá") : tr("\(unit) atrás")
    }
}

// MARK: Widget: água

/// Copos de água do dia: o copo enche até a meta e o botão soma um copo.
struct WaterWidget: View {
    @ObservedObject var store: RoutineStore

    var body: some View {
        let count = store.waterToday
        let goal = store.waterGoal
        let done = count >= goal
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                WidgetTitle(text: done ? tr("ÁGUA · META BATIDA") : tr("ÁGUA"), tint: done ? .aqua : .white.opacity(0.45))
                Spacer(minLength: 0)
                Text(RoutineStore.liters(count * store.glassML))
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.45))
            }

            Spacer(minLength: 0)

            HStack(alignment: .bottom, spacing: 12) {
                WaterGlass(fraction: Double(count) / Double(goal))
                    .frame(width: 36, height: 52)
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(count)")
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(done ? Color.aqua : .white)
                        .contentTransition(.numericText())
                        .frame(height: 40)
                    Text(tr("de \(goal) copos"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                Button { store.addWater(1) } label: {
                    Label(tr("Copo"), systemImage: "plus")
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background(Color.aqua, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(tr("Bebi um copo (\(store.glassML) ml)"))
                Button { store.addWater(-1) } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(count > 0 ? 0.8 : 0.25))
                        .frame(width: 26, height: 26)
                        .background(Color.white.opacity(0.1), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(count == 0)
                .help(tr("Tirar um copo"))
            }
        }
        .widgetTile()
        .animation(.spring(duration: 0.45, bounce: 0.25), value: count)
    }
}

/// Copo (mais estreito embaixo) com a água no nível de `fraction`.
struct WaterGlass: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            let level = min(max(fraction, 0), 1)
            ZStack(alignment: .bottom) {
                GlassShape().fill(Color.white.opacity(0.06))
                Rectangle()
                    .fill(LinearGradient(colors: [Color.aqua.opacity(0.75), Color.aqua], startPoint: .top, endPoint: .bottom))
                    .frame(height: proxy.size.height * level)
            }
            .clipShape(GlassShape())
            .overlay(GlassShape().stroke(Color.white.opacity(0.35), lineWidth: 1.5))
        }
    }
}

struct GlassShape: Shape {
    func path(in rect: CGRect) -> Path {
        let inset = rect.width * 0.14
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.maxY - 4))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - inset - 4, y: rect.maxY), control: CGPoint(x: rect.maxX - inset, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + inset + 4, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + inset, y: rect.maxY - 4), control: CGPoint(x: rect.minX + inset, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
