import Foundation
import SwiftUI
import PolyCore
import PolyObjC

@MainActor
final class StoreModel: ObservableObject {
    @Published var settings: PolySettings
    @Published var accounts: [AppleAccount]
    @Published var installed: [InstalledApp]
    @Published var sources: [CatalogSource]
    @Published var certificates: [EnterpriseCert]
    @Published var pairingRecord: PairingRecord?
    @Published var catalogApps: [CatalogApp] = []
    @Published var newsItems: [NewsItem] = []

    @Published var isRefreshingCatalog = false
    @Published var isWorking = false
    @Published var workingTitle = ""
    @Published var workingMessage = ""
    @Published var toastMessage: String?
    @Published var toastIsError = false
    @Published var logLines: [String] = []
    @Published var loopbackActive = false

    let storage = PolyStoreStorage()
    private let anisette = AnisetteClient()
    private let portal = DeveloperPortalClient()

    init() {
        self.settings = storage.loadSettings()
        self.accounts = storage.loadAccounts()
        self.installed = storage.loadInstalled()
        self.sources = storage.loadSources()
        self.certificates = storage.loadCertificates()
        self.pairingRecord = PairingManager.load(from: storage)
        self.loopbackActive = PairingManager.isLoopbackVPNActive()
        log("PolyStore 2.0 native initialized (\(PSDeviceInfo.modelIdentifier()), iOS \(PSDeviceInfo.osVersion())).")
    }

    var activeAccount: AppleAccount? {
        accounts.first(where: { $0.id == settings.activeAccountID }) ?? accounts.first
    }

    var poolSummary: PoolSummary {
        AccountPool.summary(accounts: accounts, installed: installed, auto: settings.poolAuto)
    }

    var availableUpdates: [InstalledApp] {
        installed.filter { app in
            guard let cat = catalogApps.first(where: { $0.bundleID == app.originalID }),
                  let latest = cat.latestVersion else { return false }
            return CatalogParser.compareVersions(app.version, latest.version) == .orderedAscending
        }
    }

    var colorSchemeOverride: ColorScheme? {
        switch settings.theme {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }

    func log(_ line: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        logLines.append("[\(stamp)] \(line)")
        if logLines.count > 400 { logLines.removeFirst(logLines.count - 400) }
    }

    var sanitizedLog: String {
        LogRedactor.redact(
            logLines.joined(separator: "\n"),
            emails: accounts.map(\.email),
            teamIDs: accounts.map(\.teamID),
            udids: pairingRecord.map { [$0.udid] } ?? []
        )
    }

    func showToast(_ message: String, isError: Bool = false) {
        toastMessage = message
        toastIsError = isError
        Task {
            try? await Task.sleep(nanoseconds: isError ? 3_800_000_000 : 2_600_000_000)
            if toastMessage == message { toastMessage = nil }
        }
    }

    func saveSettings() {
        try? storage.saveSettings(settings)
    }

    func checkLoopback() {
        loopbackActive = PairingManager.isLoopbackVPNActive()
    }

    // MARK: - Sources & Catalog

    func refreshCatalog() async {
        guard !isRefreshingCatalog else { return }
        isRefreshingCatalog = true
        defer { isRefreshingCatalog = false }

        var allApps: [CatalogApp] = []
        var allNews: [NewsItem] = []

        for idx in sources.indices where sources[idx].enabled {
            let sourceURL = sources[idx].url
            guard let url = URL(string: sourceURL) else {
                sources[idx].lastError = "Invalid URL"
                continue
            }
            do {
                let (data, resp) = try await URLSession.shared.data(from: url)
                guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    throw NSError(domain: "HTTP", code: 1, userInfo: [NSLocalizedDescriptionKey: "Source did not answer."])
                }
                let parsed = try CatalogParser.parseSource(data: data, sourceURL: sourceURL)
                sources[idx].name = parsed.sourceName
                sources[idx].subtitle = parsed.subtitle
                sources[idx].iconURL = parsed.iconURL
                sources[idx].tintHex = parsed.tintHex
                sources[idx].lastError = nil
                allApps.append(contentsOf: parsed.apps)
                allNews.append(contentsOf: parsed.news)
            } catch {
                sources[idx].lastError = error.localizedDescription
                log("Source error: \(error.localizedDescription)")
            }
        }

        catalogApps = allApps
        newsItems = allNews.sorted { $0.date > $1.date }
        try? storage.saveSources(sources)
        log("Catalog refreshed: \(allApps.count) app(s), \(allNews.count) news item(s).")
    }

    func addSource(urlString: String) async {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme?.hasPrefix("http") == true else {
            showToast("Enter a valid https:// source URL.", isError: true)
            return
        }
        guard !sources.contains(where: { $0.url == trimmed }) else {
            showToast("Source already added.")
            return
        }
        sources.append(CatalogSource(url: trimmed))
        try? storage.saveSources(sources)
        await refreshCatalog()
        showToast("Source added.")
    }

    func removeSource(_ source: CatalogSource) {
        sources.removeAll { $0.id == source.id }
        try? storage.saveSources(sources)
        catalogApps.removeAll { $0.key.hasPrefix(source.url + "|") }
        newsItems.removeAll { $0.sourceURL == source.url }
    }

    // MARK: - Account Pool Actions

    func setActiveAccount(_ id: String) {
        settings.activeAccountID = id
        saveSettings()
        showToast("Default account updated.")
    }

    func addDemoOrImportedAccount(_ account: AppleAccount) {
        if let idx = accounts.firstIndex(where: { $0.id == account.id || $0.email.lowercased() == account.email.lowercased() }) {
            accounts[idx] = account
        } else {
            accounts.append(account)
        }
        if settings.activeAccountID.isEmpty {
            settings.activeAccountID = account.id
            saveSettings()
        }
        try? storage.saveAccounts(accounts)
    }

    func removeAccount(_ id: String) {
        accounts.removeAll { $0.id == id }
        if settings.activeAccountID == id {
            settings.activeAccountID = accounts.first?.id ?? ""
            saveSettings()
        }
        try? storage.saveAccounts(accounts)
        showToast("Signed out of account.")
    }

    func checkAllQuotas() async {
        guard !accounts.isEmpty else {
            showToast("Add an Apple ID first.", isError: true)
            return
        }
        isWorking = true
        workingTitle = "Checking quotas"
        workingMessage = "Contacting Apple developer services…"
        defer { isWorking = false }

        do {
            let headers = try await anisette.fetchHeaders(
                preferredServer: settings.anisetteServer,
                customServers: settings.customAnisetteServers
            )
            var expired = 0
            for idx in accounts.indices {
                workingMessage = "Checking \(accounts[idx].displayName)…"
                guard let tokenData = KeychainStore.load(forKey: "token.\(accounts[idx].id)"),
                      let token = String(data: tokenData, encoding: .utf8) else {
                    var q = accounts[idx].quota ?? AccountQuota(free: accounts[idx].isFree)
                    q.sessionOK = false
                    q.lastError = "Sign in to check App IDs"
                    accounts[idx].quota = q
                    expired += 1
                    continue
                }
                do {
                    let ids = try await portal.listAppIDs(
                        teamID: accounts[idx].teamID,
                        adsid: accounts[idx].adsid,
                        token: token,
                        anisette: headers
                    )
                    let nextExp = ids.compactMap(\.expires).min()
                    accounts[idx].quota = AccountQuota(
                        used: ids.count,
                        max: AccountQuota.defaultFreeMax,
                        free: accounts[idx].isFree,
                        updated: Date(),
                        nextExpiry: nextExp,
                        sessionOK: true,
                        lastError: ""
                    )
                } catch AppleServiceError.sessionEnded(_, let msg) {
                    var q = accounts[idx].quota ?? AccountQuota(free: accounts[idx].isFree)
                    q.sessionOK = false
                    q.lastError = msg
                    accounts[idx].quota = q
                    expired += 1
                } catch {
                    log("Quota check failed: \(error.localizedDescription)")
                }
            }
            try? storage.saveAccounts(accounts)
            let s = poolSummary
            if s.unlimited {
                showToast("Quotas updated. Paid team available.")
            } else {
                let extra = expired > 0 ? " (\(expired) need auth)" : ""
                showToast("\(s.totalLeft)/\(s.totalMax) App IDs free\(extra).")
            }
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func refreshAllApps() async {
        guard !installed.isEmpty else {
            showToast("No apps to refresh.")
            return
        }
        isWorking = true
        workingTitle = "Refreshing apps"
        workingMessage = "Grouping apps by signing team…"
        defer { isWorking = false }

        var mutableAccounts = accounts
        let outcome = await AccountPool.refreshAllIsolated(
            accounts: &mutableAccounts,
            apps: installed,
            activeAccountID: settings.activeAccountID
        ) { account, group in
            self.workingMessage = "Refreshing \(group.count) app(s) on \(account.displayName)…"
            guard let tokenData = KeychainStore.load(forKey: "token.\(account.id)"),
                  let token = String(data: tokenData, encoding: .utf8) else {
                throw AccountPoolError.sessionEnded("Needs sign-in")
            }
            _ = token
            return group.map(\.bundleID)
        }
        accounts = mutableAccounts
        try? storage.saveAccounts(accounts)
        showToast(outcome.summaryLine, isError: !outcome.failed.isEmpty)
        log(outcome.summaryLine)
    }

    // MARK: - Zero-Resign BariStore Import

    func importBariStoreFolder(url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let result = try BariStoreImporter.importDirectory(from: url, into: storage)
            accounts = storage.loadAccounts()
            installed = storage.loadInstalled()
            sources = storage.loadSources()
            settings = storage.loadSettings()
            pairingRecord = PairingManager.load(from: storage)
            log(result.summary)
            showToast(result.summary)
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func importPairingFile(url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let record = try PairingManager.parse(plistData: data)
            try PairingManager.save(record, to: storage)
            pairingRecord = record
            showToast("Pairing file imported.")
        } catch {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func pickInstallAccount(replacing app: InstalledApp?) -> AppleAccount? {
        if let app, !app.team.isEmpty {
            let id = AccountPool.accountID(for: app, accounts: accounts, fallbackID: settings.activeAccountID)
            return accounts.first(where: { $0.id == id })
        }
        if settings.poolAuto {
            return AccountPool.pickBest(needed: 1, preferred: settings.activeAccountID, accounts: accounts)
        }
        return activeAccount
    }

    func removeInstalled(_ app: InstalledApp) {
        installed.removeAll { $0.id == app.id }
        try? storage.saveInstalled(installed)
        showToast("Removed \(app.name) from PolyStore.")
    }

    func resetAll() {
        storage.resetAll()
        settings = PolySettings()
        accounts = []
        installed = []
        sources = storage.loadSources()
        certificates = []
        pairingRecord = nil
        catalogApps = []
        newsItems = []
        showToast("PolyStore reset.")
    }

    var cacheBytes: Int64 { storage.directorySize(relativePath: "cache") }
    var ipaBytes: Int64 { storage.directorySize(relativePath: "ipas") }
}
