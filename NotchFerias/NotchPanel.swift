import AppKit
import SwiftUI

/// Janela sem borda que fica acima da barra de menu, em todos os Spaces e sobre apps em tela cheia.
/// Ela tem tamanho fixo e é transparente; quem anima é o SwiftUI lá dentro.
final class NotchPanel: NSPanel {
    init() {
        super.init(
            contentRect: NSRect(origin: .zero, size: NotchGeometry.panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        // Começa "atravessável": só captura o mouse quando o cursor está sobre a ilha.
        ignoresMouseEvents = true
    }

    // Nunca rouba o foco do teclado do app em uso.
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Centraliza no topo da tela, colado na borda superior.
    func attach(to screen: NSScreen) {
        let size = NotchGeometry.panelSize
        let frame = NSRect(
            x: (screen.frame.midX - size.width / 2).rounded(),
            y: screen.frame.maxY - size.height,
            width: size.width,
            height: size.height
        )
        setFrame(frame, display: true)
    }
}

/// Aceita o primeiro clique mesmo com o app em segundo plano (os chips respondem de imediato).
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Acompanha o cursor em qualquer app. `mouseMoved` global não exige permissão de Acessibilidade.
@MainActor
final class MouseTracker {
    private var monitors: [Any] = []
    private var timer: Timer?

    init(handler: @escaping @MainActor (NSPoint) -> Void) {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { _ in
            MainActor.assumeIsolated { handler(NSEvent.mouseLocation) }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { event in
            MainActor.assumeIsolated { handler(NSEvent.mouseLocation) }
            return event
        }) {
            monitors.append(local)
        }
        // Rede de segurança: cobre os casos em que nenhum monitor recebe o evento.
        timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in
            MainActor.assumeIsolated { handler(NSEvent.mouseLocation) }
        }
        timer?.tolerance = 0.02
    }

    deinit {
        monitors.forEach(NSEvent.removeMonitor)
        timer?.invalidate()
    }
}
