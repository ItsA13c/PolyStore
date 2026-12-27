import Foundation

public enum PolyThemeMode: String, Codable, CaseIterable, Identifiable {
    case dark
    case system
    case light

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .dark: return "Dark"
        case .system: return "System"
        case .light: return "Light"
        }
    }
}

public struct PolySettings: Codable, Equatable {
    public var theme: PolyThemeMode = .dark
    public var oledBlack: Bool = true
    public var poolAuto: Bool = true
    public var removeExtensions: Bool = false
    public var useMainProfile: Bool = true
    public var installWatchApp: Bool = false
    public var increasedMemory: Bool = false
    public var keepOriginalID: Bool = true
    public var anisetteServer: String = ""
    public var customAnisetteServers: [String] = []
    public var activeAccountID: String = ""
    public var disabledNewsSources: [String] = []
    public var setupDone: Bool = false

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        theme = (try? c.decode(PolyThemeMode.self, forKey: .theme)) ?? .dark
        oledBlack = (try? c.decode(Bool.self, forKey: .oledBlack)) ?? true
        poolAuto = (try? c.decode(Bool.self, forKey: .poolAuto)) ?? true
        removeExtensions = (try? c.decode(Bool.self, forKey: .removeExtensions)) ?? false
        useMainProfile = (try? c.decode(Bool.self, forKey: .useMainProfile)) ?? true
        installWatchApp = (try? c.decode(Bool.self, forKey: .installWatchApp)) ?? false
        increasedMemory = (try? c.decode(Bool.self, forKey: .increasedMemory)) ?? false
        keepOriginalID = (try? c.decode(Bool.self, forKey: .keepOriginalID)) ?? true
        anisetteServer = (try? c.decode(String.self, forKey: .anisetteServer)) ?? ""
        customAnisetteServers = (try? c.decode([String].self, forKey: .customAnisetteServers)) ?? []
        activeAccountID = (try? c.decode(String.self, forKey: .activeAccountID)) ?? ""
        disabledNewsSources = (try? c.decode([String].self, forKey: .disabledNewsSources)) ?? []
        setupDone = (try? c.decode(Bool.self, forKey: .setupDone)) ?? false
    }
}

public struct AccountQuota: Codable, Equatable {
    public var used: Int?
    public var max: Int
    public var free: Bool
    public var updated: Date?
    public var nextExpiry: Date?
    public var sessionOK: Bool
    public var lastError: String

    public static let defaultFreeMax = 10

    public var left: Int? {
        guard let used else { return nil }
        return Swift.max(max - used, 0)
    }

    public init(used: Int? = nil, max: Int = defaultFreeMax, free: Bool = true,
                updated: Date? = nil, nextExpiry: Date? = nil,
                sessionOK: Bool = true, lastError: String = "") {
        self.used = used
        self.max = max
        self.free = free
        self.updated = updated
        self.nextExpiry = nextExpiry
        self.sessionOK = sessionOK
        self.lastError = lastError
    }
}

public struct AppleAccount: Codable, Equatable, Identifiable {
    public var id: String          // "" for primary BariStore account, or 16-char hex id
    public var email: String
    public var name: String
    public var teamID: String
    public var teamName: String
    public var isFree: Bool
    public var adsid: String
    public var quota: AccountQuota?

    public var displayName: String { name.isEmpty ? email : name }
    public var subtitle: String { name.isEmpty ? (teamName.isEmpty ? teamID : teamName) : email }
    public var isSessionOK: Bool { quota?.sessionOK ?? true }
    public var isFreeEffective: Bool { quota?.free ?? isFree }

    public init(id: String, email: String, name: String = "", teamID: String, teamName: String = "",
                isFree: Bool = true, adsid: String = "", quota: AccountQuota? = nil) {
        self.id = id
        self.email = email
        self.name = name
        self.teamID = teamID
        self.teamName = teamName
        self.isFree = isFree
        self.adsid = adsid
        self.quota = quota
    }
}

public struct PoolSummary: Equatable {
    public var auto: Bool
    public var accountCount: Int
    public var freeAccounts: Int
    public var unlimited: Bool
    public var totalUsed: Int
    public var totalMax: Int
    public var totalLeft: Int
    public var unchecked: Int
    public var needsAuth: Int
    public var totalApps: Int
    public var nextExpiry: Date?

    public var progressFraction: Double {
        if unlimited { return 1.0 }
        guard totalMax > 0 else { return 0 }
        return min(1.0, max(0.0, Double(totalLeft) / Double(totalMax)))
    }
}

public struct AppIDRecord: Codable, Equatable, Identifiable {
    public var id: String { appIdId }
    public var appIdId: String
    public var identifier: String
    public var name: String
    public var expires: Date?
    public var appName: String
    public var note: String

    public init(appIdId: String, identifier: String, name: String, expires: Date? = nil,
                appName: String = "", note: String = "") {
        self.appIdId = appIdId
        self.identifier = identifier
        self.name = name
        self.expires = expires
        self.appName = appName
        self.note = note
    }
}

public struct InstallOptions: Codable, Equatable {
    public var removeExtensions: Bool = false
    public var useMainProfile: Bool = true
    public var installWatchApp: Bool = false
    public var increasedMemory: Bool = false
    public var keepOriginalID: Bool = true
    public var rename: String = ""
    public var customBundleID: String = ""
    public var reuseAppID: String = ""
    public var customIconName: String = ""

    public init() {}
}

public struct InstalledApp: Codable, Equatable, Identifiable {
    public var id: String { bundleID }
    public var bundleID: String
    public var originalID: String
    public var name: String
    public var version: String
    public var team: String
    public var certSerial: String
    public var expires: Date
    public var iconURL: String
    public var sourceURL: String
    public var storeKey: String
    public var channel: String
    public var increasedMemory: Bool
    public var options: InstallOptions

    public var daysRemaining: Double {
        max(0, expires.timeIntervalSinceNow / 86_400.0)
    }

    public var lifeFraction: Double {
        let maxSpan = certSerial.isEmpty ? 7.0 : 365.0
        return min(1.0, max(0.0, daysRemaining / maxSpan))
    }

    public var isExpiringSoon: Bool { daysRemaining < 2.0 }
    public var isExpired: Bool { expires.timeIntervalSinceNow <= 0 }

    public init(bundleID: String, originalID: String = "", name: String, version: String = "",
                team: String = "", certSerial: String = "", expires: Date = Date().addingTimeInterval(7 * 86_400),
                iconURL: String = "", sourceURL: String = "", storeKey: String = "",
                channel: String = "", increasedMemory: Bool = false,
                options: InstallOptions = InstallOptions()) {
        self.bundleID = bundleID
        self.originalID = originalID.isEmpty ? bundleID : originalID
        self.name = name
        self.version = version
        self.team = team
        self.certSerial = certSerial
        self.expires = expires
        self.iconURL = iconURL
        self.sourceURL = sourceURL
        self.storeKey = storeKey
        self.channel = channel
        self.increasedMemory = increasedMemory
        self.options = options
    }
}

public struct ExtensionProfile: Codable, Equatable, Identifiable {
    public var id: String { appID }
    public var appID: String
    public var name: String
    public var expires: Date
    public var profilePath: String
}

public struct EnterpriseCert: Codable, Equatable, Identifiable {
    public var id: String { serial }
    public var serial: String
    public var name: String
    public var team: String
    public var teamName: String
    public var appID: String
    public var expires: Date
    public var supportsMemoryLimit: Bool
    public var extensions: [ExtensionProfile]
    public var p12Path: String
    public var profilePath: String

    public init(serial: String, name: String, team: String, teamName: String, appID: String,
                expires: Date, supportsMemoryLimit: Bool = false, extensions: [ExtensionProfile] = [],
                p12Path: String = "", profilePath: String = "") {
        self.serial = serial
        self.name = name
        self.team = team
        self.teamName = teamName
        self.appID = appID
        self.expires = expires
        self.supportsMemoryLimit = supportsMemoryLimit
        self.extensions = extensions
        self.p12Path = p12Path
        self.profilePath = profilePath
    }
}

public struct CatalogSource: Codable, Equatable, Identifiable {
    public var id: String { url }
    public var url: String
    public var name: String
    public var subtitle: String
    public var iconURL: String
    public var tintHex: String
    public var enabled: Bool
    public var lastError: String?

    public init(url: String, name: String = "", subtitle: String = "", iconURL: String = "",
                tintHex: String = "0D9488", enabled: Bool = true, lastError: String? = nil) {
        self.url = url
        self.name = name.isEmpty ? (URL(string: url)?.host ?? url) : name
        self.subtitle = subtitle
        self.iconURL = iconURL
        self.tintHex = tintHex
        self.enabled = enabled
        self.lastError = lastError
    }
}

public struct AppVersion: Codable, Equatable, Identifiable {
    public var id: String { "\(version)|\(downloadURL)|\(channel)" }
    public var version: String
    public var date: String
    public var size: Int64
    public var downloadURL: String
    public var notes: String
    public var minOS: String
    public var channel: String
    public var sourceName: String
    public var sourceURL: String
    public var warning: String?

    public init(version: String, date: String = "", size: Int64 = 0, downloadURL: String,
                notes: String = "", minOS: String = "", channel: String = "",
                sourceName: String = "", sourceURL: String = "", warning: String? = nil) {
        self.version = version
        self.date = date
        self.size = size
        self.downloadURL = downloadURL
        self.notes = notes
        self.minOS = minOS
        self.channel = channel
        self.sourceName = sourceName
        self.sourceURL = sourceURL
        self.warning = warning
    }
}

public enum AppCategory: String, Codable, CaseIterable, Identifiable {
    case games, entertainment, stores, utilities, developer, photoVideo = "photo-video", social, lifestyle, other
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .games: return "Games"
        case .entertainment: return "Entertainment"
        case .stores: return "Stores"
        case .utilities: return "Utilities"
        case .developer: return "Developer"
        case .photoVideo: return "Photo & Video"
        case .social: return "Social"
        case .lifestyle: return "Lifestyle"
        case .other: return "Other"
        }
    }
    public var symbol: String {
        switch self {
        case .games: return "gamecontroller.fill"
        case .entertainment: return "film.fill"
        case .stores: return "bag.fill"
        case .utilities: return "wrench.and.screwdriver.fill"
        case .developer: return "chevron.left.forwardslash.chevron.right"
        case .photoVideo: return "camera.fill"
        case .social: return "bubble.left.and.bubble.right.fill"
        case .lifestyle: return "heart.fill"
        case .other: return "sparkles"
        }
    }
}

public struct CatalogApp: Codable, Equatable, Identifiable {
    public var id: String { key }
    public var key: String
    public var bundleID: String
    public var name: String
    public var developer: String
    public var subtitle: String
    public var description: String
    public var iconURL: String
    public var tintHex: String
    public var category: AppCategory
    public var recommended: Bool
    public var screenshots: [String]
    public var versions: [AppVersion]

    public var latestVersion: AppVersion? {
        let stable = versions.filter { $0.warning == nil && ($0.channel.isEmpty || $0.channel.lowercased() == "stable" || $0.channel.lowercased() == "release") }
        let pool = stable.isEmpty ? versions : stable
        return pool.max { $0.date < $1.date } ?? versions.first
    }

    public init(key: String, bundleID: String, name: String, developer: String = "",
                subtitle: String = "", description: String = "", iconURL: String = "",
                tintHex: String = "0D9488", category: AppCategory = .other, recommended: Bool = false,
                screenshots: [String] = [], versions: [AppVersion] = []) {
        self.key = key
        self.bundleID = bundleID
        self.name = name
        self.developer = developer
        self.subtitle = subtitle
        self.description = description
        self.iconURL = iconURL
        self.tintHex = tintHex
        self.category = category
        self.recommended = recommended
        self.screenshots = screenshots
        self.versions = versions
    }
}

public struct NewsItem: Codable, Equatable, Identifiable {
    public var id: String { "\(sourceURL)|\(identifier)" }
    public var identifier: String
    public var title: String
    public var caption: String
    public var date: String
    public var imageURL: String
    public var linkURL: String
    public var tintHex: String
    public var sourceName: String
    public var sourceURL: String
    public var appBundleID: String
}

public struct PairingRecord: Codable, Equatable {
    public var identifier: String
    public var hostID: String
    public var udid: String
    public var deviceName: String
    public var rawPlistData: Data

    public init(identifier: String, hostID: String = "", udid: String = "",
                deviceName: String = "", rawPlistData: Data) {
        self.identifier = identifier
        self.hostID = hostID
        self.udid = udid
        self.deviceName = deviceName
        self.rawPlistData = rawPlistData
    }
}
