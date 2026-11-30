import AppKit
import Foundation

/// Aviso de versão nova: uma vez por dia o app pergunta ao GitHub qual é a última Release
/// e, se for mais nova que a instalada, avisa na ilha e mostra um item no menu.
///
/// Não baixa nem instala nada: só abre a página da Release. Commits comuns não avisam
/// ninguém; só uma Release publicada com tag (v1.1, v1.2…).
@MainActor
final class UpdateChecker: ObservableObject {
    struct Update: Equatable {
        var version: String
        var url: URL
    }

    static let shared = UpdateChecker()

    /// Ajuste "Avisar de versões novas" (ligado por padrão).
    static let enabledKey = "updateCheck"
    private static let lastCheckKey = "updateLastCheck"
    private static let latestVersionKey = "updateLatestVersion"
    private static let latestURLKey = "updateLatestURL"
    private static let notifiedKey = "updateNotified"

    nonisolated static let releasesPage = URL(string: "https://github.com/VitoorMF/notchd/releases")!
    private static let latestAPI = URL(string: "https://api.github.com/repos/VitoorMF/notchd/releases/latest")!
    private static let interval: TimeInterval = 24 * 3600

    /// A versão mais nova que a instalada, se houver.
    @Published private(set) var available: Update?

    var onAlert: ((IslandAlert) -> Void)?

    private var timer: Timer?
    private var checking = false

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    private var enabled: Bool {
        UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    /// Começa a acompanhar; repetir não faz nada.
    func start() {
        guard timer == nil else { return }
        // O que a última consulta achou continua valendo ao reabrir o app.
        refreshFromCache()
        let timer = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIfDue() }
        }
        timer.tolerance = 300
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // Um pouco depois de abrir, para não disputar com o resto do início.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.checkIfDue() }
    }

    /// O ajuste mudou: desligado, some o aviso; ligado, consulta se já passou do prazo.
    func settingChanged() {
        if enabled { refreshFromCache(); checkIfDue() } else { available = nil }
    }

    private func checkIfDue() {
        guard enabled else { return }
        let last = UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) >= Self.interval else { return }
        check()
    }

    /// Consulta agora. `completion` recebe a versão publicada (nil se não há Release ou falhou).
    func check(completion: ((String?) -> Void)? = nil) {
        guard !checking else { completion?(nil); return }
        checking = true
        var request = URLRequest(url: Self.latestAPI, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("notchd", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: .ephemeral)
        session.dataTask(with: request) { data, response, _ in
            let found = Self.parse(data: data, response: response)
            let answered = response is HTTPURLResponse
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.checking = false
                    // Sem resposta (sem rede), tenta de novo na próxima hora em vez de esperar um dia.
                    if answered { UserDefaults.standard.set(Date(), forKey: Self.lastCheckKey) }
                    if let found {
                        UserDefaults.standard.set(found.version, forKey: Self.latestVersionKey)
                        UserDefaults.standard.set(found.url.absoluteString, forKey: Self.latestURLKey)
                        self.refreshFromCache()
                    }
                    completion?(found?.version)
                }
            }
            session.finishTasksAndInvalidate()
        }.resume()
    }

    private nonisolated static func parse(data: Data?, response: URLResponse?) -> Update? {
        // 404 é "ainda não há nenhuma Release": não é erro.
        guard (response as? HTTPURLResponse)?.statusCode == 200, let data,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["draft"] as? Bool != true, root["prerelease"] as? Bool != true,
              let tag = root["tag_name"] as? String else { return nil }
        let version = tag.hasPrefix("v") || tag.hasPrefix("V") ? String(tag.dropFirst()) : tag
        guard !numbers(version).isEmpty else { return nil }
        // Só abre endereço do GitHub, venha o que vier na resposta.
        let page = (root["html_url"] as? String).flatMap(URL.init(string:))
        let url = page?.scheme == "https" && page?.host == "github.com" ? page! : releasesPage
        return Update(version: version, url: url)
    }

    private func refreshFromCache() {
        let defaults = UserDefaults.standard
        guard enabled, let version = defaults.string(forKey: Self.latestVersionKey),
              Self.isNewer(version, than: Self.currentVersion) else {
            if available != nil { available = nil }
            return
        }
        let url = defaults.string(forKey: Self.latestURLKey).flatMap(URL.init(string:)) ?? Self.releasesPage
        let update = Update(version: version, url: url)
        if available != update { available = update }
        // O aviso na ilha sai uma vez por versão; o item no menu fica até atualizar.
        if defaults.string(forKey: Self.notifiedKey) != version {
            defaults.set(version, forKey: Self.notifiedKey)
            onAlert?(IslandAlert(icon: "arrow.down.circle.fill", title: tr("notchd \(version) disponível"),
                                 subtitle: tr("Abra o menu do notchd para baixar"), tint: .aqua))
        }
    }

    /// "1.10" é mais nova que "1.9": compara número a número, não como texto.
    nonisolated static func isNewer(_ version: String, than current: String) -> Bool {
        let a = numbers(version), b = numbers(current)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0, y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// "1.2.3-beta" → [1, 2, 3]; vazio se não começa com número.
    private nonisolated static func numbers(_ version: String) -> [Int] {
        let core = version.prefix { $0.isNumber || $0 == "." }
        return core.split(separator: ".").compactMap { Int($0) }
    }
}
