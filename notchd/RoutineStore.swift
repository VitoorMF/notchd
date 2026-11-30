import AppKit
import Combine
import Foundation
import SwiftUI

/// Estado da rotina: carrega/salva o JSON, calcula o dia de hoje e dispara os avisos.
@MainActor
final class RoutineStore: ObservableObject {
    @Published private(set) var data: AppData
    @Published private(set) var now: Date

    var onAlert: ((IslandAlert) -> Void)?

    let pomodoro = PomodoroTimer()
    let claude = ClaudeMonitor()
    let spotify = SpotifyMonitor()
    let calendar = CalendarSource()
    private var calendarSink: AnyCancellable?

    private var timer: Timer?
    private var lastBlockID: String?
    /// Último copo ou lembrete de água; o próximo lembrete conta a partir daqui.
    private var lastWaterNudge = Date()
    private var lastDayKey: String?
    private var wakeObserver: NSObjectProtocol?

    static let fileURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("notchd", isDirectory: true).appendingPathComponent("dados.json")
    }()

    init(now: Date = Date(), persist: Bool = true) {
        self.now = now
        self.persist = persist
        self.data = persist ? Self.load() : .default
        syncPomodoro()
        // Eventos novos do Calendário mudam a agenda de hoje: avisa quem observa a rotina.
        calendarSink = calendar.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    private let persist: Bool

    // MARK: Persistência

    private static func load() -> AppData {
        let url = fileURL
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else {
            write(.default)
            return .default
        }
        do {
            return try JSONDecoder().decode(AppData.self, from: Data(contentsOf: url))
        } catch {
            // JSON inválido: guarda uma cópia e recomeça do padrão, sem perder o arquivo antigo.
            let backup = url.deletingLastPathComponent().appendingPathComponent("dados-invalido-\(Int(Date().timeIntervalSince1970)).json")
            try? fm.moveItem(at: url, to: backup)
            NSLog("notchd: dados.json inválido (\(error)). Cópia em \(backup.lastPathComponent).")
            write(.default)
            return .default
        }
    }

    private static func write(_ data: AppData) {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try encoder.encode(data).write(to: fileURL, options: .atomic)
        } catch {
            NSLog("notchd: falha ao salvar dados.json: \(error)")
        }
    }

    private func save() {
        if persist { Self.write(data) }
    }

    /// Troca os dados inteiros (usado pelo editor) e salva.
    func replace(_ newData: AppData) {
        data = newData
        save()
        // Editar a agenda não é "mudou o bloco": evita um aviso falso no próximo tique.
        lastBlockID = currentBlock?.id
        syncPomodoro()
    }

    /// As durações do timer vêm do widget Pomodoro configurado (ou do padrão 25 / 5 / 15).
    private func syncPomodoro() {
        let config = data.layout.first { $0.type == .pomodoro }
        var settings = PomodoroTimer.Settings()
        if let minutes = config?.focusMinutes { settings.focus = minutes }
        if let minutes = config?.breakMinutes { settings.shortBreak = minutes }
        if let minutes = config?.longBreakMinutes { settings.longBreak = minutes }
        pomodoro.settings = settings
        // O Spotify só é consultado com o widget na ilha.
        spotify.enabled = data.layout.prefix(WidgetLayout.maxCount).contains { $0.type == .spotify }
        // O login do Claude Code (Keychain) só é lido com "Limite de uso" ligado.
        // Quem nunca mexeu no ajuste ganha ele ligado ao pôr o widget do Claude na ilha.
        let claudeOnIsland = data.layout.prefix(WidgetLayout.maxCount).contains { $0.type == .claude }
        let defaults = UserDefaults.standard
        if persist {
            if claudeOnIsland, defaults.object(forKey: ClaudeMonitor.usageKey) == nil {
                defaults.set(true, forKey: ClaudeMonitor.usageKey)
            }
            claude.usageEnabled = defaults.bool(forKey: ClaudeMonitor.usageKey)
        } else {
            claude.usageEnabled = claudeOnIsland
        }
    }

    // MARK: Relógio

    func start() {
        lastBlockID = currentBlock?.id
        lastDayKey = todayKey
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer?.tolerance = 2
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        tick()
    }

    func tick() {
        now = Date()
        let key = todayKey
        calendar.reload(for: now)

        // Mudança de bloco da agenda (só dentro do mesmo dia; virar o dia não é aviso).
        let blockID = currentBlock?.id
        if key == lastDayKey, blockID != lastBlockID, let block = currentBlock {
            let next = nextBlock.map { tr("Depois: \($0.time) \($0.title)") } ?? tr("Último bloco do dia")
            onAlert?(IslandAlert(icon: "clock.fill", title: tr("Agora: \(block.title)"), subtitle: "\(block.time) · \(next)", tint: .aqua))
        }
        lastBlockID = blockID
        lastDayKey = key

        let comps = Day.calendar.dateComponents([.hour, .weekday], from: now)

        // Água: lembrete de tempos em tempos, das 8h às 22h, enquanto não bate a meta.
        if let config = waterConfig, (8..<22).contains(comps.hour ?? 0), waterToday < waterGoal {
            let every = config.remindMinutes ?? 60
            if every > 0, now.timeIntervalSince(lastWaterNudge) >= Double(every * 60) {
                lastWaterNudge = now
                onAlert?(IslandAlert(icon: "drop.fill", title: tr("Hora de beber água"),
                                     subtitle: tr("\(waterToday) de \(waterGoal) copos hoje · clique no widget para marcar"), tint: .aqua))
            }
        }

        // 20h: ainda falta hábito.
        if comps.hour == 20, !pendingHabits.isEmpty, markNotified("20h", day: key) {
            let pending = pendingHabits
            let title = pending.count == 1 ? tr("Falta 1 hábito hoje") : tr("Faltam \(pending.count) hábitos hoje")
            onAlert?(IslandAlert(icon: "exclamationmark.circle.fill", title: title,
                                 subtitle: pending.map(\.name).joined(separator: " · "), tint: .coral))
        }

        // Domingo 18h: revisão da semana.
        if comps.weekday == 1, comps.hour == 18, markNotified("revisao", day: key) {
            let (done, total) = weekTotals
            onAlert?(IslandAlert(icon: "calendar", title: tr("Revisão da semana"),
                                 subtitle: tr("\(done) de \(total) hábitos feitos nos últimos 7 dias"), tint: .sol))
        }
    }

    /// Registra o aviso do dia; devolve `false` se já tinha sido disparado.
    private func markNotified(_ name: String, day: String) -> Bool {
        var list = data.notified[day] ?? []
        guard !list.contains(name) else { return false }
        list.append(name)
        // Só o dia corrente importa: descarta os registros antigos.
        data.notified = [day: list]
        save()
        return true
    }

    // MARK: Água

    /// O widget de água na ilha (é dele que vêm a meta, o copo e o lembrete).
    var waterConfig: WidgetConfig? { data.layout.prefix(WidgetLayout.maxCount).first { $0.type == .water } }
    var waterGoal: Int { max(1, waterConfig?.waterGoal ?? 8) }
    var glassML: Int { waterConfig?.glassML ?? 250 }
    var waterToday: Int { data.water?[todayKey] ?? 0 }

    /// Soma (ou tira, com −1) copos de hoje. Bater a meta dá um aviso.
    func addWater(_ delta: Int = 1) {
        let before = waterToday
        let count = max(0, before + delta)
        guard count != before else { return }
        var water = data.water ?? [:]
        // Guarda só os últimos 60 dias.
        let cutoff = Day.key(Day.calendar.date(byAdding: .day, value: -60, to: now) ?? now)
        water = water.filter { $0.key >= cutoff }
        water[todayKey] = count
        data.water = water
        save()
        if delta > 0 { lastWaterNudge = now }
        if before < waterGoal, count >= waterGoal {
            onAlert?(IslandAlert(icon: "drop.fill", title: tr("Meta de água batida!"),
                                 subtitle: tr("\(count) copos · \(Self.liters(count * glassML)) hoje"), tint: .aqua))
        }
    }

    /// "1,5 L" ou "750 ml".
    static func liters(_ ml: Int) -> String {
        if ml < 1000 { return "\(ml) ml" }
        let l = Double(ml) / 1000
        let text = l == l.rounded() ? String(format: "%.0f", l) : String(format: "%.2f", l)
            .replacingOccurrences(of: "0$", with: "", options: .regularExpression)
        return text.replacingOccurrences(of: ".", with: L10n.locale.decimalSeparator ?? ".") + " L"
    }

    // MARK: Hoje

    var todayKey: String { Day.key(now) }
    var isWeekend: Bool { Day.calendar.isDateInWeekend(now) }

    var examDate: Date { Day.date(data.examDate) ?? now }
    var vacationStart: Date { Day.date(data.vacationStart) ?? now }
    var vacationEnd: Date { Day.date(data.vacationEnd) ?? now }

    var daysToExam: Int { Day.days(from: now, to: examDate) }

    func habits(on date: Date) -> [Habit] {
        let list = Day.calendar.isDateInWeekend(date) ? data.weekendHabits : data.weekdayHabits
        let afterExam = Day.days(from: date, to: examDate) < 0
        return list.map { habit in
            var h = habit
            if afterExam, let renamed = habit.nameAfterExam { h.name = renamed }
            return h
        }
    }

    var todayHabits: [Habit] { habits(on: now) }
    var doneToday: Set<String> { Set(data.completions[todayKey] ?? []) }
    var doneCount: Int { todayHabits.filter { doneToday.contains($0.id) }.count }
    var pendingHabits: [Habit] { todayHabits.filter { !doneToday.contains($0.id) } }
    var habitFraction: Double {
        todayHabits.isEmpty ? 0 : Double(doneCount) / Double(todayHabits.count)
    }
    var isDayComplete: Bool { !todayHabits.isEmpty && pendingHabits.isEmpty }

    func toggle(_ habit: Habit) {
        let key = todayKey
        var done = Set(data.completions[key] ?? [])
        let wasComplete = isDayComplete
        if done.contains(habit.id) { done.remove(habit.id) } else { done.insert(habit.id) }
        // Mantém a ordem da lista de hábitos para o JSON ficar legível.
        data.completions[key] = todayHabits.map(\.id).filter(done.contains)
        save()
        if !wasComplete, isDayComplete {
            onAlert?(IslandAlert(icon: "sparkles", title: tr("Dia completo!"),
                                 subtitle: tr("Todos os \(todayHabits.count) hábitos feitos. Mandou bem."), tint: .sol,
                                 mascot: .confetti))
        }
    }

    /// Os últimos 7 dias, do mais antigo para hoje.
    var weekDays: [(date: Date, done: Int, total: Int)] {
        (0..<7).reversed().compactMap { offset in
            guard let date = Day.calendar.date(byAdding: .day, value: -offset, to: now) else { return nil }
            let list = habits(on: date)
            let completed = Set(data.completions[Day.key(date)] ?? [])
            return (date, list.filter { completed.contains($0.id) }.count, list.count)
        }
    }

    /// Quanto do dia já passou, contando do primeiro bloco da agenda até a meia-noite.
    var dayFraction: Double {
        let start = todaySchedule.first?.minutes ?? 0
        let span = 24 * 60 - start
        return span > 0 ? min(max(Double(minutesNow - start) / Double(span), 0), 1) : 0
    }

    var clockText: String {
        String(format: "%02d:%02d", minutesNow / 60, minutesNow % 60)
    }

    private var weekTotals: (done: Int, total: Int) {
        var done = 0, total = 0
        for offset in 0..<7 {
            guard let date = Day.calendar.date(byAdding: .day, value: -offset, to: now) else { continue }
            let list = habits(on: date)
            let completed = Set(data.completions[Day.key(date)] ?? [])
            total += list.count
            done += list.filter { completed.contains($0.id) }.count
        }
        return (done, total)
    }

    // MARK: Agenda

    var todaySchedule: [ScheduleBlock] {
        // A rotina do tipo de dia mais os eventos de hoje do Calendário.
        ((isWeekend ? data.weekendSchedule : data.weekdaySchedule) + calendar.events).sorted { $0.minutes < $1.minutes }
    }

    private var minutesNow: Int {
        let c = Day.calendar.dateComponents([.hour, .minute], from: now)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// O bloco em andamento; `nil` antes do primeiro e nos intervalos livres entre blocos.
    var currentBlock: ScheduleBlock? {
        todaySchedule.last { $0.minutes <= minutesNow && minutesNow < end(of: $0) }
    }

    /// Fim de um bloco. Os da rotina sem duração vão até o próximo bloco da rotina (não até um evento).
    func end(of block: ScheduleBlock) -> Int {
        if block.isEvent { return block.end(in: []) }
        let routine = (isWeekend ? data.weekendSchedule : data.weekdaySchedule).sorted { $0.minutes < $1.minutes }
        return block.end(in: routine)
    }
    var nextBlock: ScheduleBlock? { todaySchedule.first { $0.minutes > minutesNow } }

    /// O que mostrar em "Agora" quando não há bloco em andamento.
    var currentTitle: String {
        if let currentBlock { return currentBlock.title }
        if todaySchedule.isEmpty { return tr("Livre") }
        return todaySchedule.first.map { $0.minutes <= minutesNow } == true ? tr("Livre") : tr("Antes do 1º bloco")
    }

    /// Quanto do bloco atual já passou (0...1); `nil` no último bloco sem duração, que não tem fim marcado.
    var currentBlockFraction: Double? {
        guard let current = currentBlock else { return nil }
        if current.duration == nil, !todaySchedule.contains(where: { !$0.isEvent && $0.minutes > current.minutes }) { return nil }
        let end = end(of: current)
        guard end > current.minutes else { return nil }
        return Double(minutesNow - current.minutes) / Double(end - current.minutes)
    }

    /// "em 32 min", "em 1h20"
    var timeToNextBlock: String? {
        guard let next = nextBlock else { return nil }
        let diff = next.minutes - minutesNow
        if diff < 60 { return tr("em \(diff) min") }
        let h = diff / 60, m = diff % 60
        return m == 0 ? tr("em \(h)h") : tr("em \(h)h\(String(format: "%02d", m))")
    }

    // MARK: Textos

    /// Rótulo da direita com a ilha fechada: "Prova 30d" e, depois da prova, os dias de férias restantes.
    var countdownLabel: (prefix: String, value: String) {
        if daysToExam > 0 { return (data.examLabel, "\(daysToExam)d") }
        if daysToExam == 0 { return (data.examLabel, tr("hoje")) }
        let left = Day.days(from: now, to: vacationEnd)
        return left >= 0 ? (data.periodName, "\(left)d") : (data.periodName, tr("fim"))
    }

    /// Quanto das férias já passou (0 antes de começar, 1 depois de acabar).
    var vacationFraction: Double {
        let total = Day.days(from: vacationStart, to: vacationEnd) + 1
        let day = Day.days(from: vacationStart, to: now) + 1
        return total > 0 ? min(max(Double(day) / Double(total), 0), 1) : 0
    }

    var vacationStatus: String {
        let toStart = Day.days(from: now, to: vacationStart)
        let name = data.periodName
        if toStart > 1 { return tr("\(name) em \(toStart) dias") }
        if toStart == 1 { return tr("\(name) começa amanhã") }
        let total = Day.days(from: vacationStart, to: vacationEnd) + 1
        let day = Day.days(from: vacationStart, to: now) + 1
        if day <= total { return tr("\(name) · dia \(day) de \(total)") }
        return tr("\(name) · acabou")
    }
}

/// O app já se chamou de outro jeito: traz os dados e os ajustes do nome antigo, uma vez só.
/// Pode ser apagado quando ninguém mais tiver a versão antiga instalada.
@MainActor
enum LegacyMigration {
    private static let oldFolder = "NotchFerias"
    private static let oldDomain = "local.notchferias.app"
    private static let doneKey = "migratedFromLegacy"

    static func run() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: doneKey) else { return }
        let manager = FileManager.default
        let base = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let old = base.appendingPathComponent(oldFolder, isDirectory: true)
        let new = RoutineStore.fileURL.deletingLastPathComponent()
        if manager.fileExists(atPath: old.path), !manager.fileExists(atPath: new.path) {
            do { try manager.moveItem(at: old, to: new) } catch { NSLog("notchd: não consegui trazer os dados antigos: \(error)") }
        }
        if let values = defaults.persistentDomain(forName: oldDomain) {
            for (key, value) in values where defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }
        defaults.set(true, forKey: doneKey)
    }
}
