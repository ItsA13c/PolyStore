import Foundation
import PolyObjC

public struct IPAInspection {
    public let bundleID: String
    public let displayName: String
    public let version: String
    public let extensionCount: Int
    public let hasWatchApp: Bool
    public let detectedJITProfile: String
}

public enum AppSigner {
    /// Inspects an `.ipa` without extracting the full archive.
    public static func inspectIPA(at ipaURL: URL) throws -> IPAInspection {
        let entries = try PSZipArchive.listEntries(at: ipaURL)
        let appPrefix = entries.first(where: { $0.name.hasPrefix("Payload/") && $0.name.contains(".app/") })
            .flatMap { e -> String? in
                let parts = e.name.split(separator: "/")
                guard parts.count >= 2 else { return nil }
                return "\(parts[0])/\(parts[1])/"
            }
        guard let appPrefix else {
            throw NSError(domain: "PolyStore.IPA", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "IPA does not contain a Payload/*.app bundle."])
        }
        let infoData = try PSZipArchive.readEntryNamed(appPrefix + "Info.plist", from: ipaURL)
        let info = (try PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any]) ?? [:]
        let bundleID = (info["CFBundleIdentifier"] as? String) ?? ""
        let name = (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String) ?? "App"
        let version = (info["CFBundleShortVersionString"] as? String) ?? (info["CFBundleVersion"] as? String) ?? ""
        let executable = (info["CFBundleExecutable"] as? String) ?? ""

        let extensions = Set(entries.compactMap { e -> String? in
            guard e.name.hasPrefix(appPrefix + "PlugIns/"),
                  let r = e.name.range(of: ".appex/") else { return nil }
            return String(e.name[..<r.upperBound])
        }).count
        let hasWatch = entries.contains { $0.name.hasPrefix(appPrefix + "Watch/") && $0.name.contains(".app/") }

        var jitProfile = ""
        if !executable.isEmpty, let execData = try? PSZipArchive.readEntryNamed(appPrefix + executable, from: ipaURL) {
            jitProfile = PSMachOSigner.detectJITProfile(in: execData)
        }

        return IPAInspection(
            bundleID: bundleID,
            displayName: name,
            version: version,
            extensionCount: extensions,
            hasWatchApp: hasWatch,
            detectedJITProfile: jitProfile
        )
    }

    /// Generates a LiveContainer handoff URL (for zero-slot execution inside LiveContainer).
    public static func liveContainerInstallURL(for sourceDownloadURL: String) -> URL? {
        var comps = URLComponents()
        comps.scheme = "livecontainer"
        comps.host = "install"
        comps.queryItems = [URLQueryItem(name: "url", value: sourceDownloadURL)]
        return comps.url
    }

    /// Builds a CodeDirectory + SuperBlob using our native Objective-C Mach-O signer.
    public static func buildEmbeddedSignature(
        machOSlice: Data,
        identifier: String,
        teamID: String,
        infoPlistData: Data?,
        entitlements: [String: Any]
    ) -> (superBlob: Data, cdhash: Data)? {
        let infoDigest = infoPlistData.map { PSMachOSigner.sha256($0) }
        let reqBlob = PSMachOSigner.buildRequirementsBlob(forIdentifier: identifier, teamID: teamID.isEmpty ? nil : teamID)
        let reqDigest = PSMachOSigner.sha256(reqBlob)

        var entBlob: Data?
        var entDigest: Data?
        var derBlob: Data?
        var derDigest: Data?

        if !entitlements.isEmpty,
           let xml = try? PropertyListSerialization.data(fromPropertyList: entitlements, format: .xml, options: 0) {
            var fullXML = Data()
            var magic = PSCSMagicEntitlements.bigEndian
            var length = UInt32(8 + xml.count).bigEndian
            withUnsafeBytes(of: &magic) { fullXML.append(contentsOf: $0) }
            withUnsafeBytes(of: &length) { fullXML.append(contentsOf: $0) }
            fullXML.append(xml)
            entBlob = fullXML
            entDigest = PSMachOSigner.sha256(fullXML)

            let derPayload = PSDERCoder.encodeDEREntitlements(entitlements)
            var fullDER = Data()
            var derMagic = PSCSMagicDEREntitlements.bigEndian
            var derLength = UInt32(8 + derPayload.count).bigEndian
            withUnsafeBytes(of: &derMagic) { fullDER.append(contentsOf: $0) }
            withUnsafeBytes(of: &derLength) { fullDER.append(contentsOf: $0) }
            fullDER.append(derPayload)
            derBlob = fullDER
            derDigest = PSMachOSigner.sha256(fullDER)
        }

        guard let cd = PSMachOSigner.buildCodeDirectory(
            forSlice: machOSlice,
            identifier: identifier,
            teamID: teamID,
            infoPlistDigest: infoDigest,
            reqDigest: reqDigest,
            resourcesDigest: nil,
            entitlementsDigest: entDigest,
            derEntitlementsDigest: derDigest,
            flags: 0x0
        ) else { return nil }

        var slots: [NSNumber: Data] = [
            NSNumber(value: 0): cd,
            NSNumber(value: 2): reqBlob
        ]
        if let entBlob { slots[NSNumber(value: 5)] = entBlob }
        if let derBlob { slots[NSNumber(value: 7)] = derBlob }

        let superBlob = PSMachOSigner.buildSuperBlob(withSlots: slots)
        let cdhash = PSMachOSigner.cdhash(forCodeDirectory: cd)
        return (superBlob, cdhash)
    }
}
