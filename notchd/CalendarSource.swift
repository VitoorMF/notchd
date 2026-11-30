import AppKit
import EventKit
import SwiftUI

/// Eventos de hoje das agendas do Mac (Calendário: Google, iCloud, Outlook… adicionados em
/// Ajustes do Sistema › Contas de Internet). Só leitura: o notchd não cria nem muda eventos.
@MainActor
final class CalendarSource: ObservableObject {
    enum Access { case notDetermined, granted, denied }

    struct CalendarInfo: Identifiable, Hashable {
        let id: String
        let title: String
        let account: String
        let color: Color
    }

    @Published private(set) var access: Access
    /// Eventos de hoje com hora marcada, já como blocos da agenda (ordenados).
    @Published private(set) var events: [ScheduleBlock] = []
    @Published private(set) var calendars: [CalendarInfo] = []

    static let enabledKey = "calendarEnabled"
    static let hiddenKey = "calendarHidden"
    static let appURL = URL(fileURLWithPath: "/System/Applications/Calendar.app")
    static let privacyURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!

    private let store = EKEventStore()
    private var observer: NSObjectProtocol?
    private var day = Date()
    /// Demonstração: não mostra agendas nem eventos de verdade.
    var muted = false { didSet { reload() } }

    var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: Self.enabledKey) }
        set { objectWillChange.send(); UserDefaults.standard.set(newValue, forKey: Self.enabledKey); reload() }
    }

    /// Agendas desligadas pelo usuário (ids do EventKit).
    var hidden: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Self.hiddenKey) ?? []) }
        set { objectWillChange.send(); UserDefaults.standard.set(Array(newValue).sorted(), forKey: Self.hiddenKey); reload() }
    }

    init() {
        access = Self.currentAccess()
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        reload()
    }

    private static func currentAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return .granted
        case .notDetermined: return .notDetermined
        default: return .denied
        }
    }

    /// Pede acesso (o macOS mostra o aviso uma vez) e, se der certo, já liga os eventos.
    func requestAccess() {
        Task {
            let ok = (try? await store.requestFullAccessToEvents()) ?? false
            access = Self.currentAccess()
            if ok { enabled = true } else { reload() }
        }
    }

    /// Relê agendas e eventos do dia `date` (chamado no tique do relógio, que passa a data de agora).
    func reload(for date: Date? = nil) {
        if let date { day = date }
        let newAccess = Self.currentAccess()
        if newAccess != access { access = newAccess }
        guard access == .granted, !muted else {
            if !events.isEmpty { events = [] }
            if !calendars.isEmpty { calendars = [] }
            return
        }
        let all = store.calendars(for: .event)
        let infos = all
            .map { CalendarInfo(id: $0.calendarIdentifier, title: $0.title, account: $0.source.title, color: Color(nsColor: $0.color)) }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
        if infos != calendars { calendars = infos }

        let hidden = hidden
        let shown = all.filter { !hidden.contains($0.calendarIdentifier) }
        guard enabled, !shown.isEmpty else {
            if !events.isEmpty { events = [] }
            return
        }
        let cal = Day.calendar
        let start = cal.startOfDay(for: day)
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
        let found = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: shown))
            .filter { !$0.isAllDay && $0.status != .canceled }
            .map { event -> ScheduleBlock in
                let from = max(event.startDate, start)
                let to = min(event.endDate, end)
                let c = cal.dateComponents([.hour, .minute], from: from)
                let minutes = (c.hour ?? 0) * 60 + (c.minute ?? 0)
                var block = ScheduleBlock(
                    time: String(format: "%02d:%02d", minutes / 60, minutes % 60),
                    title: (event.title ?? "").isEmpty ? tr("Evento") : event.title,
                    key: "ev:\(event.calendarItemIdentifier)@\(Int(event.startDate.timeIntervalSince1970))",
                    duration: max(5, Int(to.timeIntervalSince(from) / 60))
                )
                block.calendar = .init(name: event.calendar.title, color: Color(nsColor: event.calendar.color))
                return block
            }
            .sorted { $0.minutes < $1.minutes }
        if found != events { events = found }
    }
}
