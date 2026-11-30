import Foundation

/// O hook do Claude Code que avisa o notchd quando o Claude pede permissão.
///
/// Os pedidos de permissão não aparecem nos registros enquanto você não responde, então o
/// notchd põe um hook de "Notification" em ~/.claude/settings.json. Ele só acrescenta o aviso
/// (uma linha de JSON) num arquivo do notchd; o monitor lê esse arquivo a cada 3 s.
enum ClaudeHook {
    static let logURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/notchd/claude-hook.jsonl")
    static let settingsURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/settings.json")

    /// Pedaço do comando que identifica o hook do notchd (para achar e remover depois).
    private static let marker = "notchd/claude-hook.jsonl"

    /// Grava {"t": <segundos>, "e": <o JSON que o Claude Code manda>} numa linha só.
    static let command = #"f="$HOME/Library/Application Support/notchd/claude-hook.jsonl"; mkdir -p "$(dirname "$f")"; { printf '{"t":%s,"e":' "$(date +%s)"; tr -d '\n'; printf '}\n'; } >> "$f""#

    enum Failure: LocalizedError {
        case unreadable
        var errorDescription: String? { tr("Não consegui ler ~/.claude/settings.json (o JSON parece inválido). Nada foi mudado.") }
    }

    static var isInstalled: Bool {
        guard let settings = try? load() else { return false }
        return entries(settings).contains(where: isOurs)
    }

    static func install() throws {
        var settings = try load()
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        var list = (hooks["Notification"] as? [[String: Any]] ?? []).filter { !isOurs($0) }
        list.append(["matcher": "", "hooks": [["type": "command", "command": command]]])
        hooks["Notification"] = list
        settings["hooks"] = hooks
        try save(settings)
    }

    static func uninstall() throws {
        var settings = try load()
        guard var hooks = settings["hooks"] as? [String: Any] else { return }
        let list = (hooks["Notification"] as? [[String: Any]] ?? []).filter { !isOurs($0) }
        hooks["Notification"] = list.isEmpty ? nil : list
        settings["hooks"] = hooks.isEmpty ? nil : hooks
        try save(settings)
    }

    private static func entries(_ settings: [String: Any]) -> [[String: Any]] {
        (settings["hooks"] as? [String: Any])?["Notification"] as? [[String: Any]] ?? []
    }

    private static func isOurs(_ entry: [String: Any]) -> Bool {
        (entry["hooks"] as? [[String: Any]] ?? []).contains { ($0["command"] as? String)?.contains(marker) == true }
    }

    private static func load() throws -> [String: Any] {
        guard let data = try? Data(contentsOf: settingsURL) else { return [:] } // ainda não existe
        if data.allSatisfy({ [0x20, 0x0A, 0x0D, 0x09].contains($0) }) { return [:] }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure.unreadable }
        return object
    }

    private static func save(_ settings: [String: Any]) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Cópia do original antes da primeira mudança, por segurança.
        let backup = settingsURL.appendingPathExtension("notchd-backup")
        if manager.fileExists(atPath: settingsURL.path), !manager.fileExists(atPath: backup.path) {
            try? manager.copyItem(at: settingsURL, to: backup)
        }
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: settingsURL, options: .atomic)
    }
}
