import AppKit
import SwiftUI

enum IslandState: Equatable {
    case closed
    case alert(IslandAlert)
    case expanded
}

/// Medidas da ilha para a tela atual (com notch ou em pílula).
struct NotchGeometry: Equatable {
    var hasNotch: Bool
    var notchWidth: CGFloat
    var notchHeight: CGFloat
    /// Fim de semana: menos hábitos, uma linha de chips a menos.
    var compact = false
    /// Linhas do widget de hábitos hoje; a altura da ilha aberta acompanha.
    var habitRows = 5
    static let maxHabitRows = 9
    /// Largura da ilha aberta; depende dos widgets escolhidos.
    var expandedWidth: CGFloat = 600

    /// Ajusta largura e altura da ilha aberta aos widgets configurados.
    mutating func fit(widgets: [WidgetConfig], habitCount: Int) {
        let shown = Array(widgets.prefix(WidgetLayout.maxCount))
        habitRows = shown.contains { $0.type == .habits } ? habitCount : 5
        expandedWidth = WidgetLayout.islandWidth(for: shown, atLeast: hasNotch ? notchWidth + 140 : 320)
    }
    /// Mostra "3/5" e "Prova 30d" ao lado do notch com a ilha fechada.
    /// Desligado, a ilha fechada tem exatamente o tamanho do notch e some atrás dele.
    var sideLabels = false
    /// Há um pomodoro em andamento: a ilha fechada abre as laterais para mostrar o tempo.
    var timerActive = false
    /// Acabou de trocar a música no Spotify: capa e equalizador nas laterais por alguns segundos.
    var musicPlaying = false
    private var showsSides: Bool { sideLabels || timerActive || musicPlaying }

    static let sideLabelsKey = "sideLabels"
    /// Com a ilha fechada há algo para ver? (Sem notch a pílula sempre mostra o resumo.)
    var showsClosedContent: Bool { !hasNotch || showsSides }

    /// Largura de cada "orelha" ao lado do notch, onde ficam os rótulos.
    static let sideWidth: CGFloat = 74
    /// Aviso discreto: a ilha só alarga na altura do notch (ícone à esquerda, texto à direita).
    static let alertSideWidth: CGFloat = 118
    /// Folga da pílula até o topo da tela quando não há notch.
    static let pillTopInset: CGFloat = 4
    /// Tamanho fixo da janela transparente que hospeda a ilha.
    static let panelSize = CGSize(width: 880, height: 380)

    static let preview = NotchGeometry(hasNotch: true, notchWidth: 185, notchHeight: 32)

    init(hasNotch: Bool, notchWidth: CGFloat, notchHeight: CGFloat) {
        self.hasNotch = hasNotch
        self.notchWidth = notchWidth
        self.notchHeight = notchHeight
    }

    init(screen: NSScreen) {
        let top = screen.safeAreaInsets.top
        if top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            self.init(hasNotch: true, notchWidth: screen.frame.width - left.width - right.width, notchHeight: top)
        } else {
            self.init(hasNotch: false, notchWidth: 0, notchHeight: 26)
        }
    }

    var topInset: CGFloat { hasNotch ? 0 : Self.pillTopInset }
    /// Espaço reservado no topo do conteúdo expandido (a câmera fica ali).
    var contentTop: CGFloat { hasNotch ? notchHeight : 30 }

    func size(for state: IslandState) -> CGSize {
        switch state {
        case .closed:
            return hasNotch
                ? CGSize(width: notchWidth + (showsSides ? 2 * Self.sideWidth : 0), height: notchHeight)
                : CGSize(width: 196, height: notchHeight)
        case .alert:
            return CGSize(width: hasNotch ? notchWidth + 2 * Self.alertSideWidth : 240, height: notchHeight)
        case .expanded:
            return CGSize(width: expandedWidth, height: contentTop + 80 + 24 * CGFloat(min(max(habitRows, 5), Self.maxHabitRows)))
        }
    }

    /// Raio das curvas côncavas que ligam a ilha à borda da tela (só com notch).
    func flare(for state: IslandState) -> CGFloat {
        guard hasNotch else { return 0 }
        switch state {
        case .closed: return showsSides ? 6 : 0
        case .alert: return 6
        case .expanded: return 14
        }
    }

    func bottomRadius(for state: IslandState) -> CGFloat {
        switch state {
        case .closed: return hasNotch ? 10 : notchHeight / 2
        case .alert: return hasNotch ? 10 : notchHeight / 2
        case .expanded: return 32
        }
    }

    /// Só usado na pílula (sem notch).
    func topRadius(for state: IslandState) -> CGFloat {
        switch state {
        case .closed: return notchHeight / 2
        case .alert: return notchHeight / 2
        case .expanded: return 24
        }
    }

    /// Área da ilha em coordenadas da tela, para hover e cliques.
    func hitRect(for state: IslandState, in screenFrame: CGRect) -> CGRect {
        let size = size(for: state)
        let pad: CGFloat = state == .closed ? 2 : 10
        let height = size.height + topInset
        return CGRect(
            x: screenFrame.midX - size.width / 2 - pad,
            y: screenFrame.maxY - height - pad,
            width: size.width + 2 * pad,
            height: height + pad + 4 // passa um pouco do topo: o cursor encosta em maxY
        )
    }
}

@MainActor
final class IslandModel: ObservableObject {
    @Published var geometry: NotchGeometry = .preview
    @Published private(set) var isHovering = false
    @Published private(set) var alert: IslandAlert?
    /// O bichinho do Claude que mora embaixo do notch.
    let buddy = Buddy()

    /// Abre a janela de edição (botão na ilha aberta).
    var onEdit: (() -> Void)?
    /// Ligado enquanto um widget é arrastado: a ilha fica aberta mesmo se o cursor sair dela.
    var holdOpen = false {
        // Soltou o widget (em geral fora da ilha): ela espera um pouco antes de fechar,
        // para dar para ver o resultado e voltar com o cursor.
        didSet { if oldValue, !holdOpen { lingerUntil = Date().addingTimeInterval(Self.dropLinger) } }
    }
    /// Quanto a ilha fica aberta depois de um arrasto, com o cursor fora dela.
    static let dropLinger: TimeInterval = 1.5
    private var lingerUntil = Date.distantPast

    /// Abre com um leve quique; fecha seco, sem balanço.
    static let openSpring = Animation.spring(duration: 0.5, bounce: 0.3)
    static let closeSpring = Animation.spring(duration: 0.4, bounce: 0.04)
    static let alertDuration: TimeInterval = 4
    /// O aviso entra e sai macio, sem quique: não deve chamar mais atenção que o necessário.
    static let alertSpring = Animation.spring(duration: 0.45, bounce: 0)

    private var collapseWork: DispatchWorkItem?
    private var alertWork: DispatchWorkItem?


    var state: IslandState {
        if isHovering { return .expanded }
        if let alert { return .alert(alert) }
        return .closed
    }

    /// Chamado a cada movimento do mouse com "o cursor está sobre a ilha?".
    func mouseInside(_ inside: Bool) {
        if inside {
            collapseWork?.cancel()
            collapseWork = nil
            guard !isHovering else { return }
            withAnimation(Self.openSpring) { isHovering = true }
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        } else if isHovering, !holdOpen, collapseWork == nil {
            // Pequena tolerância para não fechar se o cursor escapar por um instante.
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.collapseWork = nil
                withAnimation(Self.closeSpring) { self.isHovering = false }
            }
            collapseWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0.12, lingerUntil.timeIntervalSinceNow), execute: work)
        }
    }

    /// Mostra o aviso nas laterais do notch por 4 s, sem abrir a ilha.
    func present(_ alert: IslandAlert) {
        alertWork?.cancel()
        withAnimation(Self.alertSpring) { self.alert = alert }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            withAnimation(Self.alertSpring) { self.alert = nil }
        }
        alertWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.alertDuration, execute: work)
    }
}
