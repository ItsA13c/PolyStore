import Foundation
import Security

// MARK: - Keychain Wrapper

public enum KeychainStore {
    private static let service = "com.polystore.ios"

    public static func save(_ data: Data, forKey key: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
        var attrs = query
        attrs[kSecValueData as String] = data
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(attrs as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status),
                          userInfo: [NSLocalizedDescriptionKey: "Keychain save failed (\(status))."])
        }
    }

    public static func load(forKey key: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    public static func delete(forKey key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Diagnostic Log Redactor

public enum LogRedactor {
    public static func redact(_ text: String, emails: [String] = [], teamIDs: [String] = [], udids: [String] = []) -> String {
        var out = text
        for secret in emails + teamIDs + udids where secret.count >= 4 {
            out = out.replacingOccurrences(of: secret, with: "[redacted]", options: .caseInsensitive)
        }
        // Generic email redaction
        if let re = try? NSRegularExpression(pattern: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#) {
            out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: "[email]")
        }
        // Strip bearer / token / password query parameters
        if let re = try? NSRegularExpression(pattern: #"(?i)(token|password|pwd|secret|key|cert)=[^&\s]+"#) {
            out = re.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: "$1=[redacted]")
        }
        return out
    }
}

// MARK: - Atomic JSON Storage

public final class PolyStoreStorage {
    public let rootURL: URL
    private let fm = FileManager.default
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()

    public init(rootURL: URL? = nil) {
        if let rootURL {
            self.rootURL = rootURL
        } else {
            let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? fm.temporaryDirectory
            self.rootURL = docs.appendingPathComponent(".polystore", isDirectory: true)
        }
        try? fm.createDirectory(at: self.rootURL, withIntermediateDirectories: true)
    }

    public func url(for relativePath: String) -> URL {
        rootURL.appendingPathComponent(relativePath)
    }

    public func accountFolder(id: String) -> URL {
        id.isEmpty ? rootURL : rootURL.appendingPathComponent("accounts/\(id)", isDirectory: true)
    }

    public func writePrivate(_ data: Data, to targetURL: URL) throws {
        try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: targetURL, options: [.atomic])
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: targetURL.path)
    }

    public func saveJSON<T: Encodable>(_ value: T, to relativePath: String) throws {
        let data = try encoder.encode(value)
        try writePrivate(data, to: url(for: relativePath))
    }

    public func loadJSON<T: Decodable>(_ type: T.Type, from relativePath: String) -> T? {
        let target = url(for: relativePath)
        guard let data = try? Data(contentsOf: target) else { return nil }
        return try? decoder.decode(type, from: data)
    }

    public func loadSettings() -> PolySettings {
        loadJSON(PolySettings.self, from: "settings.json") ?? PolySettings()
    }

    public func saveSettings(_ settings: PolySettings) throws {
        try saveJSON(settings, to: "settings.json")
    }

    public func loadInstalled() -> [InstalledApp] {
        loadJSON([InstalledApp].self, from: "installed.json") ?? []
    }

    public func saveInstalled(_ apps: [InstalledApp]) throws {
        try saveJSON(apps, to: "installed.json")
    }

    public func loadSources() -> [CatalogSource] {
        loadJSON([CatalogSource].self, from: "sources.json") ?? [
            CatalogSource(url: "https://raw.githubusercontent.com/barismd/BariStore/altsource/baristore.json",
                          name: "BariStore Source", subtitle: "Community sideloading apps", tintHex: "0D9488")
        ]
    }

    public func saveSources(_ sources: [CatalogSource]) throws {
        try saveJSON(sources, to: "sources.json")
    }

    public func loadAccounts() -> [AppleAccount] {
        loadJSON([AppleAccount].self, from: "accounts.json") ?? []
    }

    public func saveAccounts(_ accounts: [AppleAccount]) throws {
        try saveJSON(accounts, to: "accounts.json")
    }

    public func loadCertificates() -> [EnterpriseCert] {
        loadJSON([EnterpriseCert].self, from: "enterprise.json") ?? []
    }

    public func saveCertificates(_ certs: [EnterpriseCert]) throws {
        try saveJSON(certs, to: "enterprise.json")
    }

    public func directorySize(relativePath: String) -> Int64 {
        let dir = url(for: relativePath)
        guard let en = fm.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in en {
            if let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    public func clearDirectory(relativePath: String) {
        let dir = url(for: relativePath)
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for item in items { try? fm.removeItem(at: item) }
    }

    public func resetAll() {
        clearDirectory(relativePath: "")
    }
}

// MARK: - Zero-Resign BariStore Importer

public struct BariStoreImportResult: Equatable {
    public let filesCopied: Int
    public let accountsImported: Int
    public let appsImported: Int
    public let sourcesImported: Int
    public let summary: String
}

public enum BariStoreImporter {
    /// Non-destructively imports an existing BariStore data folder (`~/.baristore` or `~/Documents/.baristore`),
    /// preserving Apple ID sessions, Team IDs, signing keys, anisette identities, pairing files, certificates,
    /// installed app records, sources, and stored IPAs so nothing needs to be re-signed.
    public static func importDirectory(from sourceURL: URL, into storage: PolyStoreStorage) throws -> BariStoreImportResult {
        let fm = FileManager.default
        guard fm.fileExists(atPath: sourceURL.path) else {
            throw NSError(domain: "PolyStore.Import", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "No BariStore data folder found at \(sourceURL.lastPathComponent)."])
        }

        let skip = Set([".DS_Store", "baristore.log", "polystore.log"])
        var filesCopied = 0

        if let en = fm.enumerator(at: sourceURL, includingPropertiesForKeys: [.isDirectoryKey]) {
            for case let item as URL in en {
                let name = item.lastPathComponent
                if skip.contains(name) || name.hasSuffix(".tmp") { continue }
                let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir { continue }
                let rel = item.path.replacingOccurrences(of: sourceURL.path + "/", with: "")
                let dest = storage.url(for: rel)
                if rel == "settings.json" { continue } // merge below to preserve OLED default
                let data = try Data(contentsOf: item)
                try storage.writePrivate(data, to: dest)
                filesCopied += 1
            }
        }

        // Parse BariStore's multi-account folders ("" + accounts/<hex16>/)
        var importedAccounts: [AppleAccount] = []
        let candidateIDs = [""] + ((try? fm.contentsOfDirectory(atPath: sourceURL.appendingPathComponent("accounts").path)) ?? [])
            .filter { $0.count == 16 && $0.allSatisfy { $0.isHexDigit } }
            .sorted()

        for ident in candidateIDs {
            let folder = ident.isEmpty ? sourceURL : sourceURL.appendingPathComponent("accounts/\(ident)", isDirectory: true)
            let teamURL = folder.appendingPathComponent("team")
            let accountURL = folder.appendingPathComponent("account.plist")
            guard let teamText = try? String(contentsOf: teamURL, encoding: .utf8) else { continue }
            let lines = teamText.split(whereSeparator: \.isNewline).map { String($0).trimmingCharacters(in: .whitespaces) }
            guard let teamID = lines.first, !teamID.isEmpty else { continue }
            let teamName = lines.count > 1 ? lines[1] : ""
            let isFree = lines.count > 2 ? (lines[2] != "paid") : true

            var email = "imported@account"
            var name = ""
            var adsid = ""
            if let plistData = try? Data(contentsOf: accountURL),
               let dict = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any] {
                email = (dict["email"] as? String) ?? email
                let first = (dict["first_name"] as? String) ?? ""
                let last = (dict["last_name"] as? String) ?? ""
                name = [first, last].filter { !$0.isEmpty }.joined(separator: " ")
                adsid = (dict["adsid"] as? String) ?? ""
            }

            // Load BariStore/PolyStore quota.json if present
            var quota: AccountQuota?
            let quotaURL = folder.appendingPathComponent("quota.json")
            if let qData = try? Data(contentsOf: quotaURL),
               let qObj = try? JSONSerialization.jsonObject(with: qData) as? [String: Any] {
                quota = AccountQuota(
                    used: qObj["used"] as? Int,
                    max: (qObj["max"] as? Int) ?? AccountQuota.defaultFreeMax,
                    free: (qObj["free"] as? Bool) ?? isFree,
                    updated: (qObj["updated"] as? Double).map { Date(timeIntervalSince1970: $0) },
                    nextExpiry: (qObj["next_expiry"] as? Double).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil },
                    sessionOK: (qObj["session_ok"] as? Bool) ?? true,
                    lastError: (qObj["last_error"] as? String) ?? ""
                )
            }
            importedAccounts.append(AppleAccount(
                id: ident, email: email, name: name, teamID: teamID,
                teamName: teamName, isFree: isFree, adsid: adsid, quota: quota
            ))
        }
        if !importedAccounts.isEmpty {
            try storage.saveAccounts(importedAccounts)
        }

        // Parse BariStore's installed.json (snake_case) into PolyStore InstalledApp models
        var importedApps: [InstalledApp] = []
        let installedURL = sourceURL.appendingPathComponent("installed.json")
        if let rawData = try? Data(contentsOf: installedURL),
           let rawList = try? JSONSerialization.jsonObject(with: rawData) as? [[String: Any]] {
            for item in rawList {
                guard let bundleID = item["bundle_id"] as? String else { continue }
                let expSec = (item["expires"] as? Double) ?? Date().addingTimeInterval(7 * 86_400).timeIntervalSince1970
                var opts = InstallOptions()
                if let o = item["options"] as? [String: Any] {
                    opts.removeExtensions = (o["remove_extensions"] as? Bool) ?? false
                    opts.useMainProfile = (o["main_profile"] as? Bool) ?? true
                    opts.installWatchApp = (o["watch_app"] as? Bool) ?? false
                    opts.increasedMemory = (o["increased_memory"] as? Bool) ?? false
                    opts.keepOriginalID = (o["keep_id"] as? Bool) ?? true
                    opts.rename = (o["rename"] as? String) ?? ""
                    opts.customIconName = (o["icon"] as? String) ?? ""
                }
                importedApps.append(InstalledApp(
                    bundleID: bundleID,
                    originalID: (item["original_id"] as? String) ?? bundleID,
                    name: (item["name"] as? String) ?? bundleID,
                    version: (item["version"] as? String) ?? "",
                    team: (item["team"] as? String) ?? "",
                    certSerial: (item["cert_serial"] as? String) ?? "",
                    expires: Date(timeIntervalSince1970: expSec),
                    iconURL: (item["icon_url"] as? String) ?? "",
                    sourceURL: (item["source_url"] as? String) ?? "",
                    storeKey: (item["store_key"] as? String) ?? "",
                    channel: (item["channel"] as? String) ?? "",
                    increasedMemory: (item["increased_memory"] as? Bool) ?? false,
                    options: opts
                ))
            }
            try storage.saveInstalled(importedApps)
        }

        // Parse sources.json
        var importedSources: [CatalogSource] = []
        let sourcesURL = sourceURL.appendingPathComponent("sources.json")
        if let rawData = try? Data(contentsOf: sourcesURL),
           let rawList = try? JSONSerialization.jsonObject(with: rawData) as? [[String: Any]] {
            for item in rawList {
                guard let url = item["url"] as? String else { continue }
                importedSources.append(CatalogSource(
                    url: url,
                    name: (item["name"] as? String) ?? "",
                    enabled: !((item["off"] as? Bool) ?? false)
                ))
            }
            if !importedSources.isEmpty {
                try storage.saveSources(importedSources)
            }
        }

        // Merge settings while keeping PolyStore pure OLED black defaults
        var settings = storage.loadSettings()
        let settingsURL = sourceURL.appendingPathComponent("settings.json")
        if let sData = try? Data(contentsOf: settingsURL),
           let dict = try? JSONSerialization.jsonObject(with: sData) as? [String: Any] {
            settings.removeExtensions = (dict["remove_extensions"] as? Bool) ?? settings.removeExtensions
            settings.increasedMemory = (dict["increased_memory"] as? Bool) ?? settings.increasedMemory
            settings.keepOriginalID = (dict["keep_id"] as? Bool) ?? settings.keepOriginalID
            settings.anisetteServer = (dict["anisette"] as? String) ?? settings.anisetteServer
            settings.activeAccountID = (dict["account"] as? String) ?? settings.activeAccountID
            settings.setupDone = (dict["setup_done"] as? Bool) ?? settings.setupDone
            settings.theme = .dark
            settings.oledBlack = true
            settings.poolAuto = (dict["pool_auto"] as? Bool) ?? true
            try storage.saveSettings(settings)
        }

        let summary = "Imported \(importedAccounts.count) account(s), \(importedApps.count) app(s), and \(importedSources.count) source(s) (\(filesCopied) files) with zero re-signing."
        return BariStoreImportResult(
            filesCopied: filesCopied,
            accountsImported: importedAccounts.count,
            appsImported: importedApps.count,
            sourcesImported: importedSources.count,
            summary: summary
        )
    }
}
