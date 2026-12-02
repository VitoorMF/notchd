import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

extension WidgetKind {
    var icon: String {
        switch self {
        case .today: return "calendar"
        case .habits: return "checklist"
        case .agenda: return "calendar.day.timeline.left"
        case .week: return "chart.bar.fill"
        case .clock: return "clock.fill"
        case .pomodoro: return "timer"
        case .claude: return SymbolIcon.claude
        case .spotify: return SymbolIcon.spotify
        case .note: return "note.text"
        case .countdown: return "hourglass"
        case .water: return "drop.fill"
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
            ZStack(alignment: .bottom) {
                WidgetTray(store: store, widgets: widgets, draggingKind: $draggingKind) { focus = $0 }
                    .frame(maxHeight: .infinity, alignment: .top)
                if let current {
                    SettingsSheet {
                        WidgetDetail(store: store, focus: current, data: data, widgets: widgets) { focus = $0 }
                            .id(current)
                    } onClose: { focus = nil }
                    .transition(.move(edge: .bottom))
                    .zIndex(1)
                }
            }
            .clipped()
        }
        .frame(minWidth: 740, minHeight: 500)
        .background(Self.background)
        // Esc volta para a galeria.
        .background(Button("") { focus = nil }.keyboardShortcut(.cancelAction).opacity(0))
        .animation(.spring(duration: 0.38, bounce: 0.14), value: current)
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(.dark)
        .tint(.aqua)
    }
}

// MARK: - Ajustes de um widget

private struct WidgetDetail: View {
    @ObservedObject var store: RoutineStore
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
            header
            if let kind {
                // O widget de verdade à esquerda, mudando ao vivo; o editor dele à direita.
                HStack(alignment: .top, spacing: 22) {
                    WidgetPreviewTile(config: config?.wrappedValue ?? WidgetConfig(kind), store: store, caption: caption(kind))
                    VStack(alignment: .leading, spacing: 12) { content }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                content
                restoreSection
            }
        }
    }

    private func caption(_ kind: WidgetKind) -> String? {
        switch kind {
        case .agenda: return tr("A linha coral é agora. Entre um bloco e outro, o widget mostra Livre.")
        case .today: return tr("Hoje, o evento e o período na mesma régua.")
        case .pomodoro, .countdown: return config == nil ? nil : tr("Mudou aqui, muda no widget.")
        case .water: return config == nil ? nil : tr("Clique em Copo no widget a cada copo que beber.")
        case .note: return config == nil ? nil : tr("Escreve aqui, aparece na ilha.")
        case .habits, .week: return tr("Clique num hábito na ilha para marcar o dia.")
        case .claude: return tr("Clique no widget para abrir o Claude.")
        case .clock: return tr("Clique no widget para abrir o app Relógio.")
        case .spotify: return tr("Clique na capa para abrir o Spotify.")
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Badge(symbol: kind?.icon ?? "gearshape.fill", tint: (config?.wrappedValue.type.allowsMany == true ? config?.wrappedValue.color : nil) ?? kind?.iconTint ?? .aqua)
                .scaleEffect(1.25)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(kind?.label ?? tr("Geral"))
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                Text(kind?.summary ?? tr("Ilha fechada, início com o Mac e seus dados"))
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
            }
            Spacer()
            if let id = widgetID {
                PillButton(title: tr("Tirar da ilha"), symbol: "minus.circle.fill", tint: .coral) {
                    widgets.removeAll { $0.id == id }
                    open(nil)
                }
            } else if canAdd, let kind {
                PillButton(title: tr("Pôr na ilha"), symbol: "plus.circle.fill", tint: .aqua) {
                    let new = WidgetConfig(kind)
                    widgets.append(new)
                    open(.widget(new.id))
                }
            }
        }
        // Espaço para o X de fechar a folha.
        .padding(.trailing, 30)
    }

    @State private var confirmRestore = false

    /// No Geral: voltar a ilha para os widgets padrão (pede confirmação).
    private var restoreSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            GroupHeader(title: tr("Recomeçar"), symbol: "arrow.counterclockwise", tint: .white.opacity(0.6))
            SettingsGroup {
                SettingsRow(label: tr("Voltar a ilha para os widgets padrão")) {
                    Button(tr("Restaurar…")) { confirmRestore = true }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.coral)
                }
            }
        }
        .confirmationDialog(tr("Voltar a ilha para os widgets padrão?"), isPresented: $confirmRestore) {
            Button(tr("Restaurar"), role: .destructive) { widgets = WidgetConfig.defaultLayout }
            Button(tr("Cancelar"), role: .cancel) {}
        } message: {
            Text(tr("Os widgets de agora saem da ilha. Hábitos, agenda e datas continuam como estão."))
        }
    }

    @ViewBuilder private var content: some View {
        switch kind {
        case nil:
            GeneralSettings(store: store, open: open)
        case .today:
            DatesEditor(data: $data, parts: [.vacation, .exam])
        case .habits, .week:
            HabitsEditor(weekday: $data.weekdayHabits, weekend: $data.weekendHabits, completions: $data.completions)
            if kind == .week { Hint(text: tr("A Semana mostra estes mesmos hábitos, dos últimos 7 dias.")) }
        case .agenda:
            ScheduleEditor(weekday: $data.weekdaySchedule, weekend: $data.weekendSchedule, calendar: store.calendar)
        case .claude:
            ClaudeSettings(monitor: store.claude)
        case .clock:
            ClockSettings { open(.kind(.agenda)) }
        case .spotify:
            SpotifySettings(spotify: store.spotify, onIsland: widgets.prefix(WidgetLayout.maxCount).contains { $0.type == .spotify })
        case .pomodoro, .note, .countdown, .water:
            if let config {
                WidgetSettings(widget: config)
            } else {
                Hint(text: kind?.allowsMany == true
                     ? tr("Cada \(kind?.label ?? "") tem os próprios ajustes: ponha na ilha e clique nele lá em cima para ajustar.")
                     : widgets.count >= WidgetLayout.maxCount
                     ? tr("Os ajustes aparecem depois de pôr o widget na ilha. Ela está cheia: arraste este widget da bandeja por cima de outro para trocar.")
                     : tr("Os ajustes aparecem depois de pôr o widget na ilha: use o botão Pôr na ilha aqui em cima."))
            }
        }
    }
}

/// O widget no tamanho da ilha, ao vivo, ao lado do editor.
private struct WidgetPreviewTile: View {
    let config: WidgetConfig
    @ObservedObject var store: RoutineStore
    let caption: String?

    static let height: CGFloat = 168

    var body: some View {
        let width = WidgetLayout.preferredWidth(config.type)
        VStack(alignment: .leading, spacing: 10) {
            WidgetView(config: config, store: store)
                .frame(width: width, height: Self.height)
                .allowsHitTesting(false)
                .padding(8)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.white.opacity(0.06)))
            if let caption {
                Text(caption)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.42))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
        .frame(width: width + 16)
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
        .overlay(alignment: .top) {
            // Convite discreto: cabe mais um. Some com a ilha cheia ou durante o arraste
            // (aí a própria ilha mostra o vão).
            if !isFull && draggingKind == nil {
                AddSlotHint()
                    .offset(x: (size.width / 2 + flare) * scale + 26, y: (top + bottom) / 2 - 15)
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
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

/// "+" tracejado ao lado da ilha: ainda cabe um widget, é só arrastar da bandeja.
private struct AddSlotHint: View {
    @State private var hovering = false

    var body: some View {
        Image(systemName: "plus")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(hovering ? Color.aqua : .white.opacity(0.35))
            .frame(width: 30, height: 30)
            .background(
                Circle().strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    .foregroundStyle(hovering ? Color.aqua : .white.opacity(0.25))
            )
            .contentShape(Circle())
            .onHover { hovering = $0 }
            .help(tr("Cabe mais um widget: arraste um da bandeja para a ilha"))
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
                    Text(tr("Trocar por \(kind.label)"))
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

/// Bandeja embaixo da prévia: cada widget em miniatura, ao vivo, para arrastar para a ilha.
/// Os que já estão na ilha (e só podem ter um) ficam apagados; clicar abre os ajustes.
private struct WidgetTray: View {
    @ObservedObject var store: RoutineStore
    @Binding var widgets: [WidgetConfig]
    @Binding var draggingKind: WidgetKind?
    let open: (EditorFocus) -> Void

    private var isFull: Bool { widgets.count >= WidgetLayout.maxCount }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr("Widgets"))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                Text(isFull ? tr("Ilha cheia: solte em cima de um widget para trocar") : tr("Arraste para a ilha · clique para ajustar"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.4))
                Spacer()
                PillButton(title: tr("Geral"), symbol: "gearshape.fill", tint: .white.opacity(0.8)) { open(.general) }
                    .help(tr("Datas, avisos, ilha fechada e restaurar"))
            }
            .padding(.horizontal, 24)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    // Os que ainda podem entrar vêm primeiro; os que já estão na ilha, no fim.
                    let isUsed = { (kind: WidgetKind) in !kind.allowsMany && widgets.contains { $0.type == kind } }
                    ForEach(WidgetKind.allCases.filter { !isUsed($0) } + WidgetKind.allCases.filter(isUsed)) { kind in
                        let placed = widgets.first { $0.type == kind }
                        let used = placed != nil && !kind.allowsMany
                        TrayItem(kind: kind, store: store, used: used, isFull: isFull,
                                 onDragStart: { draggingKind = kind },
                                 onOpen: { open(placed.map { .widget($0.id) } ?? .kind(kind)) })
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 6)
            }
        }
        .padding(.top, 14)
        .animation(.spring(duration: 0.35, bounce: 0.15), value: widgets.map(\.id))
        .onReceive(DragReset.tick) { _ in
            // Arraste cancelado (soltou fora da ilha): limpa o estado.
            if draggingKind != nil, NSEvent.pressedMouseButtons == 0 { draggingKind = nil }
        }
    }
}

/// Um widget de verdade, reduzido, com o nome embaixo.
private struct TrayItem: View {
    let kind: WidgetKind
    @ObservedObject var store: RoutineStore
    let used: Bool
    let isFull: Bool
    let onDragStart: () -> Void
    let onOpen: () -> Void
    @State private var hovering = false
    @State private var pointer: CGPoint = .zero
    @State private var size: CGSize = .zero

    static let scale: CGFloat = 0.74
    static let tileHeight: CGFloat = 168

    var body: some View {
        let width = WidgetLayout.preferredWidth(kind)
        VStack(spacing: 7) {
            WidgetView(config: WidgetConfig(kind), store: store)
                .frame(width: width, height: Self.tileHeight)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .allowsHitTesting(false)
                .scaleEffect(Self.scale, anchor: .topLeading)
                .frame(width: width * Self.scale, height: Self.tileHeight * Self.scale, alignment: .topLeading)
                .overlay(
                    RoundedRectangle(cornerRadius: 22 * Self.scale, style: .continuous)
                        .strokeBorder(Color.aqua.opacity(hovering && !used ? 0.9 : 0), lineWidth: 1.5)
                )
                .overlay(alignment: .topTrailing) {
                    if used {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.aqua, Color.black)
                            .offset(x: 5, y: -5)
                    }
                }
                .scaleEffect(hovering && !used ? 1.04 : 1)
            Text(kind.label)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(hovering ? 0.9 : 0.55))
        }
        .opacity(used ? 0.4 : 1)
        .contentShape(Rectangle())
        .onHover { inside in withAnimation(.easeOut(duration: 0.15)) { hovering = inside } }
        .onContinuousHover { phase in
            if case .active(let point) = phase { pointer = point }
        }
        .background(GeometryReader { proxy in
            Color.clear.onAppear { size = proxy.size }.onChange(of: proxy.size) { _, new in size = new }
        })
        .onTapGesture(perform: onOpen)
        .modifier(TrayDrag(enabled: !used, kind: kind, pointer: pointer, size: size, onDragStart: onDragStart))
        .help(used ? tr("Já está na ilha · clique para ajustar")
              : isFull ? tr("Arraste para cima de um widget da ilha para trocar") : tr("Arraste para a ilha · clique para ajustar"))
    }
}

/// Arrasto da miniatura (só se ela ainda pode entrar), com a pílula sob o cursor.
private struct TrayDrag: ViewModifier {
    let enabled: Bool
    let kind: WidgetKind
    let pointer: CGPoint
    let size: CGSize
    let onDragStart: () -> Void

    /// Folga em volta da miniatura: a pílula cabe mesmo pegando na borda.
    private static let pad: CGFloat = 220

    func body(content: Content) -> some View {
        if enabled {
            content.onDrag {
                onDragStart()
                return NSItemProvider(object: "kind:\(kind.rawValue)" as NSString)
            } preview: {
                // O macOS centraliza a imagem do arrasto na view de origem. Com a imagem do
                // tamanho da miniatura mais a mesma folga dos quatro lados, o centro bate e a
                // pílula, desenhada no ponto onde o mouse pegou, fica sob o ponteiro.
                ZStack(alignment: .topLeading) {
                    Color.clear
                    DragChip(kind: kind)
                        .fixedSize()
                        .offset(x: pointer.x + Self.pad - 22, y: pointer.y + Self.pad - 22)
                }
                .frame(width: size.width + 2 * Self.pad, height: size.height + 2 * Self.pad, alignment: .topLeading)
            }
        } else {
            content
        }
    }
}

/// Painel que sobe por cima da bandeja com os ajustes; a ilha continua à vista em cima.
private struct SettingsSheet<Content: View>: View {
    @ViewBuilder let content: Content
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(Color.white.opacity(0.2))
                .frame(width: 36, height: 4)
                .padding(.top, 8)
            ScrollView {
                content
                    .frame(maxWidth: 720)
                    .padding(.horizontal, 24)
                    .padding(.top, 6)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 18, topTrailingRadius: 18, style: .continuous)
                .fill(Color(white: 0.135))
                .shadow(color: .black.opacity(0.45), radius: 18, y: -4)
        )
        .overlay(alignment: .topTrailing) {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: 24, height: 24)
                    .background(Color.white.opacity(0.08), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(tr("Fechar (Esc)"))
            .padding(12)
        }
        .padding(.top, 6)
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

/// Ajustes de um widget configurável, cada um do seu jeito.
private struct WidgetSettings: View {
    @Binding var widget: WidgetConfig

    var body: some View {
        switch widget.type {
        case .note:
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    InlineField(placeholder: tr("Nota"), text: optional($widget.title),
                                font: .system(size: 15, weight: .semibold, design: .rounded))
                    TextField(tr("Escreva aqui"), text: optional($widget.text), axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13.5))
                        .lineLimit(5...9)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                }
                .padding(10)
                .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(tint.opacity(0.35)))
                colorRow
            }
        case .countdown:
            VStack(alignment: .leading, spacing: 12) {
                InlineField(placeholder: tr("Nome (ex.: Viagem)"), text: optional($widget.title),
                            font: .system(size: 15, weight: .semibold, design: .rounded))
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(daysText.number)
                            .font(.system(size: 40, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(tint)
                            .contentTransition(.numericText())
                        Text(daysText.label).font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 8) {
                        DateField(key: Binding(get: { widget.date ?? Day.key(Date()) }, set: { widget.date = $0 }))
                        HStack(spacing: 6) {
                            quick(tr("+1 sem"), days: 7)
                            quick(tr("+1 mês"), days: 30)
                        }
                    }
                }
                .padding(14)
                .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .animation(.snappy(duration: 0.2), value: widget.date)
                colorRow
            }
        case .water:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    NumberRoll(title: tr("Meta · copos"), value: $widget.waterGoal, fallback: 8, range: 1...20, step: 1, tint: .aqua)
                    NumberRoll(title: tr("Copo · ml"), value: $widget.glassML, fallback: 250, range: 50...1000, step: 50, tint: .aqua)
                    NumberRoll(title: tr("Lembrete · min"), value: $widget.remindMinutes, fallback: 60, range: 0...240, step: 15,
                               tint: .sol, zeroText: tr("Off"))
                }
                let goal = widget.waterGoal ?? 8, glass = widget.glassML ?? 250, every = widget.remindMinutes ?? 60
                Hint(text: tr("Meta de \(RoutineStore.liters(goal * glass)) por dia. ")
                     + (every == 0 ? tr("Sem lembretes.") : tr("Das 8h às 22h, a ilha lembra de beber água se você passar \(every) min sem marcar um copo, até bater a meta.")))
                    .padding(.leading, 4)
            }
        default:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    MinuteRoll(title: tr("Foco"), value: $widget.focusMinutes, fallback: 25, tint: .coral)
                    MinuteRoll(title: tr("Pausa"), value: $widget.breakMinutes, fallback: 5, tint: .aqua)
                    MinuteRoll(title: tr("Pausa longa"), value: $widget.longBreakMinutes, fallback: 15, tint: .aqua)
                }
                Hint(text: tr("Role ou arraste os números para cima e para baixo. A pausa longa vem a cada 4 focos."))
                    .padding(.leading, 4)
            }
        }
    }

    private var tint: Color { widget.color }

    private var colorRow: some View {
        HStack(spacing: 10) {
            Text(tr("Cor")).font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
            TintDots(tint: $widget.tint)
        }
        .padding(.leading, 4)
    }

    private var daysText: (number: String, label: String) {
        guard let date = widget.date.flatMap(Day.date) else { return ("–", tr("escolha uma data")) }
        let days = Day.days(from: Date(), to: date)
        if days == 0 { return (tr("Hoje"), Day.dayMonth(date)) }
        return days > 0 ? ("\(days)", tr("\(days == 1 ? tr("dia") : tr("dias")) até \(Day.dayMonth(date))"))
                        : ("\(-days)", tr("\(days == -1 ? tr("dia") : tr("dias")) desde \(Day.dayMonth(date))"))
    }

    private func quick(_ title: String, days: Int) -> some View {
        Button {
            let base = widget.date.flatMap(Day.date) ?? Date()
            widget.date = Day.key(Day.calendar.date(byAdding: .day, value: days, to: base) ?? base)
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.7))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Roleta genérica: número grande que muda rolando ou arrastando, de `step` em `step` (⌥ de 1 em 1).
private struct NumberRoll: View {
    let title: String
    @Binding var value: Int?
    let fallback: Int
    let range: ClosedRange<Int>
    let step: Int
    let tint: Color
    var zeroText: String? = nil
    @State private var hovering = false

    private func text(_ v: Int) -> String { v == 0 ? (zeroText ?? "0") : "\(v)" }

    var body: some View {
        let current = value ?? fallback
        let up = min(range.upperBound, current + step), down = max(range.lowerBound, current - step)
        VStack(spacing: 1) {
            Text(up != current ? text(up) : " ")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(hovering ? 0.35 : 0.18))
            Text(text(current))
                .font(.system(size: 36, weight: .semibold, design: .rounded))
                .foregroundStyle(hovering ? tint : .white)
                .contentTransition(.numericText())
            Text(down != current ? text(down) : " ")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(hovering ? 0.35 : 0.18))
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
                .padding(.top, 6)
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color.white.opacity(hovering ? 0.07 : 0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(tint.opacity(hovering ? 0.5 : 0.08)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .scrubbable { d, fine in
            let v = value ?? fallback
            value = min(range.upperBound, max(range.lowerBound, v + d * (fine ? 1 : step)))
        }
        .help(tr("Role ou arraste para cima e para baixo · ⌥ de 1 em 1"))
        .animation(.snappy(duration: 0.18), value: current)
    }
}

/// Número grande que muda rolando ou arrastando, com o vizinho de cima e o de baixo à vista.
private struct MinuteRoll: View {
    let title: String
    @Binding var value: Int?
    let fallback: Int
    let tint: Color
    @State private var hovering = false

    private static func up(_ v: Int) -> Int { min(180, v + (v >= 10 ? 5 : 1)) }
    private static func down(_ v: Int) -> Int { max(1, v - (v > 10 ? 5 : 1)) }

    var body: some View {
        let current = value ?? fallback
        VStack(spacing: 1) {
            Text(current < 180 ? "\(Self.up(current))" : " ")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(hovering ? 0.35 : 0.18))
            Text("\(current)")
                .font(.system(size: 36, weight: .semibold, design: .rounded))
                .foregroundStyle(hovering ? tint : .white)
                .contentTransition(.numericText())
            Text(current > 1 ? "\(Self.down(current))" : " ")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(hovering ? 0.35 : 0.18))
            Text(tr("\(title) · min"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
                .padding(.top, 6)
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color.white.opacity(hovering ? 0.07 : 0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(tint.opacity(hovering ? 0.5 : 0.08)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .scrubbable { d, fine in
            let v = value ?? fallback
            value = fine ? min(180, max(1, v + d)) : d > 0 ? Self.up(v) : Self.down(v)
        }
        .help(tr("Role ou arraste para cima e para baixo · ⌥ de 1 em 1"))
        .animation(.snappy(duration: 0.18), value: current)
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
                Text(tr("\(current) min"))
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
                    .help(tr("Role por cima para mudar · ⌥ de 1 em 1"))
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
        ("aqua", .aqua, tr("Aqua")), ("coral", .coral, tr("Coral")), ("sol", .sol, tr("Sol")),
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
        .help(tr("Remover"))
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

/// "1 dia", "3 dias": as duas formas são traduzidas pelo catálogo.
private func plural(_ n: Int, _ one: String.LocalizationValue, _ many: String.LocalizationValue) -> String {
    "\(n) \(n == 1 ? tr(one) : tr(many))"
}

// MARK: - Hábitos

private struct HabitsEditor: View {
    @Binding var weekday: [Habit]
    @Binding var weekend: [Habit]
    @Binding var completions: [String: [String]]
    @State private var showWeekend = Day.calendar.isDateInWeekend(Date())
    @State private var dragging: String?

    var body: some View {
        let list = showWeekend ? $weekend : $weekday
        let count = list.wrappedValue.count
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                CapsuleSegments(selection: $showWeekend, options: [(false, tr("Dia útil")), (true, tr("Fim de semana"))])
                Spacer()
                Text(tr("\(count) de \(NotchGeometry.maxHabitRows)"))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.4))
            }
            SettingsGroup {
                WeekHeader(days: week, weekend: showWeekend)
                RowDivider(inset: 14)
                ForEach(list) { $habit in
                    if habit.id != list.wrappedValue.first?.id { RowDivider(inset: 50) }
                    HabitEditRow(habit: $habit, week: week, weekend: showWeekend, completions: $completions) {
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
                AddRow(title: tr("Adicionar hábito"), disabled: count >= NotchGeometry.maxHabitRows) {
                    list.wrappedValue.append(Habit(id: UUID().uuidString, name: tr("Novo hábito"), nameAfterExam: nil, icon: "star.fill"))
                }
            }
            Hint(text: tr("Clique nas bolinhas para marcar ou desmarcar um dia da última semana. Arraste uma linha para mudar a ordem no widget. O campo com o capelo é o nome que o hábito passa a ter depois do evento."))
                .padding(.leading, 4)
        }
        .animation(.spring(duration: 0.35, bounce: 0.15), value: list.wrappedValue.map(\.id))
        .onReceive(DragReset.tick) { _ in
            if dragging != nil, NSEvent.pressedMouseButtons == 0 { dragging = nil }
        }
    }

    /// Os últimos 7 dias, do mais antigo até hoje.
    private var week: [Date] {
        let today = Day.calendar.startOfDay(for: Date())
        return (0..<7).reversed().compactMap { Day.calendar.date(byAdding: .day, value: -$0, to: today) }
    }
}

/// Iniciais dos últimos 7 dias, em cima das bolinhas de cada hábito.
private struct WeekHeader: View {
    let days: [Date]
    let weekend: Bool

    static let initials = Day.calendar.veryShortWeekdaySymbols

    var body: some View {
        HStack(spacing: 0) {
            Text(weekend ? tr("Hábitos do fim de semana") : tr("Hábitos dos dias úteis"))
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.4))
            Spacer()
            ForEach(days, id: \.self) { day in
                let isToday = Day.calendar.isDateInToday(day)
                Text(Self.initials[(Day.calendar.component(.weekday, from: day) - 1) % 7])
                    .font(.system(size: 10, weight: isToday ? .heavy : .semibold, design: .rounded))
                    .foregroundStyle(isToday ? Color.aqua : .white.opacity(Day.calendar.isDateInWeekend(day) == weekend ? 0.45 : 0.15))
                    .frame(width: WeekDots.cell)
            }
            Color.clear.frame(width: 32)
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(height: 30)
    }
}

/// Uma bolinha por dia: cheia se o hábito foi feito; clicar marca ou desmarca.
/// Dias do outro tipo (fim de semana na lista de dias úteis e vice-versa) ficam apagados.
private struct WeekDots: View {
    let habitID: String
    let days: [Date]
    let weekend: Bool
    @Binding var completions: [String: [String]]

    static let cell: CGFloat = 20

    var body: some View {
        HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                let key = Day.key(day)
                let applies = Day.calendar.isDateInWeekend(day) == weekend
                let done = completions[key]?.contains(habitID) == true
                Button {
                    var list = completions[key] ?? []
                    if done { list.removeAll { $0 == habitID } } else { list.append(habitID) }
                    completions[key] = list.isEmpty ? nil : list
                } label: {
                    Circle()
                        .fill(done ? Color.aqua : Color.white.opacity(applies ? 0.08 : 0.03))
                        .overlay(Circle().strokeBorder(Color.white.opacity(done || !applies ? 0 : 0.18), lineWidth: 1))
                        .frame(width: 13, height: 13)
                        .frame(width: Self.cell, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!applies)
                .help(Day.dayMonth(day) + (done ? tr(" · feito") : ""))
            }
        }
        .animation(.snappy(duration: 0.15), value: completions)
    }
}

private struct HabitEditRow: View {
    @Binding var habit: Habit
    let week: [Date]
    let weekend: Bool
    @Binding var completions: [String: [String]]
    let onDelete: () -> Void
    @State private var hovering = false
    @State private var editingAfter = false

    var body: some View {
        let hasAfter = !(habit.nameAfterExam ?? "").isEmpty
        HStack(spacing: 6) {
            IconPicker(icon: $habit.icon)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 2) {
                    InlineField(placeholder: tr("Nome do hábito"), text: $habit.name, font: .system(size: 13.5, weight: .medium))
                    if !hasAfter && !editingAfter {
                        Button { editingAfter = true } label: {
                            Image(systemName: "graduationcap.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Color.coral.opacity(0.7))
                                .frame(width: 22, height: 22)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .opacity(hovering ? 1 : 0)
                        .help(tr("Dar outro nome para depois do evento"))
                    }
                }
                AfterExamField(text: optional($habit.nameAfterExam), open: $editingAfter)
                    .padding(.leading, 2)
            }
            Spacer(minLength: 4)
            WeekDots(habitID: habit.id, days: week, weekend: weekend, completions: $completions)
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

/// Nome depois do evento: aparece quando preenchido ou depois de clicar no capelo da linha.
private struct AfterExamField: View {
    @Binding var text: String
    @Binding var open: Bool
    @FocusState private var focused: Bool

    var body: some View {
        let shown = !text.isEmpty || open || focused
        HStack(spacing: 5) {
            Image(systemName: "graduationcap.fill")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(Color.coral.opacity(text.isEmpty ? 0.5 : 0.9))
            TextField(tr("depois do evento"), text: $text)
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
        .frame(height: shown ? nil : 0, alignment: .top)
        .clipped()
        .animation(.easeOut(duration: 0.15), value: shown)
        .onChange(of: open) { _, now in if now { focused = true } }
        .onChange(of: focused) { _, now in if !now, text.isEmpty { open = false } }
        .help(tr("Nome usado a partir do dia seguinte ao evento"))
    }
}

private struct IconPicker: View {
    @Binding var icon: String

    private static let options: [(symbol: String, name: String)] = [
        ("figure.run", tr("Treino")), ("book.fill", tr("Estudo")), ("bubble.left.and.bubble.right.fill", tr("Conversa")),
        ("briefcase.fill", tr("Trabalho")), ("moon.zzz.fill", tr("Sono")), ("drop.fill", tr("Água")),
        ("fork.knife", tr("Alimentação")), ("heart.fill", tr("Saúde")), ("brain.head.profile", tr("Mente")),
        ("pencil", tr("Escrita")), ("laptopcomputer", tr("Código")), ("dollarsign.circle.fill", tr("Dinheiro")),
        ("music.note", tr("Música")), ("leaf.fill", tr("Natureza")), ("star.fill", tr("Outro")),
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
        .help(tr("Trocar ícone"))
    }
}

// MARK: - Agenda

/// A agenda como linha do tempo: hora, ponto e título; o bloco de agora fica em destaque.
private struct ScheduleEditor: View {
    @Binding var weekday: [ScheduleBlock]
    @Binding var weekend: [ScheduleBlock]
    @ObservedObject var calendar: CalendarSource
    @State private var showWeekend = Day.calendar.isDateInWeekend(Date())

    var body: some View {
        let list = showWeekend ? $weekend : $weekday
        let blocks = list.wrappedValue
        let nowID = currentID(blocks)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                CapsuleSegments(selection: $showWeekend, options: [(false, tr("Dia útil")), (true, tr("Fim de semana"))])
                Spacer()
                PillButton(title: tr("Bloco"), symbol: "plus.circle.fill", tint: .aqua) {
                    let last = blocks.map(\.minutes).max() ?? 11 * 60
                    let minutes = min(last + 60, 23 * 60)
                    list.wrappedValue.append(ScheduleBlock(time: String(format: "%02d:%02d", minutes / 60, minutes % 60), title: tr("Novo bloco"), duration: 60))
                }
            }
            let isToday = showWeekend == Day.calendar.isDateInWeekend(Date())
            DayTimeline(blocks: list, showNow: isToday, nowID: nowID, events: isToday ? calendar.events : [])
            Hint(text: tr("Arraste um bloco para mudar a hora e puxe a borda de baixo para mudar a duração, de 15 em 15 min (com ⌥, de 5 em 5). Clique duas vezes num espaço vazio para criar um bloco ali."))
                .padding(.leading, 4)
            CalendarLink(calendar: calendar)
                .padding(.top, 8)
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
        let sorted = blocks.sorted { $0.minutes < $1.minutes }
        return sorted.last { $0.minutes <= now && now < $0.end(in: sorted) }?.id
    }
}

/// O dia como uma coluna de horas; cada bloco vai até o começo do próximo e muda de hora arrastando.
private struct DayTimeline: View {
    @Binding var blocks: [ScheduleBlock]
    let showNow: Bool
    let nowID: String?
    /// Eventos do Calendário (só quando a lista mostrada é a de hoje).
    var events: [ScheduleBlock] = []

    static let hourHeight: CGFloat = 64
    static let gutter: CGFloat = 38
    @State private var scrollHour: Int?
    @State private var draggingID: String?

    private var startHour: Int { min(6, ((blocks + events).map(\.minutes).min() ?? 360) / 60) }

    private func y(_ minutes: Int) -> CGFloat { CGFloat(minutes - startHour * 60) / 60 * Self.hourHeight }

    /// Blocos de arquivos antigos não têm duração (vão até o próximo). Antes de mexer em um,
    /// cada bloco guarda a duração que tem agora, para que mover um não estique o vizinho.
    private func detach() {
        let sorted = blocks.sorted { $0.minutes < $1.minutes }
        for i in blocks.indices where blocks[i].duration == nil {
            blocks[i].duration = blocks[i].end(in: sorted, lastFallback: 60) - blocks[i].minutes
        }
    }

    private var nowMinutes: Int {
        let c = Day.calendar.dateComponents([.hour, .minute], from: Date())
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    var body: some View {
        let sorted = blocks.sorted { $0.minutes < $1.minutes }
        let start = startHour
        ScrollView {
            VStack(spacing: 0) {
                ForEach(start...24, id: \.self) { hour in
                    HStack(spacing: 6) {
                        Text("\(hour)h")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.32))
                            .frame(width: Self.gutter - 8, alignment: .trailing)
                        Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1)
                    }
                    .frame(height: 12)
                    .offset(y: -6)
                    .frame(height: hour == 24 ? 10 : Self.hourHeight, alignment: .top)
                    .id(hour)
                }
            }
            .scrollTargetLayout()
            // Duplo clique num espaço vazio cria um bloco naquela hora.
            .background(
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { location in
                        let raw = Int(location.y / Self.hourHeight * 60) + start * 60
                        let minutes = min(23 * 60 + 45, max(0, raw / 15 * 15))
                        detach()
                        blocks.append(ScheduleBlock(time: String(format: "%02d:%02d", minutes / 60, minutes % 60), title: tr("Novo bloco"), duration: 60))
                    }
            )
            .overlay(alignment: .topLeading) {
              HStack(alignment: .top, spacing: 6) {
                ZStack(alignment: .topLeading) {
                    ForEach($blocks) { $block in
                        // Sem duração e sem próximo, o último bloco aparece com 1 h e sem duração escrita.
                        let open = block.duration == nil && !sorted.contains { $0.minutes > block.minutes }
                        let end = block.end(in: sorted, lastFallback: 60)
                        TimelineBlock(block: $block, height: max(28, y(end) - y(block.minutes) - 3),
                                      duration: open ? nil : end - block.minutes,
                                      onBeginEdit: detach, isNow: block.id == nowID,
                                      dragging: Binding(get: { draggingID == block.id },
                                                        set: { draggingID = $0 ? block.id : nil })) {
                            blocks.removeAll { $0.id == block.id }
                        }
                        .padding(.leading, Self.gutter)
                        .offset(y: y(block.minutes) + 1)
                        .zIndex(draggingID == block.id ? 1 : 0)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                // Eventos de hoje do Calendário, numa coluna própria (só leitura).
                if !events.isEmpty {
                    ZStack(alignment: .topLeading) {
                        ForEach(events) { event in
                            EventBlock(event: event, height: max(24, y(event.end(in: [])) - y(event.minutes) - 3))
                                .offset(y: y(event.minutes) + 1)
                        }
                    }
                    .frame(width: 168)
                    .frame(maxHeight: .infinity, alignment: .top)
                }
              }
              .overlay(alignment: .topLeading) {
                if showNow {
                    HStack(spacing: 0) {
                        Circle().fill(Color.coral).frame(width: 7, height: 7)
                        Rectangle().fill(Color.coral).frame(height: 1.5)
                    }
                    .padding(.leading, Self.gutter - 4)
                    .offset(y: y(nowMinutes) - 3.5)
                    .allowsHitTesting(false)
                }
              }
            }
            .padding(.top, 12)
            .padding(.trailing, 4)
        }
        .scrollPosition(id: $scrollHour, anchor: .top)
        .frame(height: 300)
        .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.06)))
        .onAppear {
            // Abre no bloco de agora (ou no primeiro), com uma hora de folga acima.
            let anchor = sorted.first { $0.id == nowID } ?? sorted.first
            scrollHour = max(start, (anchor?.minutes ?? 8 * 60) / 60 - 1)
        }
    }
}

private struct TimelineBlock: View {
    @Binding var block: ScheduleBlock
    let height: CGFloat
    let duration: Int?
    let onBeginEdit: () -> Void
    let isNow: Bool
    @Binding var dragging: Bool
    let onDelete: () -> Void
    @State private var hovering = false
    @State private var dragStart: Int?
    @State private var resizeStart: Int?
    @State private var edgeHover = false

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            // Hora só de leitura: rolar por cima tem que rolar a agenda, não mudar a hora.
            Text(block.time)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(dragStart != nil ? Color.aqua : .white.opacity(0.85))
                .padding(.top, 5)
                .contentTransition(.numericText())
            InlineField(placeholder: tr("Bloco"), text: $block.title,
                        font: .system(size: 13, weight: isNow ? .semibold : .medium))
            Spacer(minLength: 0)
            do {
                Text(durationText)
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.35))
                    .padding(.top, 6)
            }
            DeleteButton(visible: hovering, action: onDelete)
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .padding(.top, 1)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: height, alignment: .top)
        .background(Color.aqua.opacity(isNow ? 0.2 : dragStart != nil ? 0.16 : hovering ? 0.12 : 0.08),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 8, style: .continuous)
                .fill(Color.aqua.opacity(isNow ? 1 : 0.6))
                .frame(width: 3)
        }
        .shadow(color: .black.opacity(dragStart != nil ? 0.5 : 0), radius: 8, y: 4)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .gesture(
            // Em coordenadas globais: o bloco anda enquanto é arrastado, então as locais oscilariam.
            DragGesture(minimumDistance: 4, coordinateSpace: .global)
                .onChanged { value in
                    if dragStart == nil { onBeginEdit() }
                    let start = dragStart ?? block.minutes
                    dragStart = start
                    if !dragging { dragging = true }
                    let snap = NSEvent.modifierFlags.contains(.option) ? 5.0 : 15.0
                    let raw = Double(start) + Double(value.translation.height) / Double(DayTimeline.hourHeight) * 60
                    let minutes = min(23 * 60 + 55, max(0, Int((raw / snap).rounded() * snap)))
                    if minutes != block.minutes {
                        block.time = String(format: "%02d:%02d", minutes / 60, minutes % 60)
                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    }
                }
                .onEnded { _ in
                    dragStart = nil
                    dragging = false
                }
        )
        .overlay(alignment: .bottom) { resizeEdge }
        .animation(.snappy(duration: 0.15), value: block.minutes)
    }

    /// Borda de baixo: puxar muda a duração, de 15 em 15 min (com ⌥, de 5 em 5).
    private var resizeEdge: some View {
        Capsule()
            .fill(Color.white.opacity(edgeHover || resizeStart != nil ? 0.5 : 0))
            .frame(width: 28, height: 3)
            .frame(maxWidth: .infinity)
            .frame(height: 10)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside, !edgeHover { NSCursor.resizeUpDown.push() }
                if !inside, edgeHover { NSCursor.pop() }
                edgeHover = inside
            }
            .onDisappear { if edgeHover { NSCursor.pop(); edgeHover = false } }
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .onChanged { value in
                        if resizeStart == nil { onBeginEdit() }
                        let start = resizeStart ?? block.duration ?? duration ?? 60
                        resizeStart = start
                        if !dragging { dragging = true }
                        let snap = NSEvent.modifierFlags.contains(.option) ? 5.0 : 15.0
                        let raw = Double(start) + Double(value.translation.height) / Double(DayTimeline.hourHeight) * 60
                        let new = min(24 * 60 - block.minutes, max(Int(snap), Int((raw / snap).rounded() * snap)))
                        if new != block.duration {
                            block.duration = new
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                        }
                    }
                    .onEnded { _ in
                        resizeStart = nil
                        dragging = false
                    }
            )
            .help(tr("Puxe para mudar a duração"))
    }

    private var durationText: String {
        guard let duration else { return "" }
        if duration < 60 { return "\(duration) min" }
        return duration % 60 == 0 ? "\(duration / 60) h" : String(format: "%d h %02d", duration / 60, duration % 60)
    }
}

/// Evento do Calendário na linha do tempo: cor da agenda, só leitura; clicar abre o Calendário.
private struct EventBlock: View {
    let event: ScheduleBlock
    let height: CGFloat
    @State private var hovering = false

    var body: some View {
        let tint = event.calendar?.color ?? .white
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                Text(event.time)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.6))
                Text(event.title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
            }
            if height >= 40, let name = event.calendar?.name {
                Text(name)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
            }
        }
        .padding(.leading, 9)
        .padding(.trailing, 6)
        .padding(.top, 5)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: height, alignment: .top)
        .background(tint.opacity(hovering ? 0.3 : 0.2), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 8, style: .continuous)
                .fill(tint)
                .frame(width: 3)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { AppLink.open(CalendarSource.appURL) }
        .help(tr("\(event.title) · \(event.calendar?.name ?? "") — clique para abrir no Calendário"))
    }
}

/// Ligar a agenda às agendas do Mac e escolher quais entram.
private struct CalendarLink: View {
    @ObservedObject var calendar: CalendarSource

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            GroupHeader(title: tr("Agendas do Mac"), symbol: "calendar", tint: .coral)
            SettingsGroup {
                switch calendar.access {
                case .notDetermined:
                    SettingsRow(label: tr("Mostrar os eventos de hoje junto da rotina")) {
                        PillButton(title: tr("Conectar"), symbol: "link", tint: .aqua) { calendar.requestAccess() }
                    }
                case .denied:
                    SettingsRow(label: tr("O notchd não tem acesso ao Calendário")) {
                        PillButton(title: tr("Abrir Ajustes"), symbol: "gearshape.fill", tint: .aqua) {
                            NSWorkspace.shared.open(CalendarSource.privacyURL)
                        }
                    }
                case .granted:
                    SettingsRow(label: tr("Mostrar os eventos de hoje")) {
                        Toggle("", isOn: Binding(get: { calendar.enabled }, set: { calendar.enabled = $0 }))
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                    if calendar.enabled {
                        ForEach(calendar.calendars) { info in
                            RowDivider()
                            HStack(spacing: 9) {
                                Circle().fill(info.color).frame(width: 9, height: 9)
                                Text(info.title).font(.system(size: 13))
                                Text(info.account).font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { !calendar.hidden.contains(info.id) },
                                    set: { on in
                                        var hidden = calendar.hidden
                                        if on { hidden.remove(info.id) } else { hidden.insert(info.id) }
                                        calendar.hidden = hidden
                                    }
                                ))
                                .labelsHidden().toggleStyle(.checkbox)
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                        }
                    }
                }
            }
            Hint(text: tr("Lê o app Calendário do Mac: Google, iCloud, Outlook… Para o Google Agenda, adicione a conta em Ajustes do Sistema › Contas de Internet. Eventos de dia inteiro ficam de fora, e o notchd não muda nada nas agendas."))
                .padding(.horizontal, 4)
        }
    }
}

// MARK: - Claude, Spotify e Relógio

/// Avisos do Claude como cartões, e o jeito do bichinho escolhido por uma prévia dele.
private struct ClaudeSettings: View {
    let monitor: ClaudeMonitor
    @AppStorage(ClaudeMonitor.usageKey) private var usage = false
    @AppStorage(AppDelegate.claudeAlertsKey) private var alerts = true
    @AppStorage(Buddy.modeKey) private var buddyMode = "always"
    @State private var permissionHook = ClaudeHook.isInstalled
    @State private var hookError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                BuddyModeCard(title: tr("Sempre à mostra"), subtitle: tr("Pendurado enquanto o Claude trabalha"),
                              mood: .working, selected: buddyMode == "always") { buddyMode = "always" }
                BuddyModeCard(title: tr("Só nos avisos"), subtitle: tr("Sai do notch quando tem novidade"),
                              mood: .done, selected: buddyMode == "events") { buddyMode = "events" }
            }
            .disabled(!alerts)
            .opacity(alerts ? 1 : 0.35)
            SettingsGroup {
                toggleRow(symbol: "gauge.with.dots.needle.67percent", tint: .aqua, title: tr("Limite de uso"),
                          detail: tr("Lê o login do Claude Code no Keychain do Mac"),
                          isOn: $usage)
                RowDivider(inset: 50)
                toggleRow(symbol: "bell.fill", tint: .claudeOrange, title: tr("Avisos do Claude"),
                          detail: tr("Terminou a vez, fez uma pergunta ou está perto do limite"),
                          isOn: $alerts)
                RowDivider(inset: 50)
                toggleRow(symbol: "hand.raised.fill", tint: .sol, title: tr("Pedidos de permissão"),
                          detail: tr("Precisa de um hook do notchd no Claude Code"),
                          isOn: Binding(get: { permissionHook }, set: setPermissionHook))
                    .disabled(!alerts)
                    .opacity(alerts ? 1 : 0.4)
            }
            if let hookError {
                Text(hookError).font(.system(size: 11.5)).foregroundStyle(Color.coral).padding(.horizontal, 4)
            }
            Hint(text: alerts
                 ? tr("O hook fica em ~/.claude/settings.json: o notchd guarda uma cópia do arquivo original, e desligar tira o hook.")
                 : tr("Sem avisos e sem bichinho. O widget continua mostrando o limite."))
                .padding(.horizontal, 4)
        }
        .onChange(of: usage) { _, on in monitor.usageEnabled = on }
    }

    private func toggleRow(symbol: String, tint: Color, title: String, detail: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Badge(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
            }
            Spacer(minLength: 8)
            Toggle("", isOn: isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 52)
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
}

/// Cartão com o notch e o bichinho animado embaixo dele.
private struct BuddyModeCard: View {
    let title: String
    let subtitle: String
    let mood: Buddy.Mood
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack(alignment: .top) {
                    TimelineView(.animation(minimumInterval: 1 / 30)) { context in
                        BuddySprite(mood: mood, t: context.date.timeIntervalSinceReferenceDate)
                            .scaleEffect(1.5, anchor: .top)
                            .frame(width: BuddySprite.size.width * 1.5, height: BuddySprite.size.height * 1.5, alignment: .top)
                    }
                    .padding(.top, 8)
                    UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9, style: .continuous)
                        .fill(Color.black)
                        .frame(width: 92, height: 14)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 92, alignment: .top)
                .clipped()
                VStack(spacing: 2) {
                    Text(title).font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    Text(subtitle).font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.45))
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 10)
            }
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(selected ? 0.07 : hovering ? 0.05 : 0.035),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? Color.aqua : Color.white.opacity(0.06), lineWidth: selected ? 1.5 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// O Spotify não tem o que ajustar: mostra se está tudo certo e o atalho para resolver se não estiver.
private struct SpotifySettings: View {
    @ObservedObject var spotify: SpotifyMonitor
    let onIsland: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            status
            SettingsGroup {
                info("play.circle.fill", tr("Capa, música e controles"), tr("Tocar, pausar e pular direto da ilha"))
                RowDivider(inset: 50)
                info("waveform", tr("Música nova na ilha fechada"), tr("A capa e um equalizador aparecem ao lado do notch por alguns segundos"))
                RowDivider(inset: 50)
                info("macwindow", tr("Só o app do Mac"), tr("O player do navegador não aparece"))
            }
        }
    }

    private var status: some View {
        let (symbol, tint, title, detail, button): (String, Color, String, String, (String, () -> Void)?) = {
            if !SpotifyMonitor.isInstalled {
                return ("xmark.circle.fill", .coral, tr("Spotify não instalado"), tr("O widget usa o app do Spotify para Mac."), nil)
            }
            if !onIsland {
                return ("info.circle.fill", .white.opacity(0.6), tr("Fora da ilha"), tr("O notchd só consulta o Spotify com o widget na ilha."), nil)
            }
            switch spotify.status {
            case .denied:
                return ("lock.fill", .coral, tr("Sem permissão"), tr("Permita que o notchd controle o Spotify em Automação."),
                        (tr("Abrir Ajustes"), spotify.openAutomationSettings))
            case .closed:
                return ("moon.fill", .white.opacity(0.6), tr("Spotify fechado"), tr("Abra o Spotify e a música aparece na ilha."),
                        (tr("Abrir Spotify"), spotify.openApp))
            case .idle:
                return ("pause.circle.fill", .white.opacity(0.6), tr("Nada tocando"), tr("Dê o play no Spotify."), (tr("Abrir Spotify"), spotify.openApp))
            case .loaded:
                let track = spotify.track
                return ("checkmark.circle.fill", .spotifyGreen, track?.name ?? tr("Tocando"), track.map { tr("\($0.artist) · tudo certo") } ?? tr("Tudo certo"), nil)
            }
        }()
        return HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                Text(detail).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.5)).lineLimit(2)
            }
            Spacer(minLength: 8)
            if let button {
                PillButton(title: button.0, symbol: "arrow.up.forward", tint: .aqua, action: button.1)
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(tint.opacity(0.25)))
    }
}

/// Linha informativa com ícone, título e detalhe.
private func info(_ symbol: String, _ title: String, _ detail: String) -> some View {
    HStack(spacing: 10) {
        Badge(symbol: symbol)
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: 13, weight: .medium))
            Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
        }
        Spacer(minLength: 0)
    }
    .padding(.horizontal, 12)
    .frame(minHeight: 50)
}

/// O Relógio não tem ajustes próprios: explica de onde vem a barra do dia e leva até a Agenda.
private struct ClockSettings: View {
    let openAgenda: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsGroup {
                info("clock.fill", tr("Hora em tempo real"), tr("Horas e minutos, no formato de 24 h"))
                RowDivider(inset: 50)
                HStack(spacing: 0) {
                    info("chart.bar.fill", tr("Quanto do dia já passou"), tr("Conta do primeiro bloco da agenda até a meia-noite"))
                    PillButton(title: tr("Agenda"), symbol: "arrow.right", tint: .aqua, action: openAgenda)
                        .padding(.trailing, 12)
                }
                RowDivider(inset: 50)
                info("text.alignleft", tr("Bloco de agora"), tr("O título do bloco em andamento, ou Livre entre os blocos"))
            }
            HStack(spacing: 8) {
                PillButton(title: tr("Abrir Relógio"), symbol: "arrow.up.forward", tint: .aqua) { AppLink.open(AppLink.clockApp) }
                Spacer()
            }
        }
    }
}

// MARK: - Geral

/// Só o que vale para o app todo. O que é de um widget fica nos ajustes dele, com um atalho aqui.
private struct GeneralSettings: View {
    @ObservedObject var store: RoutineStore
    let open: (EditorFocus?) -> Void
    @AppStorage(NotchGeometry.sideLabelsKey) private var sideLabels = false
    @AppStorage(L10n.overrideKey) private var language = ""
    @AppStorage(AppDelegate.claudeAlertsKey) private var claudeAlerts = true
    @AppStorage(Buddy.modeKey) private var buddyMode = "always"
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 7) {
                GroupHeader(title: tr("Ilha fechada"), symbol: "capsule.fill", tint: .aqua)
                HStack(spacing: 10) {
                    ClosedIslandCard(title: tr("Só o notch"), selected: !sideLabels, store: store, labels: false) { sideLabels = false }
                    ClosedIslandCard(title: tr("Resumo ao lado"), selected: sideLabels, store: store, labels: true) { sideLabels = true }
                }
                Hint(text: tr("O resumo mostra os hábitos do dia à esquerda e a contagem do Rumo a… à direita. Pomodoro rodando e música nova aparecem nos dois modos."))
                    .padding(.horizontal, 4)
            }
            VStack(alignment: .leading, spacing: 7) {
                GroupHeader(title: tr("App"), symbol: "macwindow", tint: .white.opacity(0.6))
                SettingsGroup {
                    SettingsRow(label: tr("Abrir ao iniciar o Mac")) {
                        Toggle("", isOn: Binding(get: { openAtLogin }, set: setOpenAtLogin))
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                    RowDivider()
                    SettingsRow(label: tr("Idioma")) {
                        // Trocou e ainda não reabriu: oferece reabrir já.
                        if L10n.resolve() != L10n.language {
                            Button(tr("Reabrir agora")) { AppDelegate.relaunch() }
                                .buttonStyle(.plain)
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(Color.aqua)
                        }
                        Picker("", selection: $language) {
                            Text(tr("Automático")).tag("")
                            // Cada idioma no próprio idioma, para ser achado por quem não lê o atual.
                            Text(verbatim: "Português").tag("pt-BR")
                            Text(verbatim: "English").tag("en")
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    RowDivider()
                    SettingsRow(label: tr("Arquivo de dados")) {
                        Button(tr("Mostrar no Finder")) { NSWorkspace.shared.activateFileViewerSelecting([RoutineStore.fileURL]) }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.aqua)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 7) {
                GroupHeader(title: tr("Nos ajustes de cada widget"), symbol: "square.grid.2x2.fill", tint: .white.opacity(0.6))
                SettingsGroup {
                    shortcut(.today, tr("Evento e período"), datesSummary)
                    RowDivider(inset: 50)
                    shortcut(.agenda, tr("Agenda e Calendário"), agendaSummary)
                    RowDivider(inset: 50)
                    shortcut(.habits, tr("Hábitos"), tr("\(store.data.weekdayHabits.count) nos dias úteis · \(store.data.weekendHabits.count) no fim de semana"))
                    RowDivider(inset: 50)
                    shortcut(.claude, tr("Avisos do Claude"), !claudeAlerts ? tr("Desligados")
                             : buddyMode == "always" ? tr("Ligados · bichinho sempre à mostra") : tr("Ligados · bichinho só nos avisos"))
                }
            }
        }
    }

    private var datesSummary: String {
        let days = store.daysToExam
        let event = store.data.examLabel.isEmpty ? tr("Evento") : store.data.examLabel
        let first = days > 0 ? tr("\(event) em \(plural(days, "dia", "dias"))") : days == 0 ? tr("\(event) é hoje") : tr("\(event) já passou")
        return "\(first) · \(store.data.periodName)"
    }

    private var agendaSummary: String {
        let blocks = store.data.weekdaySchedule.count + store.data.weekendSchedule.count
        let calendar = store.calendar.access == .granted && store.calendar.enabled ? tr("Calendário ligado") : tr("Calendário desligado")
        return tr("\(plural(blocks, "bloco", "blocos")) na rotina · \(calendar)")
    }

    private func shortcut(_ kind: WidgetKind, _ title: String, _ detail: String) -> some View {
        Button { open(.kind(kind)) } label: {
            HStack(spacing: 10) {
                Badge(symbol: kind.icon, tint: kind.iconTint ?? .aqua)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .medium))
                    Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(0.3))
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func setOpenAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("notchd: não consegui alterar o item de login: \(error)")
        }
        openAtLogin = SMAppService.mainApp.status == .enabled
    }
}

/// Desenho da ilha fechada, com ou sem o resumo dos lados, para escolher clicando.
private struct ClosedIslandCard: View {
    let title: String
    let selected: Bool
    @ObservedObject var store: RoutineStore
    let labels: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                ZStack(alignment: .top) {
                    LinearGradient(colors: [Color(white: 0.2), Color(white: 0.14)], startPoint: .top, endPoint: .bottom)
                    HStack(spacing: 0) {
                        if labels {
                            HStack(spacing: 4) {
                                ProgressRing(fraction: store.habitFraction, complete: store.isDayComplete)
                                    .frame(width: 9, height: 9)
                                Text("\(store.doneCount)/\(store.todayHabits.count)")
                            }
                            .frame(width: 58)
                        }
                        Color.clear.frame(width: 78)
                        if labels {
                            HStack(spacing: 3) {
                                Text(store.countdownLabel.prefix).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                                Text(store.countdownLabel.value).foregroundStyle(Color.coral)
                            }
                            .frame(width: 58)
                        }
                    }
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .frame(height: 22)
                    .background(UnevenRoundedRectangle(bottomLeadingRadius: 11, bottomTrailingRadius: 11, style: .continuous).fill(Color.black))
                }
                .frame(height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(title).font(.system(size: 12.5, weight: .semibold, design: .rounded))
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(selected ? 0.07 : hovering ? 0.05 : 0.035),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? Color.aqua : Color.white.opacity(0.06), lineWidth: selected ? 1.5 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - Datas e avisos

/// Hoje, o evento e o período numa régua só: a bandeira e as pontas do período andam arrastando, de dia em dia.
private struct DateRuler: View {
    @Binding var data: AppData
    /// Durante um arrasto a escala fica parada; ao soltar ela se ajusta de novo.
    @State private var frozen: ClosedRange<Int>?
    @State private var dragStart: Int?
    @State private var dragging: Handle?

    enum Handle { case exam, start, end }

    private let today = Day.calendar.startOfDay(for: Date())

    private func offset(_ key: String) -> Int? { Day.date(key).map { Day.days(from: today, to: $0) } }
    private func key(_ offset: Int) -> String { Day.key(Day.calendar.date(byAdding: .day, value: offset, to: today) ?? today) }
    private func date(_ offset: Int) -> Date { Day.calendar.date(byAdding: .day, value: offset, to: today) ?? today }

    private var fitted: ClosedRange<Int> {
        let values = [0] + [data.examDate, data.vacationStart, data.vacationEnd].compactMap(offset)
        let lo = values.min() ?? 0, hi = values.max() ?? 0
        let pad = max(7, (hi - lo) / 8)
        return (lo - pad)...(hi + pad)
    }

    private static let month: DateFormatter = {
        let f = DateFormatter()
        f.locale = L10n.locale
        f.dateFormat = "MMM"
        return f
    }()

    private static let short: DateFormatter = {
        let f = DateFormatter()
        f.locale = L10n.locale
        f.setLocalizedDateFormatFromTemplate("dMMM")
        return f
    }()

    var body: some View {
        GeometryReader { geo in
            let range = frozen ?? fitted
            let width = geo.size.width
            let span = CGFloat(max(1, range.upperBound - range.lowerBound))
            let x = { (d: Int) -> CGFloat in CGFloat(d - range.lowerBound) / span * width }
            let exam = offset(data.examDate) ?? 30
            let start = offset(data.vacationStart) ?? 0
            let end = offset(data.vacationEnd) ?? 60
            ZStack(alignment: .topLeading) {
                monthTicks(range: range, x: x)
                // Período
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.sol.opacity(0.25))
                    .frame(width: max(2, x(end) - x(start)), height: 10)
                    .offset(x: x(start), y: 66)
                Text(data.periodName)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.sol.opacity(0.85))
                    .lineLimit(1)
                    .fixedSize()
                    .offset(x: x(start) + 2, y: 80)
                handle(.start, at: x(start), value: start, span: span, width: width)
                handle(.end, at: x(end), value: end, span: span, width: width)
                // Hoje
                Rectangle().fill(Color.aqua).frame(width: 1.5, height: 62).offset(x: x(0) - 0.75, y: 34)
                Text(tr("hoje"))
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.aqua)
                    .fixedSize()
                    .offset(x: x(0) - 12, y: 98)
                // Evento
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Image(systemName: "flag.fill").font(.system(size: 10, weight: .bold))
                        Text(data.examLabel.isEmpty ? tr("Evento") : data.examLabel)
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        if dragging == .exam {
                            Text(Self.short.string(from: date(exam)))
                                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                .foregroundStyle(.white.opacity(0.7))
                        }
                    }
                    .lineLimit(1)
                    .fixedSize()
                    Rectangle().frame(width: 1.5, height: 70).padding(.leading, 3)
                }
                .foregroundStyle(Color.coral)
                .contentShape(Rectangle())
                .offset(x: x(exam) - 3.75, y: 8)
                .gesture(drag(.exam, value: exam, span: span, width: width))
                .help(tr("Arraste para mudar a data do evento"))
            }
        }
        .frame(height: 132)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.06)))
        .animation(.spring(duration: 0.35, bounce: 0.1), value: frozen == nil ? fitted : nil)
    }

    private func handle(_ kind: Handle, at x: CGFloat, value: Int, span: CGFloat, width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(Color.sol)
            .frame(width: 10, height: 22)
            .overlay {
                if dragging == kind {
                    Text(Self.short.string(from: date(value)))
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .fixedSize()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(white: 0.2), in: Capsule())
                        .offset(y: -22)
                }
            }
            .frame(width: 22, height: 30)
            .contentShape(Rectangle())
            .offset(x: x - 11, y: 56)
            .gesture(drag(kind, value: value, span: span, width: width))
            .help(kind == .start ? tr("Início do período") : tr("Fim do período"))
    }

    private func drag(_ kind: Handle, value: Int, span: CGFloat, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { g in
                if frozen == nil { frozen = fitted }
                let origin = dragStart ?? value
                dragStart = origin
                dragging = kind
                var new = origin + Int((g.translation.width / width * span).rounded())
                switch kind {
                case .exam:
                    if new != value { data.examDate = key(new) } else { return }
                case .start:
                    new = min(new, offset(data.vacationEnd) ?? new)
                    if new != value { data.vacationStart = key(new) } else { return }
                case .end:
                    new = max(new, offset(data.vacationStart) ?? new)
                    if new != value { data.vacationEnd = key(new) } else { return }
                }
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            .onEnded { _ in
                dragStart = nil
                dragging = nil
                frozen = nil
            }
    }

    /// Traço e nome no começo de cada mês (pulando meses se a régua for longa).
    private func monthTicks(range: ClosedRange<Int>, x: @escaping (Int) -> CGFloat) -> some View {
        let cal = Day.calendar
        var marks: [(offset: Int, label: String)] = []
        let first = date(range.lowerBound)
        var month = cal.date(from: cal.dateComponents([.year, .month], from: first)) ?? first
        let every = max(1, Int((Double(range.upperBound - range.lowerBound) / 30 / 7).rounded(.up)))
        var i = 0
        while true {
            let off = Day.days(from: today, to: month)
            if off > range.upperBound { break }
            if off >= range.lowerBound, i % every == 0 { marks.append((off, Self.month.string(from: month).replacingOccurrences(of: ".", with: ""))) }
            month = cal.date(byAdding: .month, value: 1, to: month) ?? month.addingTimeInterval(86400 * 31)
            i += 1
        }
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1).offset(y: 112)
            ForEach(marks, id: \.offset) { mark in
                Rectangle().fill(Color.white.opacity(0.15)).frame(width: 1, height: 6).offset(x: x(mark.offset), y: 109)
                Text(mark.label)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.35))
                    .fixedSize()
                    .offset(x: x(mark.offset) + 3, y: 116)
            }
        }
        .allowsHitTesting(false)
    }
}


enum DatesPart: CaseIterable { case vacation, exam }

private struct DatesEditor: View {
    @Binding var data: AppData
    var parts: Set<DatesPart> = Set(DatesPart.allCases)

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if parts.contains(.exam) && parts.contains(.vacation) {
                DateRuler(data: $data)
            }
            if parts.contains(.exam) {
                group(tr("Evento"), symbol: "flag.fill", tint: .coral, footer: examSummary) {
                    SettingsRow(label: tr("Nome")) {
                        InlineField(placeholder: tr("Prova, viagem, show…"), text: $data.examLabel, alignment: .trailing)
                            .frame(width: 180)
                    }
                    RowDivider()
                    SettingsRow(label: tr("Data")) { DateField(key: $data.examDate) }
                }
            }
            if parts.contains(.vacation) {
                group(tr("Período"), symbol: "sun.max.fill", tint: .sol, footer: vacationSummary) {
                    SettingsRow(label: tr("Nome")) {
                        InlineField(placeholder: tr("Férias"), text: Binding(
                            get: { data.periodLabel ?? "" },
                            set: { data.periodLabel = $0.isEmpty ? nil : $0 }
                        ), alignment: .trailing)
                        .frame(width: 180)
                    }
                    RowDivider()
                    SettingsRow(label: tr("Início")) { DateField(key: $data.vacationStart) }
                    RowDivider()
                    SettingsRow(label: tr("Fim")) { DateField(key: $data.vacationEnd) }
                }
            }
        }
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
        guard total > 0 else { return tr("O fim está antes do início.") }
        let today = Date()
        let toStart = Day.days(from: today, to: start)
        let status: String
        if toStart > 0 { status = toStart == 1 ? tr("começa amanhã") : tr("começa em \(toStart) dias") }
        else if Day.days(from: today, to: end) >= 0 { status = tr("hoje é o dia \(1 - toStart) de \(total)") }
        else { status = tr("já acabou") }
        return "\(data.periodName): \(plural(total, "dia", "dias")) · \(status)"
    }

    private var examSummary: String? {
        guard let exam = Day.date(data.examDate) else { return nil }
        let days = Day.days(from: Date(), to: exam)
        let name = data.examLabel.isEmpty ? tr("O evento") : data.examLabel
        if days > 0 { return tr("\(name) em \(Day.dayMonth(exam)) · faltam \(plural(days, "dia", "dias"))") }
        if days == 0 { return tr("\(name) é hoje. Boa sorte!") }
        return tr("\(name) foi há \(plural(-days, "dia", "dias")). Desde então, os hábitos usam o nome de depois do evento.")
    }
}
