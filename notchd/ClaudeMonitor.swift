import AppKit
import Foundation
import Security
import SwiftUI

/// Acompanha o Claude Code de duas formas:
/// 1. Limite de uso do plano (janela de 5 h e semana), consultado na Anthropic com o login
///    que o Claude Code guarda no Keychain. Só acontece com "Limite de uso" ligado nos
///    ajustes do Claude (`usageEnabled`), para o macOS não pedir acesso ao Keychain a quem não usa.
///    O token só vai para a Anthropic (api.anthropic.com para a consulta e
///    platform.claude.com para renovar o login vencido) e nunca aparece em log; o login
///    renovado volta para o mesmo item do Keychain, como o Claude Code faria.
/// 2. Fim de vez: lê os registros locais (~/.claude/projects) para avisar quando uma sessão
///    termina e fica esperando você.
final class ClaudeMonitor: ObservableObject, @unchecked Sendable {

    // MARK: Limite de uso

    struct Limit: Equatable {
        /// 0...100
        var percent: Double
        var resetsAt: Date?
    }

    enum Usage: Equatable {
        case loading
        case ready(session: Limit?, week: Limit?)
        /// Não há login do Claude Code neste Mac.
        case noLogin
        /// O acesso ao Keychain foi negado.
        case denied
        /// O login não serve: venceu aqui (com a hora) ou a Anthropic recusou (com o código).
        case expired(String)
        case failed(String)
    }

    @Published private(set) var usage = Usage.loading
    /// O login foi renovado mas não deu para gravar: o Claude Code de terminal vai pedir login.
    @Published private(set) var renewalNotSaved = false

    /// Avisos de limite (80 %, 100 %, renovado).
    var onAlert: ((IslandAlert) -> Void)?

    private static let keychainService = "Claude Code-credentials"
    private static let usageURL = URL(string: "https://api.anthropic.com/api/oauth/usage")!
    private static let usageInterval: TimeInterval = 300

    private var token: (value: String, expires: Date)?
    private var lastFetch = Date.distantPast
    private var fetching = false
    private var usageTimer: Timer?
    /// Janela de 5 h já avisada: quando ela renova e qual o maior nível avisado (80 ou 100).
    private var alerted: (window: Date?, level: Int) = (nil, 0)

    /// Ajuste "Limite de uso". Sem valor gravado, liga sozinho quando o widget entra na ilha.
    static let usageKey = "claudeUsage"

    /// Desligado, o app não toca no Keychain: quem não quer o limite nunca vê o pedido
    /// de acesso ao login do Claude Code.
    @Published var usageEnabled = false {
        didSet {
            guard usageEnabled != oldValue else { return }
            if usageEnabled {
                // Antes do `start()` não consulta nada (o snapshot e os testes nunca chegam lá).
                if usageTimer != nil { refreshUsage(force: true) }
            } else {
                // Esquece o que tinha: nem o token nem o número antigo ficam por aí.
                token = nil
                if !isPreview { usage = .loading }
            }
        }
    }

    /// Consulta o limite agora. Sem `force`, respeita um intervalo mínimo entre consultas.
    func refreshUsage(force: Bool = false) {
        guard usageEnabled, usesAccount, !isPreview, !fetching else { return }
        guard force || Date().timeIntervalSince(lastFetch) > 60 else { return }
        // Depois de um "Negar", não pergunta de novo sozinho: só quando você clica no widget.
        guard force || usage != .denied else { return }
        fetching = true
        lastFetch = Date()
        queue.async { [weak self] in
            guard let self else { return }
            // Pode ficar parado aqui enquanto o macOS pergunta se o app pode ler o item.
            let credential = self.currentToken()
            DispatchQueue.main.async {
                switch credential {
                case .success(let value): self.requestUsage(token: value)
                case .failure(let error): self.finishFetch(error.state)
                }
            }
        }
    }

    private struct TokenError: Error { let state: Usage }

    /// O login do Claude Code como está no Keychain.
    private struct Credential {
        var account: String
        /// O conteúdo inteiro do item (tem outras coisas além do login, que são preservadas).
        var root: [String: Any]
        var access: String
        var refresh: String?
        var expires: Date
        var scopes: [String]
    }

    // Os mesmos valores que o Claude Code usa para renovar o próprio login.
    private static let tokenURL = URL(string: "https://platform.claude.com/v1/oauth/token")!
    private static let clientID = "9d1c250a-e61b-44d9-88ed-5944d1962f5e"
    /// Renova quando falta menos que isto para vencer.
    private static let renewMargin: TimeInterval = 300

    /// Reaproveita o token em memória enquanto vale. Quando está para vencer, renova o login
    /// e grava o novo no Keychain, como o Claude Code faria.
    private func currentToken(forceRenew: Bool = false) -> Result<String, TokenError> {
        if !forceRenew, let token, token.expires > Date().addingTimeInterval(Self.renewMargin) {
            return .success(token.value)
        }
        switch Self.readCredential(service: Self.keychainService) {
        case .failure(let error):
            return .failure(error)
        case .success(let credential):
            if !forceRenew, credential.expires > Date().addingTimeInterval(Self.renewMargin) {
                token = (credential.access, credential.expires)
                return .success(credential.access)
            }
            return renew(credential)
        }
    }

    private static func readCredential(service: String) -> Result<Credential, TokenError> {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let found = item as? [String: Any],
              let data = found[kSecValueData as String] as? Data else {
            return .failure(TokenError(state: status == errSecItemNotFound ? .noLogin : .denied))
        }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = root["claudeAiOauth"] as? [String: Any],
              let access = oauth["accessToken"] as? String, !access.isEmpty else {
            return .failure(TokenError(state: .noLogin))
        }
        let expires = (oauth["expiresAt"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) } ?? .distantPast
        return .success(Credential(
            account: found[kSecAttrAccount as String] as? String ?? NSUserName(),
            root: root,
            access: access,
            refresh: oauth["refreshToken"] as? String,
            expires: expires,
            scopes: oauth["scopes"] as? [String] ?? []
        ))
    }

    /// Troca o código de renovação por um login novo e grava no Keychain.
    /// Roda na fila de fundo; a chamada de rede é esperada aqui mesmo.
    private func renew(_ credential: Credential) -> Result<String, TokenError> {
        guard let refresh = credential.refresh, !refresh.isEmpty else {
            return .failure(TokenError(state: .expired(tr("venceu e não há como renovar"))))
        }
        var body: [String: Any] = ["grant_type": "refresh_token", "client_id": Self.clientID, "refresh_token": refresh]
        if !credential.scopes.isEmpty { body["scope"] = credential.scopes.joined(separator: " ") }

        var request = URLRequest(url: Self.tokenURL, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        var reply: (data: Data?, response: URLResponse?) = (nil, nil)
        let done = DispatchSemaphore(value: 0)
        let session = URLSession(configuration: .ephemeral)
        session.dataTask(with: request) { data, response, _ in
            reply = (data, response)
            done.signal()
        }.resume()
        done.wait()
        session.finishTasksAndInvalidate()

        guard let http = reply.response as? HTTPURLResponse else {
            // Sem rede: o login antigo continua intacto; se ainda vale, usa.
            if credential.expires > Date() { return .success(credential.access) }
            return .failure(TokenError(state: .failed(tr("sem conexão para renovar o login"))))
        }
        guard http.statusCode == 200, let data = reply.data,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = json["access_token"] as? String, !access.isEmpty else {
            NSLog("notchd: renovação do login recusada (HTTP \(http.statusCode))")
            return .failure(TokenError(state: .expired(tr("renovação recusada (\(http.statusCode)). Rode claude no Terminal e entre de novo"))))
        }

        let expires = Date().addingTimeInterval((json["expires_in"] as? Double) ?? 3600)
        var root = credential.root
        var oauth = root["claudeAiOauth"] as? [String: Any] ?? [:]
        oauth["accessToken"] = access
        // O código de renovação antigo deixa de valer: o novo precisa ser guardado.
        oauth["refreshToken"] = (json["refresh_token"] as? String) ?? refresh
        oauth["expiresAt"] = Int(expires.timeIntervalSince1970 * 1000)
        if let scope = json["scope"] as? String, !scope.isEmpty {
            oauth["scopes"] = scope.split(separator: " ").map(String.init)
        }
        root["claudeAiOauth"] = oauth

        token = (access, expires)
        var saved = false
        if let updated = try? JSONSerialization.data(withJSONObject: root) {
            // Uma gravação só e sem ler de volta: cada acesso ao item pode virar um pedido de senha.
            saved = Self.save(updated, account: credential.account, service: Self.keychainService)
        }
        NSLog("notchd: login do Claude renovado; gravado no Keychain: \(saved)")
        DispatchQueue.main.async { self.renewalNotSaved = !saved }
        return .success(access)
    }

    /// Grava do mesmo jeito que o Claude Code: pelo `security`, com o conteúdo em hexadecimal.
    /// Assim o item continua com as mesmas permissões e o Claude Code o lê sem perguntar nada.
    static func save(_ data: Data, account: String, service: String) -> Bool {
        let hex = data.map { String(format: "%02x", $0) }.joined()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let command = "add-generic-password -U -a \"\(account)\" -s \"\(service)\" -X \"\(hex)\"\n"
        let input = Pipe()
        if command.utf8.count < 4000 {
            // Pela entrada padrão, o conteúdo não aparece na lista de processos.
            process.arguments = ["-i"]
            process.standardInput = input
        } else {
            // Linhas longas não cabem no modo interativo do `security`.
            process.arguments = ["add-generic-password", "-U", "-a", account, "-s", service, "-X", hex]
        }
        do {
            try process.run()
            if process.arguments == ["-i"] {
                input.fileHandleForWriting.write(Data(command.utf8))
                try? input.fileHandleForWriting.close()
            }
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    /// Depuração: renova agora, mesmo sem estar para vencer, e diz o que aconteceu.
    func debugForceRenew(completion: @escaping (String) -> Void) {
        queue.async {
            let before = (try? Self.readCredential(service: Self.keychainService).get())?.expires
            let result = self.currentToken(forceRenew: true)
            let after = (try? Self.readCredential(service: Self.keychainService).get())?.expires
            var text: String
            switch result {
            case .success: text = "renovado"
            case .failure(let error): text = "falhou: \(error.state)"
            }
            text += " | vencia: \(before.map { "\($0)" } ?? "-") | agora vence: \(after.map { "\($0)" } ?? "-")"
            DispatchQueue.main.async { completion(text) }
        }
    }

    private func requestUsage(token: String) {
        var request = URLRequest(url: Self.usageURL, timeoutInterval: 15)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("notchd/1.0", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: .ephemeral)
        session.dataTask(with: request) { [weak self] data, response, error in
            let state = Self.parse(data: data, response: response, error: error)
            DispatchQueue.main.async {
                if case .expired = state { self?.token = nil }
                self?.finishFetch(state)
            }
            session.finishTasksAndInvalidate()
        }.resume()
    }

    private static func parse(data: Data?, response: URLResponse?, error: Error?) -> Usage {
        guard let http = response as? HTTPURLResponse else {
            return .failed(error == nil ? tr("sem resposta") : tr("sem conexão"))
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            // Só o tipo do erro que a Anthropic devolve, para saber o que ela não aceitou.
            let body = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let kind = (body?["error"] as? [String: Any])?["type"] as? String
            return .expired(tr("recusado (\(http.statusCode)\(kind.map { " " + $0 } ?? ""))"))
        }
        guard http.statusCode == 200, let data,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failed(tr("erro \(http.statusCode)"))
        }
        let session = limit(root["five_hour"]), week = limit(root["seven_day"])
        if session == nil, week == nil {
            // Só os nomes dos campos, para diagnosticar se o formato mudar.
            NSLog("notchd: resposta de uso sem os campos esperados: \(root.keys.sorted())")
            return .failed(tr("formato novo"))
        }
        return .ready(session: session, week: week)
    }

    private static func limit(_ value: Any?) -> Limit? {
        guard let object = value as? [String: Any],
              let percent = (object["utilization"] ?? object["used_percentage"]) as? Double else { return nil }
        let reset = (object["resets_at"] as? String).flatMap(parseDate)
            ?? (object["resets_at"] as? Double).map { Date(timeIntervalSince1970: $0) }
        return Limit(percent: percent, resetsAt: reset)
    }

    private func finishFetch(_ state: Usage) {
        fetching = false
        // Uma falha passageira não apaga um número bom que já está na tela.
        if case .failed = state, case .ready = usage { return }
        if usage != state { usage = state }
        // Só o resultado (percentuais ou o tipo de falha); nunca o token.
        NSLog("notchd: limite do Claude: \(String(describing: state))")
        if case .ready(let session, _) = state, let session { announceLimit(session) }
    }

    private func announceLimit(_ session: Limit) {
        let level = session.percent >= 100 ? 100 : (session.percent >= 80 ? 80 : 0)
        if alerted.window != session.resetsAt {
            // Janela nova. Se a anterior tinha estourado, avisa que voltou.
            if alerted.level == 100, level < 100 {
                onLimitEvent?(.renewed)
                onAlert?(IslandAlert(icon: "checkmark.circle.fill", title: tr("Limite do Claude renovado"),
                                     subtitle: tr("A janela de 5 h recomeçou"), tint: .aqua))
            }
            alerted = (session.resetsAt, 0)
        }
        guard level > alerted.level else { return }
        alerted.level = level
        let reset = session.resetsAt.map { tr(" · \(Self.resetText($0, now: Date()))") } ?? ""
        onLimitEvent?(level == 100 ? .reached : .warning)
        if level == 100 {
            onAlert?(IslandAlert(icon: "exclamationmark.octagon.fill", title: tr("Limite do Claude atingido"),
                                 subtitle: tr("Janela de 5 h esgotada\(reset)"), tint: .coral))
        } else {
            onAlert?(IslandAlert(icon: "gauge.with.dots.needle.67percent", title: tr("Claude em \(Int(session.percent)) % do limite"),
                                 subtitle: tr("Janela de 5 h\(reset)"), tint: .sol))
        }
    }

    /// "renova em 2 h 10" · "renova em 12 min" · "renova qui. 09:00"
    static func resetText(_ date: Date, now: Date) -> String {
        let seconds = date.timeIntervalSince(now)
        if seconds <= 60 { return tr("renova agora") }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return tr("renova em \(minutes) min") }
        if minutes < 24 * 60 {
            return tr("renova em \(minutes / 60) h") + (minutes % 60 > 0 ? String(format: " %02d", minutes % 60) : "")
        }
        let formatter = DateFormatter()
        formatter.locale = L10n.locale
        formatter.setLocalizedDateFormatFromTemplate("EEEjmm")
        return tr("renova \(formatter.string(from: date))")
    }

    // MARK: Fim de vez

    /// Uma sessão acabou de terminar a vez.
    struct Finished {
        var title: String?
        var project: String?
    }

    /// Chamado na fila principal quando uma sessão termina e fica esperando.
    var onFinished: ((Finished) -> Void)?

    private enum Turn: Equatable {
        case unknown
        /// Esperando o modelo (logo depois de uma mensagem sua ou do resultado de uma ferramenta).
        case thinking
        /// Rodando uma ferramenta (comando, edição, busca…).
        case tool
        /// Parado esperando você: fez uma pergunta ou mostrou um plano para aprovar.
        case asking
        /// Escrevendo a resposta.
        case talking
        /// Terminou a vez na resposta com este id.
        case ended(String)

        var isActive: Bool {
            switch self {
            case .thinking, .tool, .asking, .talking: return true
            default: return false
            }
        }
    }

    /// O que o Claude está fazendo agora, somando as sessões abertas.
    enum Activity: Equatable {
        case idle, thinking, working, talking
        /// Esperando você: pergunta, plano para aprovar ou pedido de permissão.
        case waiting
    }

    /// Uma sessão passou a esperar você (para o som e o bichinho).
    var onWaiting: (() -> Void)?

    /// Atualizado a cada leitura (3 s), na fila principal.
    @Published private(set) var activity: Activity = .idle
    /// Eventos do limite, para o bichinho reagir.
    enum LimitEvent { case warning, reached, renewed }
    var onLimitEvent: ((LimitEvent) -> Void)?

    /// O que já foi lido de cada sessão, para as próximas leituras pegarem só o que é novo.
    private struct FileState {
        var offset: UInt64 = 0
        var cwd: String?
        var title: String?
        var turn = Turn.unknown
        /// Fim de vez visto numa leitura e ainda não confirmado na seguinte.
        var pendingEnd: String?
        /// Último fim de vez já avisado (ou que já existia quando o app abriu).
        var announcedEnd: String?
        /// Última vez que o arquivo mudou.
        var modified = Date.distantPast
        /// Pedido de permissão avisado pelo hook e ainda sem resposta (some quando o registro anda).
        var permissionAt: Date?
        /// Já avisou que esta espera começou.
        var announcedWait = false

        var isWaiting: Bool { turn == .asking || (turn.isActive && permissionAt != nil) }
    }

    private let root: URL
    /// Falso quando se lê uma pasta de teste: aí não se toca no Keychain nem na rede.
    private let usesAccount: Bool
    private let queue = DispatchQueue(label: "notchd.claude-monitor", qos: .utility)
    private var files: [String: FileState] = [:]
    private var timer: Timer?
    private var isPreview = false
    private var finishedFirstScan = false
    /// Onde o hook do Claude Code grava os avisos (nil numa pasta de teste).
    private let hookLog: URL?
    private var hookOffset: UInt64 = 0

    private static let assistantMarker = Data("\"type\":\"assistant\"".utf8)
    private static let userMarker = Data("\"type\":\"user\"".utf8)
    private static let titleMarker = Data("\"type\":\"custom-title\"".utf8)
    /// Intervalo entre leituras. O aviso de "terminou" sai na segunda leitura seguida em que
    /// a sessão continua parada, para não disparar quando o Claude só fez uma pausa curta.
    private static let interval: TimeInterval = 3
    /// Na primeira vez que vê uma sessão, basta o fim do arquivo para saber em que pé está.
    private static let tailBytes: UInt64 = 512 << 10

    init(root: URL? = nil) {
        usesAccount = root == nil
        // Numa pasta de teste, NOTCH_CLAUDE_HOOK aponta um arquivo de hook de teste.
        hookLog = root == nil ? ClaudeHook.logURL
            : ProcessInfo.processInfo.environment["NOTCH_CLAUDE_HOOK"].map { URL(fileURLWithPath: $0) }
        // O que já estava gravado é de antes de abrir o app: começa do fim.
        if let hookLog, let size = (try? FileManager.default.attributesOfItem(atPath: hookLog.path))?[.size] as? UInt64 {
            hookOffset = size
        }
        self.root = root ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects", isDirectory: true)
    }

    /// Começa a acompanhar; repetir não faz nada.
    func start() {
        guard timer == nil, !isPreview else { return }
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in self?.refreshSessions() }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refreshSessions()

        let usageTimer = Timer(timeInterval: Self.usageInterval, repeats: true) { [weak self] _ in self?.refreshUsage() }
        usageTimer.tolerance = 20
        RunLoop.main.add(usageTimer, forMode: .common)
        self.usageTimer = usageTimer
        refreshUsage(force: true)
    }

    /// Dados fixos, só para a imagem de verificação.
    func setPreview(_ usage: Usage) {
        isPreview = true
        self.usage = usage
    }

    private func refreshSessions() {
        queue.async { [weak self] in
            guard let self else { return }
            let finished = self.scan()
            let startedWaiting = self.readHookLog()
            let activity = self.currentActivity()
            DispatchQueue.main.async {
                if self.activity != activity { self.activity = activity }
                if startedWaiting { self.onWaiting?() }
            }
            guard !finished.isEmpty else { return }
            DispatchQueue.main.async {
                finished.forEach { self.onFinished?($0) }
                // Uma vez terminou: bom momento para atualizar o limite.
                self.refreshUsage()
            }
        }
    }

    private func scan() -> [Finished] {
        let manager = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        guard let projects = try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
            return []
        }
        // Só interessa o que mexeu há pouco; sessões antigas não vão terminar de novo.
        let cutoff = Date().addingTimeInterval(-6 * 3600)
        var finished: [Finished] = []
        for project in projects {
            // projects/<projeto>/<sessão>.jsonl (subagentes ficam em subpastas e não contam)
            let sessions = (try? manager.contentsOfDirectory(at: project, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
            for url in sessions where url.pathExtension == "jsonl" {
                guard let values = try? url.resourceValues(forKeys: Set(keys)),
                      let modified = values.contentModificationDate, modified >= cutoff else { continue }
                let size = UInt64(values.fileSize ?? 0)
                let known = files[url.path]
                var state = known ?? FileState(offset: size > Self.tailBytes ? size - Self.tailBytes : 0)
                if size < state.offset { state = FileState() } // arquivo reescrito: relê do começo
                if size > state.offset {
                    read(url, into: &state, skipPartialLine: known == nil && state.offset > 0)
                    // O registro andou: a permissão foi respondida.
                    state.permissionAt = nil
                }

                if known == nil, !finishedFirstScan {
                    // Já estava terminada quando o app abriu: não é novidade.
                    if case .ended(let id) = state.turn { state.announcedEnd = id }
                } else if case .ended(let id) = state.turn, state.announcedEnd != id {
                    if state.pendingEnd == id {
                        state.announcedEnd = id
                        finished.append(Finished(title: state.title, project: Self.projectName(state.cwd)))
                    } else {
                        state.pendingEnd = id
                    }
                }
                if state.turn.isActive { state.pendingEnd = nil }
                state.modified = modified
                files[url.path] = state
            }
        }
        finishedFirstScan = true
        return finished
    }

    /// Sessão parada há mais que isto não conta como ativa (fechou, travou ou espera permissão há tempo).
    private static let staleAfter: TimeInterval = 10 * 60

    /// Esperando você dura mais: pode ter saído para um café.
    private static let waitingStaleAfter: TimeInterval = 60 * 60

    private func currentActivity() -> Activity {
        let now = Date()
        let open = files.values.filter {
            $0.turn.isActive && now.timeIntervalSince($0.modified) < ($0.isWaiting ? Self.waitingStaleAfter : Self.staleAfter)
        }
        // Mais de uma sessão ao mesmo tempo: esperar você vem primeiro, depois a mais "ocupada".
        if open.contains(where: \.isWaiting) { return .waiting }
        let turns = open.map(\.turn)
        if turns.contains(.tool) { return .working }
        if turns.contains(.talking) { return .talking }
        if turns.contains(.thinking) { return .thinking }
        return .idle
    }

    private static func projectName(_ cwd: String?) -> String? {
        guard let cwd else { return nil }
        let name = URL(fileURLWithPath: cwd).lastPathComponent
        return name.hasPrefix("scratch-") ? nil : name
    }

    /// Lê do ponto onde parou. O arquivo é mapeado na memória em vez de copiado.
    private func read(_ url: URL, into state: inout FileState, skipPartialLine: Bool) {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return }
        var lineStart = data.startIndex + Int(min(state.offset, UInt64(data.count)))
        if skipPartialLine, let newline = data[lineStart...].firstIndex(of: 0x0A) {
            // Começou no meio de uma linha: pula até a próxima inteira.
            lineStart = data.index(after: newline)
        }
        while let newline = data[lineStart...].firstIndex(of: 0x0A) {
            autoreleasepool {
                process(data[lineStart..<newline], into: &state)
            }
            lineStart = data.index(after: newline)
        }
        // Só avança pelo que terminou em quebra de linha; o resto pode estar sendo escrito.
        state.offset = UInt64(lineStart - data.startIndex)
    }

    private func process(_ line: Data, into state: inout FileState) {
        // Mensagem sua ou resultado de ferramenta: a sessão voltou a trabalhar.
        // O tipo fica no começo da linha, então nem precisa decodificar (podem ser enormes).
        if line.prefix(400).range(of: Self.userMarker) != nil {
            state.turn = .thinking
            return
        }
        if line.count < 4_000, line.range(of: Self.titleMarker) != nil,
           let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
           let title = object["customTitle"] as? String {
            state.title = title
            return
        }
        guard line.range(of: Self.assistantMarker) != nil,
              let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              object["type"] as? String == "assistant",
              object["isSidechain"] as? Bool != true,
              let message = object["message"] as? [String: Any],
              let id = message["id"] as? String else { return }

        if let cwd = object["cwd"] as? String { state.cwd = cwd }
        let content = message["content"] as? [[String: Any]] ?? []
        // Ferramentas que param tudo esperando você responder.
        let asks = content.contains { $0["type"] as? String == "tool_use" && Self.askingTools.contains($0["name"] as? String ?? "") }
        switch message["stop_reason"] as? String {
        case "end_turn", "stop_sequence": state.turn = .ended(id)
        case "tool_use": state.turn = asks ? .asking : .tool
        default:
            // Pedaço de resposta ainda sem fim: se tem ferramenta pedida, vai rodar uma; senão, está escrevendo.
            let types = content.compactMap { $0["type"] as? String }
            if types.contains("tool_use") {
                state.turn = asks ? .asking : .tool
            } else if !types.isEmpty, types.allSatisfy({ $0 == "thinking" || $0 == "redacted_thinking" }) {
                state.turn = .thinking
            } else {
                state.turn = .talking
            }
        }
    }

    private static let askingTools: Set<String> = ["AskUserQuestion", "ExitPlanMode"]

    /// Lê o que o hook gravou desde a última vez e marca as sessões que pediram permissão.
    /// Também avisa (uma vez por espera) quando alguma sessão passou a esperar você.
    private func readHookLog() -> Bool {
        if let hookLog, let data = try? Data(contentsOf: hookLog, options: .alwaysMapped) {
            if UInt64(data.count) < hookOffset { hookOffset = 0 }
            var lineStart = data.startIndex + Int(hookOffset)
            while let newline = data[lineStart...].firstIndex(of: 0x0A) {
                applyHookLine(data[lineStart..<newline])
                lineStart = data.index(after: newline)
            }
            hookOffset = UInt64(lineStart - data.startIndex)
            // Tudo lido e já grandinho: zera para não crescer para sempre.
            if hookOffset > 256 << 10, hookOffset == UInt64(data.count) {
                try? Data().write(to: hookLog)
                hookOffset = 0
            }
        }
        var started = false
        for (path, var state) in files {
            if state.isWaiting {
                if !state.announcedWait, finishedFirstScan { started = true }
                state.announcedWait = true
            } else {
                state.announcedWait = false
            }
            files[path] = state
        }
        return started
    }

    private func applyHookLine(_ line: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let time = object["t"] as? Double,
              let event = object["e"] as? [String: Any],
              event["hook_event_name"] as? String == "Notification",
              let path = event["transcript_path"] as? String,
              var state = files[path] else { return }
        let type = event["notification_type"] as? String
        let message = (event["message"] as? String ?? "").lowercased()
        let asksPermission = type == "permission_prompt" || type == "elicitation_dialog"
            || (type == nil && message.contains("permission"))
        let date = Date(timeIntervalSince1970: time)
        // Só vale se o registro não andou depois do aviso (senão já foi respondido).
        guard asksPermission, state.turn.isActive, state.modified <= date.addingTimeInterval(1) else { return }
        state.permissionAt = date
        files[path] = state
    }

    private static func parseDate(_ stamp: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: stamp) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: stamp)
    }
}

// MARK: - Widget

/// Enquanto consulta: o formato das duas barras, pulsando de leve.
private struct LimitSkeleton: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
            let pulse = 0.5 + 0.5 * sin(context.date.timeIntervalSinceReferenceDate * 3.2)
            let fill = Color.white.opacity(0.06 + 0.07 * pulse)
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                row(label: 74, fill: fill)
                Spacer(minLength: 0)
                row(label: 52, fill: fill)
                Spacer(minLength: 0)
            }
        }
    }

    private func row(label: CGFloat, fill: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Capsule().fill(fill).frame(width: label, height: 9)
                Spacer()
                Capsule().fill(fill).frame(width: 38, height: 14)
            }
            Capsule().fill(fill).frame(height: 4)
            Capsule().fill(fill).frame(width: 78, height: 7)
        }
    }
}

/// Só o limite de uso do plano: a janela de 5 h e a semana.
struct ClaudeWidget: View {
    @ObservedObject var monitor: ClaudeMonitor
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WidgetTitle(text: tr("CLAUDE · LIMITE"))

            if !monitor.usageEnabled {
                message(tr("Limite desligado"), detail: tr("Clique para ligar. O notchd lê o login do Claude Code no Keychain."))
            } else { switch monitor.usage {
            case .ready(let session, let week):
                Spacer(minLength: 0)
                meter(tr("Sessão · 5 h"), session, window: 5 * 3600)
                Spacer(minLength: 0)
                meter(tr("Semana"), week, window: 7 * 86400)
                Spacer(minLength: 0)
                if monitor.renewalNotSaved {
                    Text(tr("Login renovado mas não gravado: o claude do Terminal vai pedir login."))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(Color.sol)
                        .fixedSize(horizontal: false, vertical: true)
                }
            case .loading:
                LimitSkeleton()
                    .accessibilityLabel(tr("Consultando o limite"))
            case .noLogin:
                message(tr("Sem login do Claude Code"), detail: tr("Entre no Claude Code neste Mac."))
            case .denied:
                message(tr("Sem acesso ao Keychain"), detail: tr("Clique para tentar de novo e escolha Sempre Permitir."))
            case .expired(let reason):
                message(tr("Login não aceito"), detail: "\(reason).")
            case .failed(let reason):
                message(tr("Não consegui consultar"), detail: tr("\(reason). Clique para tentar de novo."))
            } }
        }
        .widgetTile()
        .opensOnClick(!monitor.usageEnabled ? tr("Ligar o limite de uso") : retries ? tr("Clique para tentar de novo") : tr("Abrir o Claude")) {
            if !monitor.usageEnabled {
                UserDefaults.standard.set(true, forKey: ClaudeMonitor.usageKey)
                monitor.usageEnabled = true
            } else if retries {
                monitor.refreshUsage(force: true)
            } else {
                AppLink.open(AppLink.claude)
            }
        }
    }

    /// Nos erros o clique tenta de novo; no resto, abre o Claude.
    private var retries: Bool {
        switch monitor.usage {
        case .denied, .failed: true
        default: false
        }
    }

    private func tint(_ percent: Double) -> Color {
        percent >= 90 ? .coral : (percent >= 70 ? .sol : .aqua)
    }

    @ViewBuilder
    private func meter(_ label: String, _ limit: ClaudeMonitor.Limit?, window: TimeInterval) -> some View {
        if let limit {
            let color = tint(limit.percent)
            // Quanto da janela já passou: o tracinho na barra mostra onde o uso estaria num ritmo
            // constante. Barra antes dele, sobra folga; depois, o limite acaba antes de renovar.
            let pace = limit.resetsAt.map { 1 - min(max($0.timeIntervalSince(now) / window, 0), 1) }
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(label)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer()
                    Text(tr("\(Int(limit.percent.rounded())) %"))
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(color)
                        .contentTransition(.numericText())
                        .animation(.spring(duration: 0.4), value: limit.percent)
                }
                ThinBar(fraction: limit.percent / 100, tint: color, height: 5)
                    .overlay {
                        if let pace {
                            GeometryReader { proxy in
                                Capsule()
                                    .fill(Color.white.opacity(0.9))
                                    .frame(width: 2, height: 11)
                                    .overlay(Capsule().strokeBorder(Color.black.opacity(0.55), lineWidth: 0.5).padding(-0.5))
                                    .position(x: min(max(proxy.size.width * pace, 1), proxy.size.width - 1), y: proxy.size.height / 2)
                                    .animation(.spring(duration: 0.55, bounce: 0.25), value: pace)
                            }
                            .accessibilityLabel(tr("\(Int((pace * 100).rounded())) % da janela já passou"))
                        }
                    }
                Text(limit.resetsAt.map { ClaudeMonitor.resetText($0, now: now) } ?? tr("sem uso nesta janela"))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
                    .lineLimit(1)
            }
        } else {
            Text(tr("\(label): sem dados"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.4))
        }
    }

    private func message(_ title: String, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Spacer(minLength: 0)
            Text(title)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.85))
            if let detail {
                Text(detail)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.45))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
