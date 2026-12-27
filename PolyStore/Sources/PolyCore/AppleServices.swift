import Foundation

public enum AppleServiceError: Error, LocalizedError {
    case httpError(Int, String)
    case wrongPassword(Int, String)
    case unknownAccount(Int)
    case accountLocked(Int)
    case identityRefused(Int, String)
    case sessionEnded(Int, String)
    case noCode(String)
    case anisetteUnavailable
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .httpError(let code, let msg): return "HTTP \(code): \(msg)"
        case .wrongPassword(let code, let msg): return "Apple rejected email or password (\(code)): \(msg)"
        case .unknownAccount(let code): return "Apple does not know this Apple ID (\(code))."
        case .accountLocked(let code): return "Apple locked this account for security reasons (\(code))."
        case .identityRefused(let code, let msg):
            return code == -29004
                ? "Apple refused sign-in identity (-29004). Try again later."
                : "Apple refused sign-in identity (\(code)): \(msg)"
        case .sessionEnded(let code, let msg): return "Session ended (\(code)): \(msg)"
        case .noCode(let msg): return "Could not send verification code: \(msg)"
        case .anisetteUnavailable: return "No Anisette server answered."
        case .invalidResponse: return "Apple returned an unreadable response."
        }
    }
}

public struct AnisetteHeaders {
    public let values: [String: String]
    public let serverURL: String
    public init(values: [String: String], serverURL: String) {
        self.values = values
        self.serverURL = serverURL
    }
}

public actor AnisetteClient {
    public static let defaultServers = [
        "https://ani.iloader.app",
        "https://mac-ani.jkcoxson.com",
        "https://ani.sidestore.io",
        "https://ani.sidestore.app"
    ]

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func fetchHeaders(preferredServer: String = "", customServers: [String] = []) async throws -> AnisetteHeaders {
        var candidates: [String] = []
        if !preferredServer.isEmpty { candidates.append(preferredServer) }
        candidates.append(contentsOf: customServers.filter { !$0.isEmpty })
        candidates.append(contentsOf: Self.defaultServers)

        var seen = Set<String>()
        for server in candidates where seen.insert(server).inserted {
            guard let url = URL(string: server) else { continue }
            var req = URLRequest(url: url, timeoutInterval: 12)
            req.httpMethod = "GET"
            req.setValue("PolyStore/2.0", forHTTPHeaderField: "User-Agent")
            do {
                let (data, resp) = try await session.data(for: req)
                guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                      let dict = try JSONSerialization.jsonObject(with: data) as? [String: String],
                      dict["X-Apple-I-MD"] != nil else { continue }
                return AnisetteHeaders(values: dict, serverURL: server)
            } catch {
                continue
            }
        }
        throw AppleServiceError.anisetteUnavailable
    }
}

public enum GSAConstants {
    public static let urlBag = "https://gsa.apple.com/grandslam/GsService2/lookup"
    public static let mismatchCode = -29004
    public static let maxIdentityRetries = 20
    public static let clientHeaders: [String: String] = [
        "X-Apple-I-Client-Bundle-Id": "com.polystore.ios",
        "X-Apple-Client-App-Name": "PolyStore"
    ]
}

public struct DeveloperTeam: Equatable {
    public let id: String
    public let name: String
    public let kind: String
    public let isFree: Bool
}

public actor DeveloperPortalClient {
    private static let endpoint = "https://developerservices2.apple.com/services/QH65B2"
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func postPlist(
        action: String,
        body: [String: Any],
        adsid: String,
        xcodeToken: String,
        anisette: AnisetteHeaders
    ) async throws -> [String: Any] {
        guard let url = URL(string: "\(Self.endpoint)/\(action).action") else {
            throw AppleServiceError.invalidResponse
        }
        var payload = body
        payload["clientId"] = "XABBG36SBA"
        payload["protocolVersion"] = "QH65B2"
        payload["requestId"] = UUID().uuidString.uppercased()
        payload["userLocale"] = ["en_US"]

        let xmlData = try PropertyListSerialization.data(fromPropertyList: payload, format: .xml, options: 0)
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.httpMethod = "POST"
        req.httpBody = xmlData
        req.setValue("text/x-xml-plist", forHTTPHeaderField: "Content-Type")
        req.setValue("text/x-xml-plist", forHTTPHeaderField: "Accept")
        req.setValue("Xcode", forHTTPHeaderField: "User-Agent")
        req.setValue(xcodeToken, forHTTPHeaderField: "X-Apple-GS-Token")
        req.setValue(adsid, forHTTPHeaderField: "X-Apple-I-Identity-Id")
        for (k, v) in anisette.values { req.setValue(v, forHTTPHeaderField: k) }

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw AppleServiceError.invalidResponse }
        if http.statusCode == 401 {
            throw AppleServiceError.sessionEnded(401, "Unauthorized")
        }
        guard let dict = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw AppleServiceError.invalidResponse
        }
        let code = (dict["resultCode"] as? Int) ?? 0
        if code == 1100 {
            let msg = (dict["userString"] as? String) ?? "Your session has expired."
            throw AppleServiceError.sessionEnded(code, msg)
        }
        if code != 0 {
            let msg = (dict["userString"] as? String) ?? (dict["resultString"] as? String) ?? "Apple error \(code)"
            throw AppleServiceError.httpError(code, msg)
        }
        return dict
    }

    public func listTeams(adsid: String, token: String, anisette: AnisetteHeaders) async throws -> [DeveloperTeam] {
        let dict = try await postPlist(action: "listTeams", body: [:], adsid: adsid, xcodeToken: token, anisette: anisette)
        let raw = (dict["teams"] as? [[String: Any]]) ?? []
        return raw.compactMap { item in
            guard let id = item["teamId"] as? String else { return nil }
            let name = (item["name"] as? String) ?? id
            let kind = (item["type"] as? String) ?? "Individual"
            let memberships = (item["memberships"] as? [[String: Any]]) ?? []
            let isFree = memberships.contains { (($0["name"] as? String) ?? "").lowercased().contains("free") }
            return DeveloperTeam(id: id, name: name, kind: kind, isFree: isFree)
        }
    }

    public func listAppIDs(teamID: String, adsid: String, token: String, anisette: AnisetteHeaders) async throws -> [AppIDRecord] {
        let dict = try await postPlist(
            action: "ios/listAppIds",
            body: ["teamId": teamID],
            adsid: adsid,
            xcodeToken: token,
            anisette: anisette
        )
        let raw = (dict["appIds"] as? [[String: Any]]) ?? []
        return raw.compactMap { item in
            guard let id = item["appIdId"] as? String,
                  let identifier = item["identifier"] as? String else { return nil }
            let name = (item["name"] as? String) ?? identifier
            let expires = item["expirationDate"] as? Date
            return AppIDRecord(appIdId: id, identifier: identifier, name: name, expires: expires)
        }
    }

    public func mapGSACode(_ code: Int, message: String) -> AppleServiceError {
        switch code {
        case -20970: return .unknownAccount(code)
        case -20101, -22406: return .wrongPassword(code, message)
        case -20209: return .accountLocked(code)
        case -80045, -80046, -23782, -22410, GSAConstants.mismatchCode:
            return .identityRefused(code, message)
        default: return .httpError(code, message)
        }
    }
}
