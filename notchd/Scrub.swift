import SwiftUI

// MARK: - Valores que mudam rolando por cima

/// Rolar por cima (dois dedos no trackpad ou a roda do mouse) muda o valor, um passo de cada vez,
/// com um toque háptico no trackpad a cada passo. Segurar ⌥ pede passo fino.
/// Enquanto o mouse está em cima, a rolagem não passa para a página.
struct Scrubbable: ViewModifier {
    /// Arrastar para cima e para baixo também muda. Desligado onde o arrasto já faz outra coisa.
    var drag = true
    /// Cursor enquanto o mouse está em cima.
    var cursor: NSCursor? = .resizeUpDown
    /// +1 / −1 e se é passo fino (⌥).
    let step: (Int, Bool) -> Void
    @State private var box = Box()

    final class Box {
        var step: ((Int, Bool) -> Void)?
        var monitor: Any?
        var accumulated: CGFloat = 0
        var cursorPushed = false
        /// Passos já dados no arrasto atual.
        var dragged = 0
    }

    /// Distância de arrasto (em pontos) para cada passo.
    static let dragStride: CGFloat = 14

    /// Distância de rolagem do trackpad (em pontos) para cada passo.
    static let stride: CGFloat = 26

    func body(content: Content) -> some View {
        let _ = (box.step = step)
        content
            .onHover { inside in inside ? start() : stop() }
            .onDisappear(perform: stop)
            // Arrastar para cima ou para baixo também muda, como uma roleta.
            .gesture(
                DragGesture(minimumDistance: 3)
                    .onChanged { value in
                        let target = Int((-value.translation.height / Self.dragStride).rounded(.towardZero))
                        while box.dragged != target {
                            let d = target > box.dragged ? 1 : -1
                            box.dragged += d
                            box.step?(d, NSEvent.modifierFlags.contains(.option))
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                        }
                    }
                    .onEnded { _ in box.dragged = 0 },
                including: drag ? .all : .subviews
            )
    }

    private func start() {
        guard box.monitor == nil else { return }
        let box = self.box
        if let cursor, !box.cursorPushed { cursor.push(); box.cursorPushed = true }
        box.accumulated = 0
        box.monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            // A inércia depois de soltar os dedos passaria do ponto: só conta o gesto.
            if event.momentumPhase != [] { return nil }
            let fine = event.modifierFlags.contains(.option)
            // Na direção do dedo/da roda: para cima aumenta, com ou sem rolagem natural.
            let dy = event.isDirectionInvertedFromDevice ? -event.scrollingDeltaY : event.scrollingDeltaY
            var steps: [Int] = []
            if event.hasPreciseScrollingDeltas {
                box.accumulated += dy
                while abs(box.accumulated) >= Self.stride {
                    let d = box.accumulated > 0 ? 1 : -1
                    box.accumulated -= CGFloat(d) * Self.stride
                    steps.append(d)
                }
            } else if dy != 0 {
                steps.append(dy > 0 ? 1 : -1) // roda do mouse: um passo por dente
            }
            for d in steps {
                box.step?(d, fine)
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            return nil
        }
    }

    private func stop() {
        if let monitor = box.monitor { NSEvent.removeMonitor(monitor) }
        box.monitor = nil
        if box.cursorPushed { NSCursor.pop(); box.cursorPushed = false }
    }
}

extension View {
    func scrubbable(drag: Bool = true, cursor: NSCursor? = .resizeUpDown, _ step: @escaping (Int, Bool) -> Void) -> some View {
        modifier(Scrubbable(drag: drag, cursor: cursor, step: step))
    }
}

/// Uma parte do campo (hora, minuto, dia…), com o seu passo.
struct ScrubSegment {
    let text: String
    let minWidth: CGFloat
    /// O valor de antes (aparece em cima) e o de depois (embaixo), como numa roleta.
    var previous: String? = nil
    var next: String? = nil
    let step: (Int, Bool) -> Void
}

/// Campo em partes: cada uma acende ao passar o mouse e muda rolando por cima.
struct ScrubField: View {
    let segments: [ScrubSegment]
    let separator: String
    var help = tr("Role ou arraste para cima e para baixo · ⌥ para passo fino")
    /// Depuração (NOTCH_SCRUB_HOVER=1): já começa com a primeira parte acesa, para a imagem do editor.
    @State private var hovered: Int? = ProcessInfo.processInfo.environment["NOTCH_SCRUB_HOVER"] == nil ? nil : 0

    var body: some View {
        HStack(spacing: 1) {
            ForEach(segments.indices, id: \.self) { i in
                if i > 0 {
                    Text(separator).foregroundStyle(.white.opacity(0.3))
                }
                let on = hovered == i
                Text(segments[i].text)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .frame(minWidth: segments[i].minWidth)
                    .padding(.horizontal, 2)
                    .padding(.vertical, 2)
                    .foregroundStyle(on ? Color.aqua : .white)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.aqua.opacity(on ? 0.16 : 0)))
                    .overlay(alignment: .top) { neighbor(segments[i].previous, on: on).offset(y: -15) }
                    .overlay(alignment: .bottom) { neighbor(segments[i].next, on: on).offset(y: 15) }
                    .zIndex(on ? 1 : 0)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { hovered = i } else if hovered == i { hovered = nil }
                    }
                    .scrubbable(segments[i].step)
            }
        }
        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.3)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.white.opacity(hovered == nil ? 0.08 : 0.2)))
        .animation(.snappy(duration: 0.18), value: segments.map(\.text))
        .animation(.easeOut(duration: 0.12), value: hovered)
        .help(help)
    }

    private func neighbor(_ text: String?, on: Bool) -> some View {
        Text(text ?? "")
            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(on ? 0.4 : 0))
            .fixedSize()
            .scaleEffect(on ? 1 : 0.7)
            .allowsHitTesting(false)
    }
}

// MARK: Hora e data

/// "HH:mm" que se muda rolando: hora de 1 em 1, minuto de 5 em 5 (⌥: de 1 em 1) e passando para a hora.
struct TimeScrub: View {
    @Binding var time: String

    var body: some View {
        let total = minutes
        ScrubField(segments: [
            ScrubSegment(text: String(format: "%02d", total / 60), minWidth: 18,
                         previous: String(format: "%02d", (total / 60 + 23) % 24),
                         next: String(format: "%02d", (total / 60 + 1) % 24)) { d, _ in set(minutes + d * 60) },
            ScrubSegment(text: String(format: "%02d", total % 60), minWidth: 18,
                         previous: String(format: "%02d", ((((total + 4) / 5 - 1) * 5) % 60 + 60) % 60),
                         next: String(format: "%02d", ((total / 5 + 1) * 5) % 60)) { d, fine in
                let total = minutes, step = fine ? 1 : 5
                // Fora do múltiplo de 5, o primeiro passo só alinha.
                let aligned = d > 0 ? (total / step + 1) * step : ((total + step - 1) / step - 1) * step
                set(aligned)
            },
        ], separator: ":")
    }

    private var minutes: Int {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        return parts.count == 2 ? parts[0] * 60 + parts[1] : 0
    }

    private func set(_ total: Int) {
        let wrapped = ((total % 1440) + 1440) % 1440
        time = String(format: "%02d:%02d", wrapped / 60, wrapped % 60)
    }
}

/// Data "yyyy-MM-dd" que se muda rolando no dia, no mês ou no ano; clicar abre o calendário.
struct DateScrub: View {
    @Binding var key: String
    @State private var picking = false

    var body: some View {
        let date = Day.date(key) ?? Date()
        let c = Day.calendar.dateComponents([.day, .month, .year], from: date)
        HStack(spacing: 6) {
            ScrubField(segments: [
                ScrubSegment(text: String(format: "%02d", c.day ?? 1), minWidth: 18,
                             previous: around(date, .day, -1, \.day).map { String(format: "%02d", $0) },
                             next: around(date, .day, 1, \.day).map { String(format: "%02d", $0) }) { d, _ in add(.day, d) },
                ScrubSegment(text: Self.months[(c.month ?? 1) - 1], minWidth: 30,
                             previous: around(date, .month, -1, \.month).map { Self.months[$0 - 1] },
                             next: around(date, .month, 1, \.month).map { Self.months[$0 - 1] }) { d, _ in add(.month, d) },
                ScrubSegment(text: String(c.year ?? 2026), minWidth: 34,
                             previous: String((c.year ?? 2026) - 1), next: String((c.year ?? 2026) + 1)) { d, _ in add(.year, d) },
            ], separator: "", help: tr("Role ou arraste o dia, o mês ou o ano · clique no calendário para escolher"))
            Button { picking.toggle() } label: {
                Image(systemName: "calendar")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(picking ? 0.9 : 0.5))
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(picking ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 7))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(tr("Escolher no calendário"))
            .popover(isPresented: $picking, arrowEdge: .bottom) {
                DatePicker("", selection: Binding(get: { date }, set: { key = Day.key($0) }), displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .environment(\.locale, L10n.locale)
                    .padding(10)
            }
        }
    }

    private static let months = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"]

    /// O dia ou o mês de uma data vizinha (para mostrar em cima e embaixo).
    private func around(_ date: Date, _ component: Calendar.Component, _ value: Int, _ part: KeyPath<DateComponents, Int?>) -> Int? {
        Day.calendar.date(byAdding: component, value: value, to: date)
            .flatMap { Day.calendar.dateComponents([.day, .month], from: $0)[keyPath: part] }
    }

    private func add(_ component: Calendar.Component, _ value: Int) {
        let date = Day.date(key) ?? Date()
        if let next = Day.calendar.date(byAdding: component, value: value, to: date) { key = Day.key(next) }
    }
}
