import Foundation

public struct ParsedSourcePayload {
    public let sourceName: String
    public let subtitle: String
    public let iconURL: String
    public let tintHex: String
    public let apps: [CatalogApp]
    public let news: [NewsItem]
}

public enum CatalogParser {
    /// Parses AltStore, SideStore, and BariStore JSON source feeds.
    public static func parseSource(data: Data, sourceURL: String) throws -> ParsedSourcePayload {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "PolyStore.Catalog", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Source is not a valid JSON object."])
        }
        let sourceName = (root["name"] as? String) ?? URL(string: sourceURL)?.host ?? sourceURL
        let subtitle = (root["subtitle"] as? String) ?? ""
        let iconURL = (root["iconURL"] as? String) ?? ""
        let tintHex = cleanHex((root["tintColor"] as? String) ?? "0D9488")
        let featuredIDs = Set((root["featuredApps"] as? [String]) ?? [])

        var apps: [CatalogApp] = []
        if let rawApps = root["apps"] as? [[String: Any]] {
            for item in rawApps {
                guard let name = item["name"] as? String,
                      let bundleID = item["bundleIdentifier"] as? String else { continue }
                let key = "\(sourceURL)|\(bundleID)"
                let catRaw = ((item["category"] as? String) ?? "other").lowercased()
                let category = AppCategory(rawValue: catRaw) ?? .other
                let appTint = cleanHex((item["tintColor"] as? String) ?? tintHex)
                let shots = parseScreenshots(item["screenshots"] ?? item["screenshotURLs"])
                var versions: [AppVersion] = []

                if let rawVersions = item["versions"] as? [[String: Any]] {
                    for v in rawVersions {
                        guard let ver = v["version"] as? String,
                              let dl = v["downloadURL"] as? String else { continue }
                        versions.append(AppVersion(
                            version: ver,
                            date: (v["date"] as? String) ?? "",
                            size: (v["size"] as? NSNumber)?.int64Value ?? 0,
                            downloadURL: dl,
                            notes: (v["localizedDescription"] as? String) ?? "",
                            minOS: (v["minOSVersion"] as? String) ?? "",
                            channel: (v["channel"] as? String) ?? "",
                            sourceName: sourceName,
                            sourceURL: sourceURL
                        ))
                    }
                } else if let ver = item["version"] as? String, let dl = item["downloadURL"] as? String {
                    versions.append(AppVersion(
                        version: ver,
                        date: (item["versionDate"] as? String) ?? "",
                        size: (item["size"] as? NSNumber)?.int64Value ?? 0,
                        downloadURL: dl,
                        notes: (item["versionDescription"] as? String) ?? "",
                        sourceName: sourceName,
                        sourceURL: sourceURL
                    ))
                }

                guard !versions.isEmpty else { continue }
                apps.append(CatalogApp(
                    key: key,
                    bundleID: bundleID,
                    name: name,
                    developer: (item["developerName"] as? String) ?? "",
                    subtitle: (item["subtitle"] as? String) ?? "",
                    description: (item["localizedDescription"] as? String) ?? "",
                    iconURL: (item["iconURL"] as? String) ?? "",
                    tintHex: appTint,
                    category: category,
                    recommended: featuredIDs.contains(bundleID) || ((item["featured"] as? Bool) ?? false),
                    screenshots: shots,
                    versions: versions
                ))
            }
        }

        var news: [NewsItem] = []
        if let rawNews = root["news"] as? [[String: Any]] {
            for item in rawNews {
                guard let id = item["identifier"] as? String,
                      let title = item["title"] as? String else { continue }
                news.append(NewsItem(
                    identifier: id,
                    title: title,
                    caption: (item["caption"] as? String) ?? "",
                    date: (item["date"] as? String) ?? "",
                    imageURL: (item["imageURL"] as? String) ?? "",
                    linkURL: (item["url"] as? String) ?? "",
                    tintHex: cleanHex((item["tintColor"] as? String) ?? tintHex),
                    sourceName: sourceName,
                    sourceURL: sourceURL,
                    appBundleID: (item["appID"] as? String) ?? ""
                ))
            }
        }

        return ParsedSourcePayload(
            sourceName: sourceName,
            subtitle: subtitle,
            iconURL: iconURL,
            tintHex: tintHex,
            apps: apps,
            news: news
        )
    }

    public static func compareVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let a = lhs.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        let b = rhs.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av < bv { return .orderedAscending }
            if av > bv { return .orderedDescending }
        }
        return .orderedSame
    }

    private static func cleanHex(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        let hexChars = CharacterSet(charactersIn: "0123456789abcdefABCDEF")
        if trimmed.count == 6 && trimmed.unicodeScalars.allSatisfy({ hexChars.contains($0) }) {
            return trimmed.uppercased()
        }
        return "0D9488"
    }

    private static func parseScreenshots(_ value: Any?) -> [String] {
        if let list = value as? [String] { return list }
        if let dict = value as? [String: Any], let iphone = dict["iphone"] as? [Any] {
            return iphone.compactMap { elem in
                if let s = elem as? String { return s }
                if let d = elem as? [String: Any] { return d["imageURL"] as? String }
                return nil
            }
        }
        if let list = value as? [[String: Any]] {
            return list.compactMap { $0["imageURL"] as? String }
        }
        return []
    }
}
