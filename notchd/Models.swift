import Foundation
import SwiftUI

// MARK: - Dados persistidos

struct Habit: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    /// Nome usado a partir do dia seguinte à prova (ex.: "Estudar para a prova" → "Projeto pessoal").
    var nameAfterExam: String?
    var icon: String
}

struct ScheduleBlock: Codable, Identifiable, Hashable {
    /// "HH:mm"
    var time: String
    var title: String
    /// Identidade estável: editar a hora ou o título não troca o bloco por outro.
    var key: String
    /// Duração em minutos. Sem ela (arquivos antigos), o bloco vai até o começo do próximo.
    var duration: Int?
    /// Preenchido nos eventos vindos do Calendário (não é salvo no dados.json).
    var calendar: CalendarTag?

    struct CalendarTag: Hashable {
        let name: String
        let color: Color
    }

    var isEvent: Bool { calendar != nil }

    private enum CodingKeys: String, CodingKey { case time, title, key, duration }

    var id: String { key }

    init(time: String, title: String, key: String = UUID().uuidString, duration: Int? = nil) {
        self.time = time
        self.title = title
        self.key = key
        self.duration = duration
    }

    // Arquivos antigos não têm `key`; cria uma ao ler.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        time = try c.decode(String.self, forKey: .time)
        title = try c.decode(String.self, forKey: .title)
        key = try c.decodeIfPresent(String.self, forKey: .key) ?? UUID().uuidString
        duration = try c.decodeIfPresent(Int.self, forKey: .duration)
    }

    var minutes: Int {
        let parts = time.split(separator: ":").compactMap { Int($0) }
        return parts.count == 2 ? parts[0] * 60 + parts[1] : 0
    }

    /// Fim do bloco em minutos do dia, numa lista já ordenada pela hora.
    /// Sem duração, vai até o próximo bloco (ou `lastFallback` minutos, se for o último).
    func end(in sorted: [ScheduleBlock], lastFallback: Int? = nil) -> Int {
        if let duration { return min(24 * 60, minutes + max(5, duration)) }
        if let next = sorted.first(where: { $0.minutes > minutes }) { return next.minutes }
        return lastFallback.map { min(24 * 60, minutes + $0) } ?? 24 * 60
    }
}

struct AppData: Codable {
    var vacationStart: String
    var vacationEnd: String
    var examDate: String
    var examLabel: String
    /// Nome do período (férias, viagem, semestre…). Opcional para arquivos antigos.
    var periodLabel: String? = nil

    var periodName: String {
        let name = periodLabel?.trimmingCharacters(in: .whitespaces) ?? ""
        return name.isEmpty ? tr("Férias") : name
    }
    var weekdayHabits: [Habit]
    var weekendHabits: [Habit]
    var weekdaySchedule: [ScheduleBlock]
    var weekendSchedule: [ScheduleBlock]
    /// "yyyy-MM-dd" → ids dos hábitos concluídos no dia.
    var completions: [String: [String]]
    /// "yyyy-MM-dd" → avisos já disparados no dia (evita repetir ao reabrir o app).
    var notified: [String: [String]]
    /// Widgets da ilha aberta, na ordem. Opcional para arquivos antigos continuarem abrindo.
    var widgets: [WidgetConfig]?
    /// "yyyy-MM-dd" → copos de água bebidos no dia.
    var water: [String: Int]? = nil

    var layout: [WidgetConfig] { widgets ?? WidgetConfig.defaultLayout }

    /// Rotina de exemplo para a primeira abertura; tudo é editável no editor.
    /// As datas partem de hoje: férias de 60 dias e uma prova daqui a 30.
    static let `default`: AppData = {
        let exercicio = Habit(id: "exercicio", name: tr("Exercício"), nameAfterExam: nil, icon: "figure.run")
        let estudo = Habit(id: "estudo", name: tr("Estudar para a prova"), nameAfterExam: tr("Projeto pessoal"), icon: "book.fill")
        let leitura = Habit(id: "leitura", name: tr("Leitura"), nameAfterExam: nil, icon: "text.book.closed.fill")
        let agua = Habit(id: "agua", name: tr("Beber água"), nameAfterExam: nil, icon: "drop.fill")
        let dormir = Habit(id: "dormir", name: tr("Dormir no horário"), nameAfterExam: nil, icon: "moon.zzz.fill")
        let today = Day.calendar.startOfDay(for: Date())
        let inDays = { (n: Int) in Day.key(Day.calendar.date(byAdding: .day, value: n, to: today) ?? today) }
        return AppData(
            vacationStart: inDays(0),
            vacationEnd: inDays(60),
            examDate: inDays(30),
            examLabel: tr("Prova"),
            weekdayHabits: [exercicio, estudo, leitura, agua, dormir],
            weekendHabits: [exercicio, leitura, dormir],
            weekdaySchedule: [
                .init(time: "08:00", title: tr("Acordar")),
                .init(time: "08:30", title: tr("Exercício")),
                .init(time: "10:00", title: tr("Estudo")),
                .init(time: "12:30", title: tr("Almoço")),
                .init(time: "14:00", title: tr("Projeto")),
                .init(time: "17:00", title: tr("Leitura")),
                .init(time: "19:00", title: tr("Livre")),
            ],
            weekendSchedule: [
                .init(time: "09:00", title: tr("Exercício")),
                .init(time: "11:00", title: tr("Revisão leve")),
                .init(time: "13:00", title: tr("Livre")),
            ],
            completions: [:],
            notified: [:]
        )
    }()
}

// MARK: - Widgets

enum WidgetKind: String, CaseIterable, Identifiable {
    case today, habits, agenda, week, clock, pomodoro, claude, spotify, note, countdown, water

    var id: String { rawValue }

    var label: String {
        switch self {
        case .today: return tr("Rumo a…")
        case .habits: return tr("Hábitos")
        case .agenda: return tr("Agenda")
        case .week: return tr("Semana")
        case .clock: return tr("Relógio")
        case .pomodoro: return tr("Pomodoro")
        case .claude: return tr("Claude")
        case .spotify: return tr("Tocando agora")
        case .note: return tr("Nota")
        case .countdown: return tr("Contagem")
        case .water: return tr("Água")
        }
    }

    var summary: String {
        switch self {
        case .today: return tr("Dias até um evento e um período")
        case .habits: return tr("Lista de hoje, para marcar")
        case .agenda: return tr("Bloco de agora e o próximo")
        case .week: return tr("Hábitos feitos nos últimos 7 dias")
        case .clock: return tr("Hora e quanto do dia já passou")
        case .pomodoro: return tr("Timer de foco e pausas")
        case .claude: return tr("Limite de uso do plano: 5 h e semana")
        case .spotify: return tr("Música do Spotify, com controles")
        case .note: return tr("Um texto seu, com título e cor")
        case .countdown: return tr("Dias até uma data que você escolhe")
        case .water: return tr("Copos do dia, com lembrete para beber")
        }
    }
}

/// Um widget na ilha. `title`, `text`, `date` e `tint` só valem para os tipos que os usam.
struct WidgetConfig: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    /// Texto, e não o enum, para um tipo desconhecido no JSON não invalidar o arquivo.
    var kind: String
    var title: String?
    var text: String?
    /// "yyyy-MM-dd" (Contagem).
    var date: String?
    /// "aqua", "coral" ou "sol".
    var tint: String?
    /// Minutos do Pomodoro (foco, pausa, pausa longa); sem valor, 25 / 5 / 15.
    var focusMinutes: Int?
    var breakMinutes: Int?
    var longBreakMinutes: Int?
    /// Água: meta de copos no dia (8), tamanho do copo em ml (250) e lembrete em minutos (60; 0 desliga).
    var waterGoal: Int?
    var glassML: Int?
    var remindMinutes: Int?

    var type: WidgetKind { WidgetKind(rawValue: kind) ?? .note }

    var color: Color {
        switch tint {
        case "coral": return .coral
        case "sol": return .sol
        default: return .aqua
        }
    }

    init(_ type: WidgetKind, title: String? = nil, text: String? = nil, date: String? = nil, tint: String? = nil) {
        kind = type.rawValue
        self.title = title
        self.text = text
        self.date = date
        self.tint = tint
    }

    static let defaultLayout = [WidgetConfig(.today), WidgetConfig(.habits), WidgetConfig(.agenda)]
}

enum WidgetLayout {
    static let spacing: CGFloat = 8
    static let margin: CGFloat = 12
    static let maxCount = 4

    static func preferredWidth(_ kind: WidgetKind) -> CGFloat {
        switch kind {
        case .today: return 158
        case .habits: return 220
        case .agenda: return 186
        case .week: return 176
        case .clock: return 150
        case .pomodoro: return 164
        case .claude: return 176
        case .spotify: return 236
        case .note: return 176
        case .countdown: return 150
        case .water: return 164
        }
    }

    private static func chrome(_ count: Int) -> CGFloat {
        2 * margin + spacing * CGFloat(max(0, count - 1))
    }

    /// Largura da ilha aberta para caber os widgets nos tamanhos preferidos.
    static func islandWidth(for widgets: [WidgetConfig], atLeast minWidth: CGFloat) -> CGFloat {
        let preferred = widgets.map { preferredWidth($0.type) }.reduce(0, +)
        return max(minWidth, preferred + chrome(widgets.count))
    }

    /// Com poucos widgets a ilha não fica mais estreita que o mínimo: eles esticam por igual.
    static func scale(for widgets: [WidgetConfig], islandWidth: CGFloat) -> CGFloat {
        let preferred = widgets.map { preferredWidth($0.type) }.reduce(0, +)
        return preferred > 0 ? (islandWidth - chrome(widgets.count)) / preferred : 1
    }
}

// MARK: - Avisos

struct IslandAlert: Equatable, Identifiable {
    let id = UUID()
    var icon: String
    var title: String
    var subtitle: String
    var tint: Color
    /// Animação própria do aviso, além da faixa.
    var mascot: AlertMascot? = nil
}

enum AlertMascot: Equatable {
    /// O bichinho do Claude espia por baixo da ilha e cutuca.
    case claude
    /// Confete caindo da ilha.
    case confetti
}

// MARK: - Paleta

extension Color {
    static let aqua = Color(red: 0x35 / 255, green: 0xD0 / 255, blue: 0xC3 / 255)   // #35D0C3
    static let coral = Color(red: 0xFF / 255, green: 0x6A / 255, blue: 0x4D / 255)  // #FF6A4D
    static let sol = Color(red: 0xFF / 255, green: 0xD1 / 255, blue: 0x66 / 255)    // #FFD166
}

// MARK: - Datas

enum Day {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.locale = L10n.locale
        return c
    }()

    private static let keyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Formato montado pelo sistema para o idioma: "30 de novembro" ou "November 30".
    private static func formatter(_ template: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = L10n.locale
        f.setLocalizedDateFormatFromTemplate(template)
        return f
    }

    private static let weekdayFormatter = formatter("EEEE")
    private static let dayMonthFormatter = formatter("dMMMM")

    static func key(_ date: Date) -> String { keyFormatter.string(from: date) }

    static func date(_ key: String) -> Date? {
        keyFormatter.date(from: key).map { calendar.startOfDay(for: $0) }
    }

    /// "Domingo", "Segunda-feira" · "Sunday"
    static func weekday(_ date: Date) -> String {
        let s = weekdayFormatter.string(from: date)
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    /// "29 de novembro" · "November 29"
    static func dayMonth(_ date: Date) -> String {
        dayMonthFormatter.string(from: date)
    }

    /// Dias inteiros de `from` até `to` (negativo se `to` já passou).
    static func days(from: Date, to: Date) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: from), to: calendar.startOfDay(for: to)).day ?? 0
    }
}
