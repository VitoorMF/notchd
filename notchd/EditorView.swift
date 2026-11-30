import SwiftUI
import UniformTypeIdentifiers

extension WidgetKind {
    var icon: String {
        switch self {
        case .today: return "calendar"
        case .habits: return "checklist"
        case .agenda: return "clock.fill"
        case .week: return "chart.bar.fill"
        case .clock: return "deskclock.fill"
        case .pomodoro: return "timer"
        case .claude: return SymbolIcon.claude
        case .spotify: return SymbolIcon.spotify
        case .note: return "note.text"
        case .countdown: return "hourglass"
        }
    }

    /// Cor própria do ícone (o do Claude usa a cor da marca).
    var iconTint: Color? {
        switch self {
        case .claude: return .claudeOrange
        case .spotify: return .spotifyGreen
        default: return nil
        }
    }

    /// Nota e Contagem têm conteúdo próprio, então pode haver mais de uma.
    var allowsMany: Bool { self == .note || self == .countdown }
}

/// O que está aberto embaixo da prévia: a galeria (`nil`), os ajustes de um widget da ilha,
/// os de um tipo da galeria ou os ajustes gerais.
enum EditorFocus: Hashable {
    case widget(String)
    case kind(WidgetKind)
    case general
}

/// Janela "Editar widgets". No topo, uma prévia viva da ilha; clicar num widget dela mostra
/// os ajustes dele embaixo. Sem nada selecionado, embaixo fica a galeria para adicionar.
/// Cada alteração é salva na hora no dados.json e aparece na prévia e na ilha.
struct EditorView: View {
    @ObservedObject var store: RoutineStore
    @State private var focus: EditorFocus?
    /// Tipo arrastado da galeria para a prévia da ilha.
    @State private var draggingKind: WidgetKind?

    /// Depuração: o que abrir selecionado ("geral", "tipo:<widget>", "vaga:<n>").
    static let focusKey = "editorFocus"
    static let background = Color(white: 0.105)

    init(store: RoutineStore) {
        _store = ObservedObject(wrappedValue: store)
        let raw = UserDefaults.standard.string(forKey: Self.focusKey) ?? ""
        UserDefaults.standard.removeObject(forKey: Self.focusKey)
        var initial: EditorFocus?
        if raw == "geral" { initial = .general }
        if raw.hasPrefix("tipo:") { initial = WidgetKind(rawValue: String(raw.dropFirst(5))).map(EditorFocus.kind) }
        if raw.hasPrefix("vaga:"), let n = Int(raw.dropFirst(5)), store.data.layout.indices.contains(n) {
            initial = .widget(store.data.layout[n].id)
        }
        _focus = State(initialValue: initial)
    }

    private var data: Binding<AppData> {
        Binding(get: { store.data }, set: { store.replace($0) })
    }

    private var widgets: Binding<[WidgetConfig]> {
        Binding(
            get: { store.data.layout },
            set: { var updated = store.data; updated.widgets = $0; store.replace(updated) }
        )
    }

    /// Seleção válida: um widget que saiu da ilha deixa de estar selecionado.
    private var current: EditorFocus? {
        if case .widget(let id) = focus, !store.data.layout.contains(where: { $0.id == id }) { return nil }
        return focus
    }

    private var selectedID: String? {
        if case .widget(let id) = current { return id }
        return nil
    }

    var body: some View {
        let current = current
        VStack(spacing: 0) {
            IslandPreview(store: store, widgets: widgets, draggingKind: $draggingKind,
                          selectedID: selectedID,
                          onSelect: { config in focus = selectedID == config.id ? nil : .widget(config.id) },
                          onDeselect: { focus = nil })
                .zIndex(1)
            ScrollView {
                Group {
                    if let current {
                        WidgetDetail(focus: current, data: data, widgets: widgets) { focus = $0 }
                            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 10)), removal: .opacity))
                    } else {
                        WidgetsEditor(widgets: widgets, draggingKind: $draggingKind) { focus = $0 }
                            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 10)), removal: .opacity))
                    }
                }
                .id(current)
                .frame(maxWidth: 620)
                .padding(.horizontal, 24)
                .padding(.top, 16)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(minWidth: 740, minHeight: 640)
        .background(Self.background)
        // Esc volta para a galeria.
        .background(Button("") { focus = nil }.keyboardShortcut(.cancelAction).opacity(0))
        .animation(.spring(duration: 0.3, bounce: 0.12), value: current)
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(.dark)
        .tint(.aqua)
    }
}

// MARK: - Ajustes de um widget

private struct WidgetDetail: View {
    let focus: EditorFocus
    @Binding var data: AppData
    @Binding var widgets: [WidgetConfig]
    let open: (EditorFocus?) -> Void

    private var widgetID: String? {
        if case .widget(let id) = focus { return id }
        return nil
    }

    private var kind: WidgetKind? {
        switch focus {
        case .widget(let id): return widgets.first { $0.id == id }?.type
        case .kind(let kind): return kind
        case .general: return nil
        }
    }

    /// O widget selecionado, sem índice fixo (ele pode mudar de lugar enquanto se edita).
    private var config: Binding<WidgetConfig>? {
        guard let id = widgetID, let found = widgets.first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { widgets.first { $0.id == id } ?? found },
            set: { new in if let i = widgets.firstIndex(where: { $0.id == id }) { widgets[i] = new } }
        )
    }

    private var canAdd: Bool {
        guard let kind, widgetID == nil, widgets.count < WidgetLayout.maxCount else { return false }
        return kind.allowsMany || !widgets.contains { $0.type == kind }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button { open(nil) } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                    Text("Widgets").font(.system(size: 12, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(.white.opacity(0.55))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Voltar para a galeria (Esc)")

            header
            content
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Badge(symbol: kind?.icon ?? "gearshape.fill", tint: (config?.wrappedValue.type.allowsMany == true ? config?.wrappedValue.color : nil) ?? kind?.iconTint ?? .aqua)
                .scaleEffect(1.25)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(kind?.label ?? "Geral")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                Text(kind?.summary ?? "Datas, avisos e ilha fechada")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
            }
            Spacer()
            if let id = widgetID {
                PillButton(title: "Tirar da ilha", symbol: "minus.circle.fill", tint: .coral) {
                    widgets.removeAll { $0.id == id }
                    open(nil)
                }
            } else if canAdd, let kind {
                PillButton(title: "Pôr na ilha", symbol: "plus.circle.fill", tint: .aqua) {
                    let new = WidgetConfig(kind)
                    widgets.append(new)
                    open(.widget(new.id))
                }
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch kind {
        case nil:
            DatesEditor(data: $data)
        case .today:
            DatesEditor(data: $data, parts: [.vacation, .exam])
        case .habits, .week:
            HabitsEditor(weekday: $data.weekdayHabits, weekend: $data.weekendHabits)
            if kind == .week { Hint(text: "A Semana mostra estes mesmos hábitos, dos últimos 7 dias.") }
        case .agenda:
            ScheduleEditor(weekday: $data.weekdaySchedule, weekend: $data.weekendSchedule)
        case .claude:
            DatesEditor(data: $data, parts: [.alerts])
        case .clock:
            Hint(text: "O Relógio não tem ajustes.")
        case .spotify:
            Hint(text: "Mostra o que está tocando no app do Spotify do Mac, com capa e controles. Quando a música troca, a ilha fechada mostra a capa e um equalizador ao lado do notch por alguns segundos. Na primeira vez o macOS pergunta se o notchd pode controlar o Spotify: é só permitir. O player do navegador não aparece.")
        case .pomodoro, .note, .countdown:
            if let config {
                WidgetSettings(widget: config)
            } else {
                Hint(text: "Cada \(kind?.label ?? "") tem os próprios ajustes: ponha na ilha e clique nele lá em cima para ajustar.")
            }
        }
    }
}

/// Botão em cápsula do cabeçalho dos ajustes.
private struct PillButton: View {
    let title: String
    let symbol: String
    let tint: Color
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 11, weight: .bold))
                Text(title).font(.system(size: 12, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(tint.opacity(hovering ? 0.2 : 0.12), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

extension Color {
    /// Terracota do Claude (#D97757).
    static let claudeOrange = Color(red: 0xD9 / 255, green: 0x77 / 255, blue: 0x57 / 255)
}

/// Ícone de widget: símbolo do sistema, ou o desenho do Claude para `SymbolIcon.claude`.
struct SymbolIcon: View {
    static let claude = "claude.spark"
    static let spotify = "spotify.logo"
    let name: String
    var size: CGFloat
    var weight: Font.Weight = .semibold

    var body: some View {
        if name == Self.claude {
            ClaudeSpark().frame(width: size * 1.45, height: size * 1.45)
        } else if name == Self.spotify {
            SpotifyLogo().fill(style: FillStyle(eoFill: true)).frame(width: size * 1.4, height: size * 1.4)
        } else {
            Image(systemName: name).font(.system(size: size, weight: weight))
        }
    }
}

/// O "asterisco" do Claude: raios arredondados de comprimentos um pouco diferentes.
struct ClaudeSpark: Shape {
    private static let lengths: [CGFloat] = [1, 0.8, 0.94, 0.76, 0.98, 0.84, 0.9, 0.78, 1, 0.82, 0.92, 0.8]

    func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height) / 2
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let width = r * 0.17
        var path = Path()
        for (i, length) in Self.lengths.enumerated() {
            let angle = Double(i) / Double(Self.lengths.count) * 2 * .pi + 0.13
            let ray = Path(roundedRect: CGRect(x: -width / 2, y: -width / 2, width: r * length + width / 2, height: width),
                           cornerRadius: width / 2)
            path.addPath(ray, transform: CGAffineTransform(translationX: center.x, y: center.y).rotated(by: angle))
        }
        return path
    }
}

// MARK: - Prévia

/// A ilha de verdade, aberta e reduzida, pendurada no topo da janela.
/// É nela que se edita: arrastar para os lados muda a ordem, para baixo tira,
/// e um card da galeria solto aqui entra na ilha.
private struct IslandPreview: View {
    @ObservedObject var store: RoutineStore
    @Binding var widgets: [WidgetConfig]
    @Binding var draggingKind: WidgetKind?
    var selectedID: String?
    let onSelect: (WidgetConfig) -> Void
    let onDeselect: () -> Void
    /// Onde o widget arrastado da galeria vai cair; `nil` fora da ilha.
    @State private var spot: DropSpot?

    private var geometry: NotchGeometry {
        var geometry = NotchGeometry.preview
        geometry.fit(widgets: store.data.layout, habitCount: store.todayHabits.count)
        return geometry
    }

    private var shown: [WidgetConfig] { Array(widgets.prefix(WidgetLayout.maxCount)) }
    private var isFull: Bool { widgets.count >= WidgetLayout.maxCount }

    var body: some View {
        let geometry = geometry
        let size = geometry.size(for: .expanded)
        let flare = geometry.flare(for: .expanded)
        let outerWidth = size.width + 2 * flare
        let scale = min(0.78, 640 / outerWidth)
        let active = draggingKind != nil ? spot : nil
        let toRow: (CGFloat) -> CGFloat = { $0 / scale - flare - WidgetLayout.margin }
        let fromRow: (CGFloat) -> CGFloat = { ($0 + WidgetLayout.margin + flare) * scale }
        let top = (geometry.contentTop + 6) * scale
        let bottom = (size.height - 12) * scale

        ZStack(alignment: .top) {
            LinearGradient(
                colors: [Color(red: 0.13, green: 0.2, blue: 0.22), EditorView.background],
                startPoint: .top, endPoint: .bottom
            )
            .contentShape(Rectangle())
            .onTapGesture(perform: onDeselect)
            IslandBody(state: .expanded, geometry: geometry, store: store,
                       dragScale: scale,
                       onRemove: { config in widgets.removeAll { $0.id == config.id } },
                       onReplace: { config, kind in
                           if let index = widgets.firstIndex(where: { $0.id == config.id }) { widgets[index] = WidgetConfig(kind) }
                       },
                       onSelect: onSelect, selectedID: selectedID,
                       clips: false)
                .frame(width: outerWidth, height: size.height, alignment: .top)
                .scaleEffect(scale, anchor: .top)
                .frame(width: outerWidth * scale, height: size.height * scale, alignment: .top)
                .overlay {
                    UnevenRoundedRectangle(bottomLeadingRadius: 32 * scale, bottomTrailingRadius: 32 * scale, style: .continuous)
                        .strokeBorder(Color.aqua, lineWidth: 2)
                        .padding(.horizontal, flare * scale)
                        .opacity(active.map { if case .insert = $0 { return 1 } else { return 0 } } ?? 0)
                        .allowsHitTesting(false)
                }
                .overlay(alignment: .topLeading) {
                    if let active, let kind = draggingKind {
                        Group {
                            switch active {
                            case .insert(let index):
                                DropMarker(kind: kind, height: bottom - top)
                                    .position(x: fromRow(gapX(index, width: size.width)), y: (top + bottom) / 2)
                            case .replace(let index):
                                let frame = cardFrame(index, width: size.width)
                                ReplaceMarker(kind: kind, radius: 20 * scale)
                                    .frame(width: frame.width * scale, height: bottom - top)
                                    .position(x: fromRow(frame.midX), y: (top + bottom) / 2)
                            }
                        }
                        .allowsHitTesting(false)
                        .transition(.opacity)
                    }
                }
                .onDrop(of: [.text], delegate: PreviewDropDelegate(
                    spot: $spot,
                    resolve: { resolve(at: toRow($0.x), width: size.width) },
                    perform: { spot in
                        defer { draggingKind = nil }
                        guard let kind = draggingKind else { return false }
                        switch spot {
                        case .insert(let index):
                            guard !isFull else { return false }
                            widgets.insert(WidgetConfig(kind), at: min(index, widgets.count))
                        case .replace(let index):
                            guard widgets.indices.contains(index) else { return false }
                            widgets[index] = WidgetConfig(kind)
                        }
                        return true
                    }
                ))
        }
        .frame(height: size.height * scale + 18)
        .animation(.spring(duration: 0.4, bounce: 0.15), value: size)
        .animation(.spring(duration: 0.25, bounce: 0.2), value: active)
    }

    /// Posição e largura do cartão `index` na fileira (sem a margem).
    private func cardFrame(_ index: Int, width: CGFloat) -> (minX: CGFloat, width: CGFloat, midX: CGFloat) {
        let cardScale = WidgetLayout.scale(for: shown, islandWidth: width)
        let start = shown.prefix(index).reduce(0) { $0 + WidgetLayout.preferredWidth($1.type) * cardScale + WidgetLayout.spacing }
        let w = WidgetLayout.preferredWidth(shown[index].type) * cardScale
        return (start, w, start + w / 2)
    }

    /// Meio do vão antes da vaga `index` (na fileira de cartões, sem a margem).
    private func gapX(_ index: Int, width: CGFloat) -> CGFloat {
        if index == 0 { return -WidgetLayout.margin / 2 }
        if index >= shown.count {
            let last = cardFrame(shown.count - 1, width: width)
            return last.minX + last.width + WidgetLayout.margin / 2
        }
        return cardFrame(index, width: width).minX - WidgetLayout.spacing / 2
    }

    /// Bordas de um cartão: entra ao lado. Meio do cartão: substitui.
    /// Com a ilha cheia, qualquer ponto sobre um cartão substitui.
    private func resolve(at x: CGFloat, width: CGFloat) -> DropSpot {
        guard !shown.isEmpty else { return .insert(0) }
        for index in shown.indices {
            let card = cardFrame(index, width: width)
            let edge = isFull ? 0 : card.width * 0.25
            if x < card.minX + edge { return .insert(index) }
            if x <= card.minX + card.width - edge { return .replace(index) }
            if index == shown.count - 1 || x < card.minX + card.width + WidgetLayout.spacing / 2 {
                return isFull ? .replace(index) : .insert(index + 1)
            }
        }
        return isFull ? .replace(shown.count - 1) : .insert(shown.count)
    }
}

private enum DropSpot: Equatable {
    case insert(Int)
    case replace(Int)
}

/// Acompanha o cursor sobre a prévia para mostrar onde cai e aplica ao soltar.
private struct PreviewDropDelegate: DropDelegate {
    @Binding var spot: DropSpot?
    let resolve: (CGPoint) -> DropSpot
    let perform: (DropSpot) -> Bool

    func dropEntered(info: DropInfo) { spot = resolve(info.location) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let new = resolve(info.location)
        if new != spot {
            spot = new
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        return DropProposal(operation: .copy)
    }

    func dropExited(info: DropInfo) { spot = nil }

    func performDrop(info: DropInfo) -> Bool {
        let target = spot ?? resolve(info.location)
        spot = nil
        return perform(target)
    }
}

/// Cobre o cartão que vai ser trocado: contorno aqua e o ícone do novo widget.
private struct ReplaceMarker: View {
    let kind: WidgetKind
    let radius: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color.black.opacity(0.55))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.aqua, lineWidth: 2)
            )
            .overlay {
                VStack(spacing: 6) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 10, weight: .bold))
                        SymbolIcon(name: kind.icon, size: 13, weight: .bold)
                    }
                    .foregroundStyle(.black)
                    .frame(width: 46, height: 28)
                    .background(Color.aqua, in: Capsule())
                    Text("Trocar por \(kind.label)")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                }
                .padding(6)
            }
            .shadow(color: .aqua.opacity(0.5), radius: 8)
    }
}

/// Barra aqua no vão onde o widget vai entrar, com o ícone dele em cima.
private struct DropMarker: View {
    let kind: WidgetKind
    let height: CGFloat

    var body: some View {
        ZStack {
            Capsule()
                .fill(Color.aqua)
                .frame(width: 3, height: height)
                .shadow(color: .aqua.opacity(0.8), radius: 6)
            SymbolIcon(name: kind.icon, size: 10, weight: .bold)
                .foregroundStyle(.black)
                .frame(width: 22, height: 22)
                .background(Color.aqua, in: Circle())
                .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
        }
    }
}

// MARK: - Peças comuns

private struct SectionTitle: View {
    let text: String
    var detail: String?

    var body: some View {
        HStack(spacing: 6) {
            Text(text.uppercased())
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .kerning(0.7)
                .foregroundStyle(.white.opacity(0.5))
            if let detail {
                Text(detail)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.aqua)
            }
        }
    }
}

private struct Badge: View {
    let symbol: String
    var tint: Color = .aqua

    var body: some View {
        SymbolIcon(name: symbol, size: 13)
            .foregroundStyle(tint)
            .frame(width: 32, height: 32)
            .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

private struct Hint: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.4))
            .fixedSize(horizontal: false, vertical: true)
    }
}

private func optional(_ value: Binding<String?>) -> Binding<String> {
    Binding(get: { value.wrappedValue ?? "" }, set: { value.wrappedValue = $0.isEmpty ? nil : $0 })
}

/// Reordena uma lista enquanto o item arrastado passa por cima dos outros.
private struct ReorderDelegate<Item: Identifiable>: DropDelegate where Item.ID == String {
    let target: String
    @Binding var items: [Item]
    @Binding var dragging: String?

    func dropEntered(info: DropInfo) {
        guard let id = dragging, id != target,
              let from = items.firstIndex(where: { $0.id == id }),
              let to = items.firstIndex(where: { $0.id == target }) else { return }
        withAnimation(.spring(duration: 0.3, bounce: 0.15)) {
            items.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}

// MARK: - Widgets

private struct WidgetsEditor: View {
    @Binding var widgets: [WidgetConfig]
    @Binding var draggingKind: WidgetKind?
    let open: (EditorFocus) -> Void

    private var isFull: Bool { widgets.count >= WidgetLayout.maxCount }

    /// Tipos que ainda podem entrar na ilha.
    private var available: [WidgetKind] {
        WidgetKind.allCases.filter { kind in kind.allowsMany || !widgets.contains { $0.type == kind } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionTitle(text: "Adicionar", detail: "\(widgets.count)/\(WidgetLayout.maxCount) na ilha")
                    Spacer()
                    Button("Restaurar padrão") { widgets = WidgetConfig.defaultLayout }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                    PillButton(title: "Geral", symbol: "gearshape.fill", tint: .white.opacity(0.8)) { open(.general) }
                        .help("Datas, avisos e ilha fechada")
                        .padding(.leading, 6)
                }
                if isFull {
                    Hint(text: "A ilha está cheia: solte um card em cima de um widget para trocar, ou arraste um widget da ilha para baixo para abrir espaço.")
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 8)], spacing: 8) {
                    ForEach(available) { kind in
                        GalleryCard(kind: kind, isFull: isFull, onDragStart: { draggingKind = kind })
                            .onTapGesture { open(.kind(kind)) }
                    }
                }
                Hint(text: "Clique num widget da ilha ou num card para ver os ajustes. Arraste um card para a ilha: no vão entre dois widgets ele entra ali; em cima de um widget, troca por ele. Na ilha, arraste para os lados para mudar a ordem, ou para baixo para tirar.")
            }
        }
        .animation(.spring(duration: 0.35, bounce: 0.15), value: widgets.map(\.id))
        .onReceive(DragReset.tick) { _ in
            // Arraste cancelado (soltou fora da ilha): limpa o estado.
            if draggingKind != nil, NSEvent.pressedMouseButtons == 0 { draggingKind = nil }
        }
    }
}

enum DragReset {
    static let tick = Timer.publish(every: 0.4, on: .main, in: .common).autoconnect()
}

/// O que acompanha o cursor durante o arraste.
private struct DragChip: View {
    let kind: WidgetKind

    var body: some View {
        HStack(spacing: 8) {
            Badge(symbol: kind.icon, tint: kind.iconTint ?? .aqua)
            Text(kind.label)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
        }
        .padding(.leading, 6)
        .padding(.trailing, 14)
        .padding(.vertical, 6)
        .background(Color(white: 0.18), in: Capsule())
        .environment(\.colorScheme, .dark)
    }
}

/// Espaço tracejado para soltar um widget novo.

/// Ajustes de um widget configurável: cabeçalho pequeno e os campos numa linha.
private struct WidgetSettings: View {
    @Binding var widget: WidgetConfig

    var body: some View {
        switch widget.type {
        case .note:
            SettingsGroup {
                SettingsRow(label: "Título") {
                    InlineField(placeholder: "Nota", text: optional($widget.title), alignment: .trailing).frame(width: 240)
                }
                RowDivider()
                VStack(alignment: .leading, spacing: 4) {
                    Text("Texto").font(.system(size: 13))
                    TextField("Escreva aqui", text: optional($widget.text), axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .lineLimit(3...6)
                        .padding(8)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                RowDivider()
                SettingsRow(label: "Cor") { TintDots(tint: $widget.tint) }
            }
        case .countdown:
            VStack(alignment: .leading, spacing: 7) {
                SettingsGroup {
                    SettingsRow(label: "Nome") {
                        InlineField(placeholder: "Ex.: Viagem", text: optional($widget.title), alignment: .trailing).frame(width: 240)
                    }
                    RowDivider()
                    SettingsRow(label: "Data") {
                        DateField(key: Binding(get: { widget.date ?? Day.key(Date()) }, set: { widget.date = $0 }))
                    }
                    RowDivider()
                    SettingsRow(label: "Cor") { TintDots(tint: $widget.tint) }
                }
                if let date = widget.date.flatMap(Day.date) {
                    let days = Day.days(from: Date(), to: date)
                    Hint(text: days > 0 ? "Faltam \(plural(days, "dia", "dias"))." : days == 0 ? "É hoje!" : "Já passou há \(plural(-days, "dia", "dias")).")
                        .padding(.leading, 4)
                }
            }
        default:
            VStack(alignment: .leading, spacing: 7) {
                SettingsGroup {
                    SettingsRow(label: "Foco") { MinuteStepper(value: $widget.focusMinutes, fallback: 25) }
                    RowDivider()
                    SettingsRow(label: "Pausa") { MinuteStepper(value: $widget.breakMinutes, fallback: 5) }
                    RowDivider()
                    SettingsRow(label: "Pausa longa") { MinuteStepper(value: $widget.longBreakMinutes, fallback: 15) }
                }
                Hint(text: "A pausa longa vem a cada 4 focos.").padding(.leading, 4)
            }
        }
    }
}

/// "Foco  − 25 min +": cápsula compacta no lugar do Stepper do sistema.
private struct MinuteStepper: View {
    @Binding var value: Int?
    let fallback: Int

    var body: some View {
        let current = value ?? fallback
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                step("minus", enabled: current > 1) { value = max(1, current - (current > 10 ? 5 : 1)) }
                Text("\(current) min")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .frame(minWidth: 48, minHeight: 24)
                    .contentShape(Rectangle())
                    .scrubbable { d, fine in
                        let current = value ?? fallback
                        let step = fine || (d < 0 ? current <= 10 : current < 10) ? 1 : 5
                        value = min(180, max(1, current + d * step))
                    }
                    .help("Role por cima para mudar · ⌥ de 1 em 1")
                step("plus", enabled: current < 180) { value = min(180, current + (current >= 10 ? 5 : 1)) }
            }
            .background(Color.white.opacity(0.08), in: Capsule())
        }
        .animation(.snappy(duration: 0.2), value: current)
    }

    private func step(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(enabled ? 0.75 : 0.2))
        .disabled(!enabled)
    }
}

private struct TintDots: View {
    @Binding var tint: String?

    private static let options: [(key: String, color: Color, name: String)] = [
        ("aqua", .aqua, "Aqua"), ("coral", .coral, "Coral"), ("sol", .sol, "Sol"),
    ]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Self.options, id: \.key) { option in
                let selected = (tint ?? "aqua") == option.key
                Button { tint = option.key } label: {
                    Circle()
                        .fill(option.color)
                        .frame(width: 16, height: 16)
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: selected ? 2 : 0))
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(option.name)
            }
        }
    }
}

/// Card da galeria: clicar abre os ajustes; arrastar (de qualquer ponto) leva para a ilha.
private struct GalleryCard: View {
    let kind: WidgetKind
    let isFull: Bool
    let onDragStart: () -> Void
    @State private var hovering = false
    /// Onde o cursor está no card, e o tamanho dele: o macOS alinha a imagem do arrasto
    /// ao canto do card, então a pílula é desenhada no ponto onde o card foi pego.
    @State private var pointer: CGPoint = .zero
    @State private var size: CGSize = .zero

    var body: some View {
        HStack(spacing: 10) {
            Badge(symbol: kind.icon, tint: kind.iconTint ?? .aqua)
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.label)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Text(kind.summary)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 4)
            DragHandle(active: hovering)
                .help(isFull ? "Arraste para cima de um widget da ilha para trocar" : "Arraste para a ilha")
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
        .background(Color.white.opacity(hovering ? 0.09 : 0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onContinuousHover { phase in
            if case .active(let point) = phase { pointer = point }
        }
        .background(GeometryReader { proxy in
            Color.clear.onAppear { size = proxy.size }.onChange(of: proxy.size) { _, new in size = new }
        })
        // O card todo arrasta; a mãozinha de arrastar só aparece sobre a alça.
        .onDrag {
            onDragStart()
            return NSItemProvider(object: "kind:\(kind.rawValue)" as NSString)
        } preview: {
            // Ícone da pílula logo sob o cursor, onde quer que o card tenha sido pego.
            ZStack(alignment: .topLeading) {
                Color.clear
                DragChip(kind: kind)
                    .fixedSize()
                    .offset(x: pointer.x - 22, y: pointer.y - 22)
            }
            .frame(width: size.width + 240, height: max(size.height, pointer.y + 30), alignment: .topLeading)
        }
        .help("Clique para ver os ajustes ou arraste para a ilha")
    }
}

/// Alça de seis pontos: indica que o card arrasta; só sobre ela o cursor vira a mãozinha.
private struct DragHandle: View {
    let active: Bool
    @State private var hovering = false

    var body: some View {
        Grid(horizontalSpacing: 3.5, verticalSpacing: 3.5) {
            ForEach(0..<3, id: \.self) { _ in
                GridRow {
                    Circle().frame(width: 3.5, height: 3.5)
                    Circle().frame(width: 3.5, height: 3.5)
                }
            }
        }
        .foregroundStyle(hovering ? Color.aqua : .white.opacity(active ? 0.55 : 0.3))
        .frame(width: 28, height: 36)
        .background(Color.white.opacity(hovering ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contentShape(Rectangle())
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.12)) { hovering = inside }
            if inside { NSCursor.openHand.push() } else { NSCursor.pop() }
        }
    }
}

// MARK: - Peças no estilo Ajustes

/// Várias linhas num bloco só, como nos Ajustes do sistema.
private struct SettingsGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.06)))
    }
}

private struct RowDivider: View {
    var inset: CGFloat = 14

    var body: some View {
        Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1).padding(.leading, inset)
    }
}

/// Título pequeno acima de um grupo, com ícone colorido.
private struct GroupHeader: View {
    let title: String
    let symbol: String
    let tint: Color

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(tint)
            SectionTitle(text: title)
        }
        .padding(.leading, 4)
    }
}

/// Linha "rótulo ........ controle".
private struct SettingsRow<Control: View>: View {
    let label: String
    @ViewBuilder let control: Control

    var body: some View {
        HStack(spacing: 12) {
            Text(label).font(.system(size: 13))
            Spacer(minLength: 8)
            control
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
    }
}

/// Campo que parece texto comum; mostra o fundo só ao passar o mouse ou ao editar.
private struct InlineField: View {
    let placeholder: String
    @Binding var text: String
    var font: Font = .system(size: 13)
    var alignment: TextAlignment = .leading
    @FocusState private var focused: Bool
    @State private var hovering = false

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(font)
            .multilineTextAlignment(alignment)
            .focused($focused)
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(Color.white.opacity(focused ? 0.09 : hovering ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.aqua.opacity(focused ? 0.55 : 0), lineWidth: 1))
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: focused)
    }
}

/// "−" discreto que só aparece com o mouse sobre a linha.
private struct DeleteButton: View {
    let visible: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "minus.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(hovering ? Color.coral : .white.opacity(0.3))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(visible ? 1 : 0)
        .onHover { hovering = $0 }
        .help("Remover")
    }
}

/// Última linha de um grupo: "+ Adicionar …".
private struct AddRow: View {
    let title: String
    var disabled = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: "plus.circle.fill").font(.system(size: 13))
                Text(title).font(.system(size: 12.5, weight: .semibold, design: .rounded))
                Spacer()
            }
            .foregroundStyle(Color.aqua.opacity(disabled ? 0.3 : hovering ? 1 : 0.8))
            .padding(.horizontal, 14)
            .frame(height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hovering = $0 }
    }
}

/// Seletor em cápsula (o segmentado do sistema fica grande e chapado aqui).
private struct CapsuleSegments<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, title: String)]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let selected = selection == option.value
                Button {
                    withAnimation(.spring(duration: 0.3, bounce: 0.2)) { selection = option.value }
                } label: {
                    Text(option.title)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(selected ? 1 : 0.5))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(selected ? 0.15 : 0), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color.white.opacity(0.06), in: Capsule())
    }
}

/// Data "yyyy-MM-dd" num campo compacto, sem as setinhas.
private struct DateField: View {
    @Binding var key: String

    var body: some View { DateScrub(key: $key) }
}

private func plural(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

// MARK: - Hábitos

private struct HabitsEditor: View {
    @Binding var weekday: [Habit]
    @Binding var weekend: [Habit]
    @State private var showWeekend = Day.calendar.isDateInWeekend(Date())
    @State private var dragging: String?

    var body: some View {
        let list = showWeekend ? $weekend : $weekday
        let count = list.wrappedValue.count
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                CapsuleSegments(selection: $showWeekend, options: [(false, "Dia útil"), (true, "Fim de semana")])
                Spacer()
                Text("\(count) de \(NotchGeometry.maxHabitRows)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.4))
            }
            SettingsGroup {
                ForEach(list) { $habit in
                    if habit.id != list.wrappedValue.first?.id { RowDivider(inset: 50) }
                    HabitEditRow(habit: $habit) {
                        list.wrappedValue.removeAll { $0.id == habit.id }
                    }
                    .opacity(dragging == habit.id ? 0.4 : 1)
                    .onDrag {
                        dragging = habit.id
                        return NSItemProvider(object: habit.id as NSString)
                    }
                    .onDrop(of: [.text], delegate: ReorderDelegate(target: habit.id, items: list, dragging: $dragging))
                }
                if count > 0 { RowDivider(inset: 14) }
                AddRow(title: "Adicionar hábito", disabled: count >= NotchGeometry.maxHabitRows) {
                    list.wrappedValue.append(Habit(id: UUID().uuidString, name: "Novo hábito", nameAfterExam: nil, icon: "star.fill"))
                }
            }
            Hint(text: "Arraste uma linha para mudar a ordem no widget. O campo com o capelo é o nome que o hábito passa a ter depois do evento.")
                .padding(.leading, 4)
        }
        .animation(.spring(duration: 0.35, bounce: 0.15), value: list.wrappedValue.map(\.id))
        .onReceive(DragReset.tick) { _ in
            if dragging != nil, NSEvent.pressedMouseButtons == 0 { dragging = nil }
        }
    }
}

private struct HabitEditRow: View {
    @Binding var habit: Habit
    let onDelete: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            IconPicker(icon: $habit.icon)
            InlineField(placeholder: "Nome do hábito", text: $habit.name, font: .system(size: 13.5, weight: .medium))
            AfterExamField(text: optional($habit.nameAfterExam), rowHovering: hovering)
            DeleteButton(visible: hovering, action: onDelete)
        }
        .padding(.leading, 9)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .background(Color.white.opacity(hovering ? 0.025 : 0))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

/// Nome depois da prova: só aparece quando preenchido ou com o mouse na linha.
private struct AfterExamField: View {
    @Binding var text: String
    let rowHovering: Bool
    @FocusState private var focused: Bool

    var body: some View {
        let shown = !text.isEmpty || rowHovering || focused
        HStack(spacing: 5) {
            Image(systemName: "graduationcap.fill")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(Color.coral.opacity(text.isEmpty ? 0.5 : 0.9))
            TextField("depois do evento", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.7))
                .focused($focused)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(width: 168)
        .background(Color.white.opacity(focused ? 0.09 : 0.05), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.aqua.opacity(focused ? 0.55 : 0), lineWidth: 1))
        .opacity(shown ? 1 : 0)
        .animation(.easeOut(duration: 0.15), value: shown)
        .help("Nome usado a partir do dia seguinte ao evento")
    }
}

private struct IconPicker: View {
    @Binding var icon: String

    private static let options: [(symbol: String, name: String)] = [
        ("figure.run", "Treino"), ("book.fill", "Estudo"), ("bubble.left.and.bubble.right.fill", "Conversa"),
        ("briefcase.fill", "Trabalho"), ("moon.zzz.fill", "Sono"), ("drop.fill", "Água"),
        ("fork.knife", "Alimentação"), ("heart.fill", "Saúde"), ("brain.head.profile", "Mente"),
        ("pencil", "Escrita"), ("laptopcomputer", "Código"), ("dollarsign.circle.fill", "Dinheiro"),
        ("music.note", "Música"), ("leaf.fill", "Natureza"), ("star.fill", "Outro"),
    ]

    var body: some View {
        Menu {
            ForEach(Self.options, id: \.symbol) { option in
                Button { icon = option.symbol } label: {
                    Label(option.name, systemImage: option.symbol)
                }
            }
        } label: {
            Badge(symbol: icon)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Trocar ícone")
    }
}

// MARK: - Agenda

/// A agenda como linha do tempo: hora, ponto e título; o bloco de agora fica em destaque.
private struct ScheduleEditor: View {
    @Binding var weekday: [ScheduleBlock]
    @Binding var weekend: [ScheduleBlock]
    @State private var showWeekend = Day.calendar.isDateInWeekend(Date())

    var body: some View {
        let list = showWeekend ? $weekend : $weekday
        let blocks = list.wrappedValue
        let nowID = currentID(blocks)
        VStack(alignment: .leading, spacing: 10) {
            CapsuleSegments(selection: $showWeekend, options: [(false, "Dia útil"), (true, "Fim de semana")])
            SettingsGroup {
                VStack(spacing: 0) {
                    ForEach(list) { $block in
                        let index = blocks.firstIndex { $0.id == block.id } ?? 0
                        ScheduleRow(block: $block,
                                    next: index + 1 < blocks.count ? blocks[index + 1] : nil,
                                    isNow: block.id == nowID,
                                    isFirst: index == 0,
                                    isLast: index == blocks.count - 1) {
                            list.wrappedValue.removeAll { $0.id == block.id }
                        }
                    }
                }
                .padding(.vertical, 6)
                RowDivider(inset: 14)
                AddRow(title: "Adicionar bloco") {
                    let last = blocks.map(\.minutes).max() ?? 11 * 60
                    let minutes = min(last + 60, 23 * 60)
                    list.wrappedValue.append(ScheduleBlock(time: String(format: "%02d:%02d", minutes / 60, minutes % 60), title: "Novo bloco"))
                }
            }
            Hint(text: "Cada bloco vai até o começo do próximo, e a ilha avisa quando ele muda. A lista se ordena sozinha pela hora.")
                .padding(.leading, 4)
        }
        .animation(.spring(duration: 0.4, bounce: 0.15), value: blocks.map(\.id))
        // Reordena pela hora um instante depois de editar, para a linha não fugir no meio da digitação.
        .task(id: blocks.map(\.time)) {
            try? await Task.sleep(for: .seconds(1.2))
            let sorted = list.wrappedValue.sorted { $0.minutes < $1.minutes }
            if sorted.map(\.id) != list.wrappedValue.map(\.id) { list.wrappedValue = sorted }
        }
    }

    /// Bloco em andamento, só quando a lista mostrada é a de hoje.
    private func currentID(_ blocks: [ScheduleBlock]) -> String? {
        guard showWeekend == Day.calendar.isDateInWeekend(Date()) else { return nil }
        let c = Day.calendar.dateComponents([.hour, .minute], from: Date())
        let now = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        return blocks.sorted { $0.minutes < $1.minutes }.last { $0.minutes <= now }?.id
    }
}

private struct ScheduleRow: View {
    @Binding var block: ScheduleBlock
    let next: ScheduleBlock?
    let isNow: Bool
    let isFirst: Bool
    let isLast: Bool
    let onDelete: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            TimeScrub(time: $block.time)
            timeline
            InlineField(placeholder: "Bloco", text: $block.title,
                        font: .system(size: 13.5, weight: isNow ? .semibold : .medium))
            if isNow {
                Text("AGORA")
                    .font(.system(size: 9, weight: .heavy, design: .rounded))
                    .kerning(0.5)
                    .foregroundStyle(.black)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.aqua, in: Capsule())
            }
            Text(duration)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.35))
                .frame(width: 52, alignment: .trailing)
            DeleteButton(visible: hovering, action: onDelete)
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .frame(height: 42)
        .background(Color.aqua.opacity(isNow ? 0.07 : 0))
        .background(Color.white.opacity(hovering ? 0.025 : 0))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    /// Ponto do bloco sobre uma linha que liga ao anterior e ao próximo.
    private var timeline: some View {
        ZStack {
            VStack(spacing: 0) {
                Rectangle().fill(Color.white.opacity(isFirst ? 0 : 0.12)).frame(width: 2)
                Rectangle().fill(Color.white.opacity(isLast ? 0 : 0.12)).frame(width: 2)
            }
            Circle()
                .fill(isNow ? Color.aqua : Color(white: 0.4))
                .frame(width: isNow ? 9 : 7, height: isNow ? 9 : 7)
                .overlay(Circle().strokeBorder(Color.aqua.opacity(isNow ? 0.35 : 0), lineWidth: 4).padding(-4))
        }
        .frame(width: 14, height: 42)
    }

    private var duration: String {
        guard let next, next.minutes > block.minutes else { return "" }
        let m = next.minutes - block.minutes
        if m < 60 { return "\(m) min" }
        return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60)"
    }
}

// MARK: - Datas e avisos

enum DatesPart: CaseIterable { case vacation, exam, alerts, closedIsland }

private struct DatesEditor: View {
    @Binding var data: AppData
    var parts: Set<DatesPart> = Set(DatesPart.allCases)
    @AppStorage(NotchGeometry.sideLabelsKey) private var sideLabels = false
    @AppStorage(AppDelegate.claudeAlertsKey) private var claudeAlerts = true
    @AppStorage(Buddy.modeKey) private var buddyMode = "always"
    @State private var permissionHook = ClaudeHook.isInstalled
    @State private var hookError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if parts.contains(.exam) {
                group("Evento", symbol: "flag.fill", tint: .coral, footer: examSummary) {
                    SettingsRow(label: "Nome") {
                        InlineField(placeholder: "Prova, viagem, show…", text: $data.examLabel, alignment: .trailing)
                            .frame(width: 180)
                    }
                    RowDivider()
                    SettingsRow(label: "Data") { DateField(key: $data.examDate) }
                }
            }
            if parts.contains(.vacation) {
                group("Período", symbol: "sun.max.fill", tint: .sol, footer: vacationSummary) {
                    SettingsRow(label: "Nome") {
                        InlineField(placeholder: "Férias", text: Binding(
                            get: { data.periodLabel ?? "" },
                            set: { data.periodLabel = $0.isEmpty ? nil : $0 }
                        ), alignment: .trailing)
                        .frame(width: 180)
                    }
                    RowDivider()
                    SettingsRow(label: "Início") { DateField(key: $data.vacationStart) }
                    RowDivider()
                    SettingsRow(label: "Fim") { DateField(key: $data.vacationEnd) }
                }
            }
            if parts.contains(.alerts) {
                group("Avisos do Claude", symbol: "bell.fill", tint: .claudeOrange,
                      footer: (!claudeAlerts ? "Sem avisos e sem bichinho."
                        : buddyMode == "always"
                        ? "O bichinho fica pendurado no notch enquanto o Claude trabalha: lâmpada pensando, capacete rodando ferramenta, balão escrevendo, mão levantada quando pergunta algo. Dorme e se esconde quando ele para."
                        : "O bichinho fica escondido e só sai quando o Claude termina, pergunta algo ou o limite muda.")
                        + (claudeAlerts ? " Pedidos de permissão precisam de um hook em ~/.claude/settings.json; o notchd guarda uma cópia do original, e desligar tira o hook." : "")) {
                    SettingsRow(label: "Avisar quando terminar a vez e no limite de uso") {
                        Toggle("", isOn: $claudeAlerts).labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                    RowDivider()
                    SettingsRow(label: "Bichinho") {
                        CapsuleSegments(selection: $buddyMode, options: [("always", "Sempre à mostra"), ("events", "Só nos avisos")])
                            .disabled(!claudeAlerts)
                            .opacity(claudeAlerts ? 1 : 0.4)
                    }
                    RowDivider()
                    SettingsRow(label: "Avisar também quando pedir permissão") {
                        Toggle("", isOn: Binding(get: { permissionHook }, set: setPermissionHook))
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                            .disabled(!claudeAlerts)
                            .opacity(claudeAlerts ? 1 : 0.4)
                    }
                }
                if let hookError {
                    Text(hookError)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.coral)
                        .padding(.horizontal, 4)
                        .padding(.top, -14)
                }
            }
            if parts.contains(.closedIsland) {
                group("Ilha fechada", symbol: "capsule.fill", tint: .aqua, footer: nil) {
                    SettingsRow(label: "Mostrar resumo ao lado do notch") {
                        Toggle("", isOn: $sideLabels).labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                }
            }
        }
    }

    private func setPermissionHook(_ on: Bool) {
        do {
            if on { try ClaudeHook.install() } else { try ClaudeHook.uninstall() }
            hookError = nil
        } catch {
            hookError = error.localizedDescription
        }
        permissionHook = ClaudeHook.isInstalled
    }

    private func group<Content: View>(_ title: String, symbol: String, tint: Color, footer: String?,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            GroupHeader(title: title, symbol: symbol, tint: tint)
            SettingsGroup { content() }
            if let footer {
                Hint(text: footer).padding(.horizontal, 4)
            }
        }
    }

    private var vacationSummary: String? {
        guard let start = Day.date(data.vacationStart), let end = Day.date(data.vacationEnd) else { return nil }
        let total = Day.days(from: start, to: end) + 1
        guard total > 0 else { return "O fim está antes do início." }
        let today = Date()
        let toStart = Day.days(from: today, to: start)
        let status: String
        if toStart > 0 { status = toStart == 1 ? "começa amanhã" : "começa em \(toStart) dias" }
        else if Day.days(from: today, to: end) >= 0 { status = "hoje é o dia \(1 - toStart) de \(total)" }
        else { status = "já acabou" }
        return "\(data.periodName): \(plural(total, "dia", "dias")) · \(status)"
    }

    private var examSummary: String? {
        guard let exam = Day.date(data.examDate) else { return nil }
        let days = Day.days(from: Date(), to: exam)
        let name = data.examLabel.isEmpty ? "O evento" : data.examLabel
        if days > 0 { return "\(name) em \(Day.dayMonth(exam)) · faltam \(plural(days, "dia", "dias"))" }
        if days == 0 { return "\(name) é hoje. Boa sorte!" }
        return "\(name) foi há \(plural(-days, "dia", "dias")). Desde então, os hábitos usam o nome de depois do evento."
    }
}
