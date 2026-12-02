import AppKit
import SwiftUI

// MARK: - Raiz

struct IslandView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var store: RoutineStore
    @ObservedObject var buddy: Buddy
    @ObservedObject private var updates = UpdateChecker.shared

    init(model: IslandModel, store: RoutineStore) {
        self.model = model
        self.store = store
        self.buddy = model.buddy
    }

    var body: some View {
        IslandBody(state: model.state, geometry: model.geometry, store: store, buddy: buddy.mood,
                   update: updates.available,
                   onEdit: { model.onEdit?() }, onDragChange: { model.holdOpen = $0 },
                   onRemove: { config in
                       // Arrastou o widget para fora da ilha: sai do layout (e do dados.json).
                       var data = store.data
                       data.widgets = data.layout.filter { $0.id != config.id }
                       store.replace(data)
                   },
                   onReplace: { config, kind in
                       // Soltou numa pílula: o novo widget fica na mesma posição.
                       var data = store.data
                       data.widgets = data.layout.map { $0.id == config.id ? WidgetConfig(kind) : $0 }
                       store.replace(data)
                   },
                   onAdd: { kind in
                       // Escolheu no "+" da ilha: o novo widget entra no fim da fileira.
                       var data = store.data
                       guard data.layout.count < WidgetLayout.maxCount else { return }
                       data.widgets = data.layout + [WidgetConfig(kind)]
                       store.replace(data)
                   })
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// A ilha em um estado específico.
///
/// Para a animação ficar fluida, o conteúdo fechado e o expandido ficam sempre montados,
/// cada um no seu tamanho final: abrir e fechar só muda o recorte preto e a opacidade.
/// Nada é criado nem recalculado no meio do movimento.
struct IslandBody: View {
    let state: IslandState
    let geometry: NotchGeometry
    @ObservedObject var store: RoutineStore
    /// Bichinho do Claude pendurado embaixo da ilha (não muda o tamanho dela).
    var buddy: Buddy.Mood? = nil
    /// Versão nova publicada: enquanto houver, a ilha aberta mostra uma pílula que leva até ela.
    var update: UpdateChecker.Update? = nil
    var onEdit: () -> Void = {}
    var onDragChange: (Bool) -> Void = { _ in }
    /// Só no editor (prévia): escala da prévia, tirar arrastando para baixo e sem recorte,
    /// para o cartão arrastado poder sair da ilha.
    var dragScale: CGFloat = 1
    var onRemove: ((WidgetConfig) -> Void)?
    var onReplace: ((WidgetConfig, WidgetKind) -> Void)?
    var onSelect: ((WidgetConfig) -> Void)?
    var selectedID: String?
    /// Só na ilha de verdade: pôr um widget novo pelo "+" ao lado do botão de editar.
    var onAdd: ((WidgetKind) -> Void)?
    /// Só no snapshot: já desenha com a escolha do "+" aberta.
    var pickerOpen = false
    var clips = true
    /// Um cartão está sendo arrastado: a ilha deixa de recortar para ele poder sair dela.
    @State private var dragging = false
    /// O "+" foi clicado: as pílulas com os widgets que faltam cobrem a fileira.
    @State private var adding = false

    /// Tipos que ainda cabem na ilha; vazio com a ilha cheia (aí o "+" some).
    private var addKinds: [WidgetKind] {
        let layout = store.data.layout
        guard onAdd != nil, layout.count < WidgetLayout.maxCount else { return [] }
        let present = Set(layout.map(\.type))
        return WidgetKind.allCases.filter { $0.allowsMany || !present.contains($0) }
    }

    var body: some View {
        let target = geometry.size(for: state)
        let opening = state != .closed
        let isAlert: Bool = { if case .alert = state { return true }; return false }()
        // Largura e altura têm molas próprias, como na Dynamic Island: ao abrir a ilha alarga
        // primeiro e a altura chega depois, com um leve quique; ao fechar a altura recolhe
        // antes e a largura se guarda no notch por último.
        // O aviso discreto entra macio e sem quique.
        let widthSpring: Animation = isAlert ? IslandModel.alertSpring
            : opening ? .spring(duration: 0.38, bounce: 0.12) : .spring(duration: 0.44, bounce: 0)
        let heightSpring: Animation = isAlert ? IslandModel.alertSpring
            : opening ? .spring(duration: 0.52, bounce: 0.24) : .spring(duration: 0.32, bounce: 0)

        Animated(value: target.width) { width in
            Animated(value: target.height) { height in
                island(width: max(0, width), height: max(0, height))
            }
            .animation(heightSpring, value: state)
        }
        .animation(widthSpring, value: state)
        .padding(.top, geometry.topInset)
    }

    /// A ilha num instante da animação: `width` e `height` já chegam interpolados quadro a quadro.
    private func island(width: CGFloat, height: CGFloat) -> some View {
        let flare = geometry.flare(for: state)
        let radius = geometry.bottomRadius(for: state)
        let isOpen = state != .closed
        let isExpanded = state == .expanded
        let closedSize = geometry.size(for: .closed)
        let expandedSize = geometry.size(for: .expanded)
        // 0 fechado → 1 aberto, seguindo a altura real (passa um pouco de 1 no quique).
        let openness = (height - closedSize.height) / max(1, expandedSize.height - closedSize.height)
        // O conteúdo cresce junto com a ilha, preso ao notch, em vez de só aparecer por cima.
        let contentScale = 0.8 + 0.2 * min(max(openness, 0), 1.08)

        let alert: IslandAlert? = { if case .alert(let a) = state { return a }; return nil }()
        let showsPicker = (adding || pickerOpen) && !addKinds.isEmpty

        return ZStack(alignment: .top) {
            // Atrás da ilha: o bichinho sai de dentro dela, como de um esconderijo.
            // Pendurado perto do canto direito do notch, com os pés escondidos atrás da borda.
            BuddyView(mood: isExpanded || alert != nil ? nil : buddy)
                .offset(x: width / 2 - 14, y: height - 2)

            background
                .frame(width: width + 2 * flare, height: height)
                .shadow(color: .black.opacity(isExpanded ? 0.5 : 0), radius: 20, y: 10)

            ZStack(alignment: .top) {
                ClosedContent(geometry: geometry, store: store, timer: store.pomodoro, spotify: store.spotify)
                    .frame(width: closedSize.width, height: closedSize.height)
                    .opacity(isOpen || !geometry.showsClosedContent ? 0 : 1)
                    .animation(isOpen ? .easeOut(duration: 0.1) : .easeOut(duration: 0.22).delay(0.2), value: isOpen)

                if case .alert(let alert) = state {
                    let alertSize = geometry.size(for: state)
                    AlertContent(alert: alert, geometry: geometry)
                        .frame(width: alertSize.width, height: alertSize.height)
                        .id(alert.id)
                        .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.15)),
                                                removal: .opacity.animation(.easeOut(duration: 0.12))))
                }

                ExpandedContent(store: store, visible: isExpanded, width: expandedSize.width,
                                onDragChange: { dragging = $0; onDragChange($0) },
                                dragScale: dragScale, onRemove: onRemove, onReplace: onReplace,
                                onSelect: onSelect, selectedID: selectedID)
                    .padding(.top, geometry.contentTop)
                    .frame(width: expandedSize.width, height: expandedSize.height, alignment: .top)
                    .opacity(showsPicker ? 0.18 : 1)
                    .blur(radius: showsPicker ? 6 : 0)
                    .overlay {
                        if showsPicker {
                            AddPicker(kinds: addKinds, onPick: { kind in
                                withAnimation(.spring(duration: 0.4, bounce: 0.25)) {
                                    adding = false
                                    onAdd?(kind)
                                }
                            }, onCancel: { withAnimation(.easeOut(duration: 0.15)) { adding = false } })
                            .padding(.top, geometry.contentTop)
                            .transition(.asymmetric(
                                insertion: .scale(scale: 0.9).combined(with: .opacity)
                                    .animation(.spring(duration: 0.35, bounce: 0.3)),
                                removal: .opacity.animation(.easeOut(duration: 0.12))))
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        // Na faixa ao lado do notch, que fica livre com a ilha aberta.
                        HStack(spacing: 6) {
                            if !addKinds.isEmpty {
                                AddButton(open: showsPicker) {
                                    withAnimation(.spring(duration: 0.3, bounce: 0.3)) { adding.toggle() }
                                }
                                .transition(.scale(scale: 0.5).combined(with: .opacity))
                            }
                            EditButton(action: onEdit)
                        }
                        .frame(height: geometry.contentTop)
                        .padding(.trailing, 16)
                        .rise(isExpanded, 0)
                    }
                    .overlay(alignment: .topLeading) {
                        // Do outro lado do notch, para não disputar espaço com os botões.
                        if let update {
                            UpdateButton(version: update.version) { NSWorkspace.shared.open(update.url) }
                                .frame(height: geometry.contentTop)
                                .padding(.leading, 16)
                                .rise(isExpanded, 0)
                        }
                    }
                    .scaleEffect(contentScale, anchor: .top)
                    .allowsHitTesting(isExpanded)
                    .onChange(of: isExpanded) { _, open in
                        // A ilha fechou: da próxima vez ela abre nos widgets, não na escolha.
                        if !open { adding = false }
                    }
            }
            .frame(width: width, height: height, alignment: .top)
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius, style: .continuous)
                .inset(by: clips && !dragging ? 0 : -400))

            if let alert, alert.mascot == .confetti {
                ConfettiBurst(width: width)
                    .offset(y: height - 6)
                    .id(alert.id)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private var background: some View {
        if geometry.hasNotch {
            NotchShape(flare: geometry.flare(for: state), bottomRadius: geometry.bottomRadius(for: state))
                .fill(Color.black)
        } else {
            let top = geometry.topRadius(for: state)
            let bottom = geometry.bottomRadius(for: state)
            UnevenRoundedRectangle(
                topLeadingRadius: top, bottomLeadingRadius: bottom,
                bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous
            )
            .fill(Color.black)
        }
    }
}

/// Interpola um número com a animação em vigor e entrega o valor de cada quadro ao conteúdo.
/// É o que permite dar uma mola para a largura e outra para a altura.
private struct Animated<Content: View>: View, Animatable {
    var value: CGFloat
    @ViewBuilder let content: (CGFloat) -> Content

    var animatableData: CGFloat {
        get { value }
        set { value = newValue }
    }

    var body: some View { content(value) }
}

// MARK: - Forma do notch

/// Retângulo colado no topo, com cantos de baixo arredondados e duas curvas côncavas
/// em cima que "derretem" a ilha na borda da tela, como o notch de verdade.
struct NotchShape: Shape {
    var flare: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(flare, bottomRadius) }
        set { flare = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let f = max(0, min(flare, rect.width / 4, rect.height / 2))
        let r = max(0, min(bottomRadius, (rect.width - 2 * f) / 2, rect.height - f))
        let left = rect.minX + f, right = rect.maxX - f

        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: left, y: rect.minY + f), control: CGPoint(x: left, y: rect.minY))
        p.addArc(tangent1End: CGPoint(x: left, y: rect.maxY), tangent2End: CGPoint(x: left + r, y: rect.maxY), radius: r)
        p.addArc(tangent1End: CGPoint(x: right, y: rect.maxY), tangent2End: CGPoint(x: right, y: rect.maxY - r), radius: r)
        p.addLine(to: CGPoint(x: right, y: rect.minY + f))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: right, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Entrada do conteúdo

/// Cada linha do painel aparece em cascata: some rápido ao fechar e, ao abrir,
/// entra um pouco depois da linha de cima. O crescimento vem da escala do painel inteiro.
private struct Rise: ViewModifier {
    let visible: Bool
    let index: Int

    func body(content: Content) -> some View {
        content
            .opacity(visible ? 1 : 0)
            .blur(radius: visible ? 0 : 5)
            .offset(y: visible ? 0 : -8)
            .animation(
                visible
                    ? .spring(duration: 0.42, bounce: 0.1).delay(0.07 + 0.04 * Double(index))
                    : .easeOut(duration: 0.11),
                value: visible
            )
    }
}

private extension View {
    func rise(_ visible: Bool, _ index: Int) -> some View { modifier(Rise(visible: visible, index: index)) }
}

private struct RevealModifier: ViewModifier {
    let hidden: Bool
    func body(content: Content) -> some View {
        content
            .opacity(hidden ? 0 : 1)
            .blur(radius: hidden ? 8 : 0)
            .scaleEffect(hidden ? 0.94 : 1, anchor: .top)
    }
}

private extension AnyTransition {
    static var reveal: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: RevealModifier(hidden: true), identity: RevealModifier(hidden: false))
                .animation(.spring(duration: 0.45, bounce: 0.2).delay(0.08)),
            removal: .modifier(active: RevealModifier(hidden: true), identity: RevealModifier(hidden: false))
                .animation(.easeOut(duration: 0.12))
        )
    }
}

// MARK: - Fechado

struct ClosedContent: View {
    let geometry: NotchGeometry
    @ObservedObject var store: RoutineStore
    @ObservedObject var timer: PomodoroTimer
    @ObservedObject var spotify: SpotifyMonitor

    var body: some View {
        // Com um pomodoro em andamento, o tempo toma o lugar do resumo; com música, a capa.
        if timer.isActive {
            PomodoroClosedContent(timer: timer, sideWidth: sideWidth)
        } else if spotify.showsInIsland {
            SpotifyClosedContent(spotify: spotify, sideWidth: sideWidth)
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
        } else {
            summary
        }
    }

    @ViewBuilder
    private var summary: some View {
        let label = store.countdownLabel
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                ProgressRing(fraction: store.habitFraction, complete: store.isDayComplete)
                    .frame(width: 11, height: 11)
                Text("\(store.doneCount)/\(store.todayHabits.count)")
                    .foregroundStyle(store.isDayComplete ? Color.sol : .white)
                    .contentTransition(.numericText())
            }
            .frame(width: sideWidth)

            Spacer(minLength: 0)

            HStack(spacing: 4) {
                Text(label.prefix).foregroundStyle(.white.opacity(0.6))
                Text(label.value).foregroundStyle(Color.coral)
            }
            .frame(width: sideWidth)
        }
        .font(.system(size: 12, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxHeight: .infinity)
    }

    private var sideWidth: CGFloat {
        geometry.hasNotch ? NotchGeometry.sideWidth : geometry.size(for: .closed).width / 2
    }
}

struct ProgressRing: View {
    let fraction: Double
    let complete: Bool

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.18), lineWidth: 2)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(complete ? Color.sol : Color.aqua, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .animation(.spring(duration: 0.5, bounce: 0.2), value: fraction)
    }
}

// MARK: - Aviso

struct AlertContent: View {
    let alert: IslandAlert
    let geometry: NotchGeometry
    @State private var bounces = 0

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: alert.icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(alert.tint)
                .symbolEffect(.bounce, value: bounces)
                .frame(width: geometry.hasNotch ? NotchGeometry.alertSideWidth : nil)

            if geometry.hasNotch {
                // A câmera fica no meio; o texto vai para o lado direito.
                Spacer(minLength: geometry.notchWidth)
            } else {
                Spacer().frame(width: 8)
            }

            Text(alert.title)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1)
                .truncationMode(.tail)
                .minimumScaleFactor(0.85)
                .padding(.trailing, 10)
                .frame(width: geometry.hasNotch ? NotchGeometry.alertSideWidth : nil, alignment: .center)
        }
        .padding(.horizontal, geometry.hasNotch ? 0 : 14)
        .help(alert.subtitle)
        .task {
            // O ícone pula duas vezes ao chegar, para o olho achar o aviso.
            for delay in [0.35, 0.5] {
                try? await Task.sleep(for: .seconds(delay))
                bounces += 1
            }
        }
    }
}

// MARK: - Expandido (widgets)

/// Os widgets escolhidos, lado a lado, cada um num cartão.
/// Arrastar um cartão para o lado troca a ordem ali mesmo, e a nova ordem fica salva.
struct ExpandedContent: View {
    @ObservedObject var store: RoutineStore
    var visible = true
    var width: CGFloat = 600
    /// Avisa quando um arrasto começa e termina, para a ilha não fechar no meio.
    var onDragChange: (Bool) -> Void = { _ in }
    /// Só no editor: a prévia é reduzida, então o arrasto é convertido para a escala dela.
    var dragScale: CGFloat = 1
    /// Arrastar um cartão para baixo e soltar tira o widget da ilha (na ilha e na prévia do editor).
    var onRemove: ((WidgetConfig) -> Void)?
    /// Soltar o cartão numa das pílulas que aparecem embaixo troca o widget por aquele tipo.
    var onReplace: ((WidgetConfig, WidgetKind) -> Void)?
    /// Só no editor: clicar num cartão seleciona ele para mostrar os ajustes.
    var onSelect: ((WidgetConfig) -> Void)?
    var selectedID: String?

    @State private var hoverID: String?
    @State private var dragY: CGFloat = 0
    /// Pílula sob o cursor enquanto o cartão está fora da ilha.
    @State private var hoverKind: WidgetKind?
    @State private var pillFrames: [WidgetKind: CGRect] = [:]
    static let removeDistance: CGFloat = 70
    private var removing: Bool { onRemove != nil && dragY > Self.removeDistance }

    /// Ordem provisória enquanto o arrasto acontece; `nil` fora dele.
    @State private var liveOrder: [WidgetConfig]?
    @State private var draggingID: String?
    /// Posição x do cartão arrastado dentro da fileira, e onde ele estava ao começar.
    @State private var dragX: CGFloat = 0
    @State private var dragStartX: CGFloat = 0

    private var shown: [WidgetConfig] {
        liveOrder ?? Array(store.data.layout.prefix(WidgetLayout.maxCount))
    }

    /// Tipos que podem entrar no lugar do cartão arrastado (os que ainda não estão na ilha).
    private var swapKinds: [WidgetKind] {
        let present = Set(shown.map(\.type))
        return WidgetKind.allCases.filter { $0.allowsMany || !present.contains($0) }
    }

    var body: some View {
        let widgets = shown
        let scale = WidgetLayout.scale(for: widgets, islandWidth: width)
        HStack(spacing: WidgetLayout.spacing) {
            if widgets.isEmpty {
                Text(tr("Nenhum widget. Use o + acima para escolher."))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .rise(visible, 0)
            }
            ForEach(Array(widgets.enumerated()), id: \.element.id) { index, config in
                let isDragging = draggingID == config.id
                WidgetView(config: config, store: store)
                    .frame(width: WidgetLayout.preferredWidth(config.type) * scale)
                    .overlay {
                        if onSelect != nil {
                            SelectLayer(selected: selectedID == config.id,
                                        hovering: hoverID == config.id && draggingID == nil)
                                .onHover { inside in
                                    withAnimation(.easeOut(duration: 0.15)) {
                                        if inside { hoverID = config.id } else if hoverID == config.id { hoverID = nil }
                                    }
                                }
                                .onTapGesture { onSelect?(config) }
                        }
                    }
                    .scaleEffect(isDragging ? 1.04 : 1)
                    .shadow(color: .black.opacity(isDragging ? 0.7 : 0), radius: 14, y: 8)
                    .overlay {
                        if isDragging && removing {
                            let tint: Color = hoverKind == nil ? .coral : .aqua
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(tint.opacity(0.3))
                                .overlay(
                                    Image(systemName: hoverKind == nil ? "trash.fill" : "arrow.triangle.2.circlepath")
                                        .font(.system(size: 30, weight: .semibold))
                                        .foregroundStyle(tint)
                                        .contentTransition(.symbolEffect(.replace))
                                )
                                .transition(.opacity)
                        }
                    }
                    // Fora da ilha o cartão encolhe, para não cobrir as pílulas.
                    .scaleEffect(isDragging && removing ? 0.5 : 1)
                    .opacity(isDragging && removing ? 0.85 : 1)
                    .offset(x: isDragging ? dragX - slotX(index, in: widgets, scale: scale) : 0,
                            y: isDragging ? dragY : 0)
                    .zIndex(isDragging ? 1 : 0)
                    // Prioridade sobre os botões de dentro: clique simples ainda marca o hábito,
                    // mas mover 8 pt ou mais vira arrasto do cartão.
                    .highPriorityGesture(reorderGesture(for: config, scale: scale))
                    .rise(visible, index)
            }
        }
        .padding(.horizontal, WidgetLayout.margin)
        .padding(.top, 6)
        .padding(.bottom, 12)
        .overlay(alignment: .bottom) {
            if removing, onReplace != nil, !swapKinds.isEmpty {
                SwapTray(kinds: swapKinds, highlighted: hoverKind)
                    .offset(y: 44)
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.7, anchor: .top).combined(with: .opacity)
                            .animation(.spring(duration: 0.35, bounce: 0.35)),
                        removal: .opacity.animation(.easeOut(duration: 0.12))))
            }
        }
        .onPreferenceChange(PillFramesKey.self) { pillFrames = $0 }
        .onChange(of: visible) { _, isVisible in
            if !isVisible { finishDrag(commit: false) }
        }
    }

    private func cardWidth(_ config: WidgetConfig, scale: CGFloat) -> CGFloat {
        WidgetLayout.preferredWidth(config.type) * scale
    }

    /// Onde começa a vaga `index` na fileira, dada a ordem `list`.
    private func slotX(_ index: Int, in list: [WidgetConfig], scale: CGFloat) -> CGFloat {
        list.prefix(index).reduce(0) { $0 + cardWidth($1, scale: scale) + WidgetLayout.spacing }
    }

    private func reorderGesture(for config: WidgetConfig, scale: CGFloat) -> some Gesture {
        // Coordenadas globais: o cartão se move durante o arrasto, então as locais oscilariam.
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { value in
                var list = shown
                guard list.count > (onRemove == nil ? 1 : 0), let index = list.firstIndex(where: { $0.id == config.id }) else { return }
                if draggingID == nil {
                    liveOrder = list
                    dragStartX = slotX(index, in: list, scale: scale)
                    dragX = dragStartX
                    withAnimation(.spring(duration: 0.25, bounce: 0.3)) { draggingID = config.id }
                    onDragChange(true)
                }
                guard draggingID == config.id else { return }

                let cardW = cardWidth(config, scale: scale)
                let rowWidth = width - 2 * WidgetLayout.margin
                let x = min(max(dragStartX + value.translation.width / dragScale, -8), rowWidth - cardW + 8)
                if onRemove != nil {
                    let wasRemoving = removing
                    dragY = max(0, value.translation.height / dragScale)
                    if removing != wasRemoving {
                        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
                    }
                    // Só conta como troca com o cursor bem em cima de uma pílula.
                    let over = removing ? pillFrames.first { $0.value.insetBy(dx: 2, dy: 2).contains(value.location) }?.key : nil
                    if over != hoverKind {
                        withAnimation(.spring(duration: 0.25, bounce: 0.4)) { hoverKind = over }
                        if over != nil { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
                    }
                }
                let center = x + cardW / 2

                // Troca com o vizinho quando o centro do cartão passa do centro dele.
                var target: Int?
                if index + 1 < list.count,
                   center > slotX(index + 1, in: list, scale: scale) + cardWidth(list[index + 1], scale: scale) / 2 {
                    target = index + 1
                } else if index > 0,
                          center < slotX(index - 1, in: list, scale: scale) + cardWidth(list[index - 1], scale: scale) / 2 {
                    target = index - 1
                }

                if let target {
                    list.swapAt(index, target)
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    // Vaga e deslocamento mudam na mesma animação: o cartão não sai de baixo do cursor.
                    withAnimation(.spring(duration: 0.35, bounce: 0.2)) {
                        liveOrder = list
                        dragX = x
                    }
                } else {
                    dragX = x
                }
            }
            .onEnded { _ in finishDrag(commit: true) }
    }

    private func finishDrag(commit: Bool) {
        guard draggingID != nil || liveOrder != nil else { return }
        if commit, removing, let id = draggingID, let config = shown.first(where: { $0.id == id }) {
            let replacement = hoverKind
            draggingID = nil
            liveOrder = nil
            dragY = 0
            hoverKind = nil
            onDragChange(false)
            withAnimation(.spring(duration: 0.4, bounce: 0.25)) {
                if let replacement, let onReplace { onReplace(config, replacement) } else { onRemove?(config) }
            }
            return
        }
        hoverKind = nil
        let order = liveOrder
        withAnimation(.spring(duration: 0.4, bounce: 0.25)) {
            draggingID = nil
            dragY = 0
            if commit, let order {
                var updated = store.data
                // Widgets além do limite (se houver no arquivo) ficam onde estavam, no fim.
                updated.widgets = order + Array(store.data.layout.dropFirst(WidgetLayout.maxCount))
                store.replace(updated)
            }
            liveOrder = nil
        }
        onDragChange(false)
    }
}

/// No editor, cobre o cartão: contorno ao passar o mouse, selinho de ajustes e
/// contorno cheio quando selecionado. Também impede mexer no widget pela prévia.
private struct SelectLayer: View {
    let selected: Bool
    let hovering: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        shape
            .fill(Color.white.opacity(hovering && !selected ? 0.05 : 0.001))
            .overlay(shape.strokeBorder(Color.aqua, lineWidth: selected ? 3 : 2).opacity(selected ? 1 : hovering ? 0.55 : 0))
            .overlay(alignment: .topTrailing) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 26, height: 26)
                    .background(Color.aqua, in: Circle())
                    .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
                    .offset(x: 6, y: -6)
                    .scaleEffect(selected || hovering ? 1 : 0.4)
                    .opacity(selected || hovering ? 1 : 0)
            }
            .shadow(color: .aqua.opacity(selected ? 0.45 : 0), radius: 10)
            .contentShape(shape)
            .animation(.spring(duration: 0.3, bounce: 0.35), value: selected)
    }
}

/// Pílulas com os widgets que podem entrar no lugar do cartão arrastado.
private struct SwapTray: View {
    let kinds: [WidgetKind]
    let highlighted: WidgetKind?

    var body: some View {
        HStack(spacing: 6) {
            ForEach(kinds) { kind in
                let on = highlighted == kind
                KindPill(kind: kind, on: on, showsLabel: kinds.count <= 6 || on)
                .scaleEffect(on ? 1.12 : 1)
                .background(GeometryReader { proxy in
                    Color.clear.preference(key: PillFramesKey.self, value: [kind: proxy.frame(in: .global)])
                })
            }
        }
        .fixedSize()
        .allowsHitTesting(false)
    }
}

/// Uma pílula com o ícone e o nome de um tipo de widget (troca por arrasto e escolha pelo "+").
private struct KindPill: View {
    let kind: WidgetKind
    let on: Bool
    var showsLabel = true

    var body: some View {
        HStack(spacing: 5) {
            SymbolIcon(name: kind.icon, size: 10.5, weight: .bold)
            if showsLabel {
                Text(kind.label).font(.system(size: 11, weight: .semibold, design: .rounded))
            }
        }
        .foregroundStyle(on ? Color.black : .white.opacity(0.85))
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(on ? Color.aqua : Color(white: 0.16), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(on ? 0 : 0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 8, y: 4)
    }
}

/// Aberto pelo "+" da ilha: os widgets que ainda cabem, por cima da fileira esmaecida.
/// Clicar numa pílula põe o widget no fim; clicar fora volta para os widgets.
private struct AddPicker: View {
    let kinds: [WidgetKind]
    let onPick: (WidgetKind) -> Void
    let onCancel: () -> Void
    @State private var hoverKind: WidgetKind?

    var body: some View {
        VStack(spacing: 10) {
            WidgetTitle(text: tr("ADICIONAR WIDGET"), tint: .white.opacity(0.6))
            PillFlow(spacing: 6) {
                ForEach(kinds) { kind in
                    let on = hoverKind == kind
                    Button { onPick(kind) } label: {
                        KindPill(kind: kind, on: on).contentShape(Capsule())
                    }
                    .buttonStyle(PressScaleStyle())
                    .help(kind.summary)
                    .onHover { inside in
                        withAnimation(.easeOut(duration: 0.12)) {
                            if inside { hoverKind = kind } else if hoverKind == kind { hoverKind = nil }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, WidgetLayout.margin)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.001))
        .onTapGesture(perform: onCancel)
    }
}

/// Pílulas em linhas centralizadas, quebrando quando a largura acaba.
private struct PillFlow: Layout {
    var spacing: CGFloat = 6

    private func rows(_ subviews: Subviews, width: CGFloat) -> [(items: [(Int, CGSize)], width: CGFloat, height: CGFloat)] {
        var rows: [(items: [(Int, CGSize)], width: CGFloat, height: CGFloat)] = []
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if var last = rows.last, last.width + spacing + size.width <= width {
                last.items.append((index, size))
                last.width += spacing + size.width
                last.height = max(last.height, size.height)
                rows[rows.count - 1] = last
            } else {
                rows.append(([(index, size)], size.width, size.height))
            }
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(subviews, width: proposal.width ?? .infinity)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            var x = bounds.midX - row.width / 2
            for (index, size) in row.items {
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }
}

private struct PillFramesKey: PreferenceKey {
    static let defaultValue: [WidgetKind: CGRect] = [:]
    static func reduce(value: inout [WidgetKind: CGRect], nextValue: () -> [WidgetKind: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Moldura comum dos widgets. O raio (20) é concêntrico ao da ilha (32) com a margem de 12.
    func widgetTile() -> some View {
        padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct WidgetTitle: View {
    let text: String
    var tint: Color = .white.opacity(0.45)

    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .bold, design: .rounded))
            .kerning(0.6)
            .foregroundStyle(tint)
            .lineLimit(1)
    }
}

struct ThinBar: View {
    let fraction: Double
    let tint: Color
    var height: CGFloat = 4

    var body: some View {
        GeometryReader { proxy in
            let clamped = min(max(fraction, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.1))
                Capsule()
                    .fill(tint)
                    .frame(width: clamped > 0 ? max(height, proxy.size.width * clamped) : 0)
            }
        }
        .frame(height: height)
        .animation(.spring(duration: 0.55, bounce: 0.25), value: fraction)
    }
}

// MARK: Widget: hoje e contagem

struct TodayWidget: View {
    @ObservedObject var store: RoutineStore

    var body: some View {
        let beforeExam = store.daysToExam >= 0
        let number = beforeExam ? store.daysToExam : max(0, Day.days(from: store.now, to: store.vacationEnd))
        VStack(alignment: .leading, spacing: 0) {
            WidgetTitle(text: Day.weekday(store.now).uppercased())
            Text(Day.dayMonth(store.now))
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.top, 2)

            Spacer(minLength: 0)

            Text("\(number)")
                .font(.system(size: 46, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(beforeExam ? Color.coral : Color.sol)
                .contentTransition(.numericText())
                .frame(height: 46)
            Text(beforeExam ? tr("dias até \(store.data.examLabel)") : tr("dias de \(store.data.periodName.lowercased())"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))

            Spacer(minLength: 0)

            Text(store.vacationStatus)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            ThinBar(fraction: store.vacationFraction, tint: .sol)
                .padding(.top, 5)
        }
        .widgetTile()
    }
}

// MARK: Widget: hábitos

struct HabitsWidget: View {
    @ObservedObject var store: RoutineStore

    var body: some View {
        let complete = store.isDayComplete
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                WidgetTitle(text: complete ? tr("DIA COMPLETO") : tr("HÁBITOS"), tint: complete ? .sol : .white.opacity(0.45))
                Spacer()
                Text("\(store.doneCount)/\(store.todayHabits.count)")
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(complete ? Color.sol : Color.aqua)
                    .contentTransition(.numericText())
            }
            VStack(spacing: 0) {
                ForEach(store.todayHabits) { habit in
                    HabitRow(habit: habit, done: store.doneToday.contains(habit.id)) {
                        withAnimation(.spring(duration: 0.35, bounce: 0.35)) { store.toggle(habit) }
                    }
                }
            }
            Spacer(minLength: 0)
            ThinBar(fraction: store.habitFraction, tint: complete ? .sol : .aqua, height: 5)
        }
        .widgetTile()
    }
}

struct HabitRow: View {
    let habit: Habit
    let done: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(done ? Color.aqua : Color.clear)
                    Circle()
                        .strokeBorder(done ? Color.aqua : Color.white.opacity(hovering ? 0.5 : 0.28), lineWidth: 1.5)
                    Image(systemName: "checkmark")
                        .font(.system(size: 8, weight: .heavy))
                        .foregroundStyle(.black)
                        .scaleEffect(done ? 1 : 0.2)
                        .opacity(done ? 1 : 0)
                }
                .frame(width: 16, height: 16)

                Text(habit.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(done ? Color.aqua : .white.opacity(hovering ? 1 : 0.85))
                    .lineLimit(1)

                Spacer(minLength: 0)

                Image(systemName: habit.icon)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(done ? 0.2 : 0.32))
            }
            .padding(.horizontal, 6)
            .frame(height: 24)
            .background(Color.white.opacity(hovering ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .padding(.horizontal, -6)
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.12)) { hovering = inside }
        }
    }
}

/// Fica na ilha aberta enquanto houver versão nova: o aviso das laterais dura 4 s e passa
/// fácil despercebido. Clicar abre a página da Release.
struct UpdateButton: View {
    let version: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "arrow.down")
                    .font(.system(size: 9, weight: .heavy))
                Text(version)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundStyle(Color.aqua.opacity(hovering ? 1 : 0.85))
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(Color.aqua.opacity(hovering ? 0.26 : 0.16), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .help(tr("Baixar o notchd \(version)…"))
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.12)) { hovering = inside }
        }
    }
}

/// Ao lado do botão de editar, só com vaga livre: abre a escolha de um widget novo ali mesmo.
struct AddButton: View {
    let open: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 10.5, weight: .bold))
                .rotationEffect(.degrees(open ? 45 : 0))
                .foregroundStyle(open ? Color.black : .white.opacity(hovering ? 0.95 : 0.5))
                .frame(width: 24, height: 22)
                .background(open ? Color.aqua : Color.white.opacity(hovering ? 0.18 : 0.09), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .help(open ? tr("Cancelar") : tr("Adicionar widget"))
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.12)) { hovering = inside }
        }
    }
}

/// Botão discreto no canto da ilha aberta que abre a janela "Editar widgets".
struct EditButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(.white.opacity(hovering ? 0.95 : 0.5))
                .frame(width: 24, height: 22)
                .background(Color.white.opacity(hovering ? 0.18 : 0.09), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .help(tr("Editar widgets"))
        .onHover { inside in
            withAnimation(.easeOut(duration: 0.12)) { hovering = inside }
        }
    }
}

private struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.45), value: configuration.isPressed)
    }
}

// MARK: Widget: agenda

struct AgendaWidget: View {
    @ObservedObject var store: RoutineStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WidgetTitle(text: tr("AGENDA"))

            Spacer(minLength: 0)

            WidgetTitle(text: tr("AGORA"), tint: .aqua)
            blockLine(time: store.currentBlock?.time, title: store.currentTitle, size: 14, opacity: 1)
            if let fraction = store.currentBlockFraction {
                ThinBar(fraction: fraction, tint: .aqua, height: 3)
                    .padding(.top, 6)
            }

            Spacer(minLength: 0)

            HStack(spacing: 5) {
                WidgetTitle(text: tr("DEPOIS"))
                if let detail = store.timeToNextBlock {
                    WidgetTitle(text: detail, tint: .white.opacity(0.3))
                }
            }
            blockLine(time: store.nextBlock?.time, title: store.nextBlock?.title ?? tr("Fim da agenda"), size: 12.5, opacity: 0.75)

            Spacer(minLength: 0)

            // O dia inteiro: um traço por bloco, com o atual aceso.
            HStack(spacing: 3) {
                ForEach(store.todaySchedule) { block in
                    Capsule()
                        .fill(color(for: block))
                        .frame(height: 4)
                }
            }
        }
        .widgetTile()
    }

    private func blockLine(time: String?, title: String, size: CGFloat, opacity: Double) -> some View {
        HStack(spacing: 6) {
            if let time {
                Text(time).monospacedDigit().foregroundStyle(.white.opacity(0.5))
            }
            Text(title).foregroundStyle(.white.opacity(opacity))
        }
        .font(.system(size: size, weight: .semibold, design: .rounded))
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .padding(.top, 2)
    }

    private func color(for block: ScheduleBlock) -> Color {
        if block.id == store.currentBlock?.id { return .aqua }
        let next = store.nextBlock?.minutes ?? 24 * 60
        return block.minutes < next ? .aqua.opacity(0.35) : .white.opacity(0.12)
    }
}

// MARK: - Verificação visual (--snapshot caminho.png)

@MainActor
enum Snapshot {
    static func render(to url: URL) {
        // Segunda, 30/11/2026 às 14:20 (dia útil) e o domingo anterior (fim de semana).
        let monday = Day.date("2026-11-30")!.addingTimeInterval(14 * 3600 + 20 * 60)
        let stores = [RoutineStore(now: monday, persist: false),
                      RoutineStore(now: monday.addingTimeInterval(-86400), persist: false)]
        stores.forEach { s in s.todayHabits.prefix(2).forEach(s.toggle) }
        let alert = IslandAlert(icon: "clock.fill", title: tr("Agora: Projeto"),
                                subtitle: tr("14:00 · Depois: 17:00 Leitura"), tint: .aqua)
        var pill = NotchGeometry(hasNotch: false, notchWidth: 0, notchHeight: 26)
        pill.compact = true
        // A pílula mostra os widgets novos, para conferir todos numa imagem só.
        var custom = stores[1].data
        custom.widgets = [WidgetConfig(.week), WidgetConfig(.pomodoro),
                          WidgetConfig(.claude),
                          WidgetConfig(.countdown, title: tr("Viagem"), date: "2026-12-24", tint: "coral")]
        stores[1].replace(custom)
        stores[1].claude.setPreview(.ready(
            session: .init(percent: 42, resetsAt: monday.addingTimeInterval(-86400 + 2 * 3600 + 600)),
            week: .init(percent: 78, resetsAt: monday.addingTimeInterval(3 * 86400))
        ))
        pill.fit(widgets: custom.layout, habitCount: stores[1].todayHabits.count)

        // Spotify: uma loja tocando (capa de mentira em degradê) e uma com ele fechado.
        let cover = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            NSGradient(colors: [.systemPink, .systemOrange, .systemPurple])?.draw(in: rect, angle: 45)
            return true
        }
        let music = RoutineStore(now: monday, persist: false)
        music.spotify.setPreview(.init(id: "x", name: tr("Nome de uma música bem comprida"), artist: tr("Artista"),
                                       album: tr("Disco"), duration: 214, artworkURL: nil),
                                 playing: true, position: 83, artwork: cover)
        let silent = RoutineStore(now: monday, persist: false)
        silent.spotify.setPreview(nil, playing: false, position: 0, artwork: nil)
        var musicGeometry = NotchGeometry.preview
        musicGeometry.musicPlaying = true

        let view = VStack(spacing: 24) {
            ForEach(Array([NotchGeometry.preview, pill].enumerated()), id: \.offset) { index, geometry in
                let store = stores[index]
                IslandBody(state: .closed, geometry: geometry, store: store)
                IslandBody(state: .alert(alert), geometry: geometry, store: store)
                IslandBody(state: .expanded, geometry: geometry, store: store)
            }
            // O "+" da ilha (com vaga livre) e a escolha aberta por ele.
            IslandBody(state: .expanded, geometry: .preview, store: stores[0],
                       update: .init(version: "1.3", url: UpdateChecker.releasesPage), onAdd: { _ in })
            IslandBody(state: .expanded, geometry: .preview, store: stores[0], onAdd: { _ in }, pickerOpen: true)
            // Spotify: ilha fechada tocando, o widget tocando e o widget com o Spotify fechado.
            IslandBody(state: .closed, geometry: musicGeometry, store: music)
            HStack(spacing: 12) {
                SpotifyWidget(spotify: music.spotify).frame(width: 236, height: 160)
                SpotifyWidget(spotify: silent.spotify).frame(width: 236, height: 160)
            }
            .padding(12)
            .background(Color.black, in: RoundedRectangle(cornerRadius: 24))
            // Bichinho no notch de verdade.
            HStack(spacing: 40) {
                IslandBody(state: .closed, geometry: .preview, store: stores[0], buddy: .working)
                IslandBody(state: .closed, geometry: .preview, store: stores[0], buddy: .talking)
            }
            .frame(height: 80, alignment: .top)
            // Bichinho do Claude, um de cada humor.
            HStack(spacing: 4) {
                ForEach(Buddy.Mood.allCases, id: \.self) { mood in
                    ZStack(alignment: .top) {
                        Rectangle().fill(Color.black).frame(width: 96, height: 14)
                        BuddyView(mood: mood).offset(x: 18, y: 10)
                    }
                    .frame(width: 98, height: 60, alignment: .top)
                }
            }
        }
        .padding(.bottom, 30)
        .frame(width: 880)
        .background(Color(white: 0.35))

        BuddyView.frozen = 0.25
        defer { BuddyView.frozen = nil }
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            NSLog("notchd: falha ao renderizar o snapshot")
            return
        }
        try? png.write(to: url)
    }
}
