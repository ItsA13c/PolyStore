import Foundation
import Security

public enum CertificateError: Error, LocalizedError {
    case invalidProfile
    case invalidP12(OSStatus)
    public var errorDescription: String? {
        switch self {
        case .invalidProfile: return "Could not read provisioning profile plist."
        case .invalidP12(let status): return "Could not open .p12 certificate (status \(status))."
        }
    }
}

public struct ParsedProvisioningProfile {
    public let name: String
    public let teamID: String
    public let teamName: String
    public let appID: String
    public let expirationDate: Date
    public let entitlements: [String: Any]
    public let supportsIncreasedMemory: Bool
}

public enum CertificateManager {
    /// Extracts the embedded XML plist from a DER/CMS-wrapped `.mobileprovision` file.
    public static func parseProvisioningProfile(data: Data) throws -> ParsedProvisioningProfile {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), range: start.lowerBound..<data.endIndex) else {
            throw CertificateError.invalidProfile
        }
        let xml = data[start.lowerBound..<end.upperBound]
        guard let dict = try PropertyListSerialization.propertyList(from: xml, format: nil) as? [String: Any] else {
            throw CertificateError.invalidProfile
        }
        let name = (dict["Name"] as? String) ?? "Profile"
        let teamIDs = (dict["TeamIdentifier"] as? [String]) ?? []
        let teamID = teamIDs.first ?? ""
        let teamName = (dict["TeamName"] as? String) ?? teamID
        let expires = (dict["ExpirationDate"] as? Date) ?? Date().addingTimeInterval(365 * 86_400)
        let ents = (dict["Entitlements"] as? [String: Any]) ?? [:]
        let appID = (ents["application-identifier"] as? String) ?? ""
        let increasedMem = (ents["com.apple.developer.kernel.increased-memory-limit"] as? Bool) ?? false
        return ParsedProvisioningProfile(
            name: name,
            teamID: teamID,
            teamName: teamName,
            appID: appID,
            expirationDate: expires,
            entitlements: ents,
            supportsIncreasedMemory: increasedMem
        )
    }

    /// Validates a PKCS#12 (`.p12` / `.bscert`) container password using Security.framework.
    public static func validatePKCS12(data: Data, password: String) throws -> String {
        let options: [String: Any] = [kSecImportExportPassphrase as String: password]
        var items: CFArray?
        let status = SecPKCS12Import(data as CFData, options as CFDictionary, &items)
        guard status == errSecSuccess,
              let list = items as? [[String: Any]],
              let first = list.first else {
            throw CertificateError.invalidP12(status)
        }
        if let identityRef = first[kSecImportItemIdentity as String] {
            let identity = identityRef as! SecIdentity
            var cert: SecCertificate?
            if SecIdentityCopyCertificate(identity, &cert) == errSecSuccess, let cert {
                let der = SecCertificateCopyData(cert) as Data
                return Data(PolyCrypto.sha256(der)).prefix(8).map { String(format: "%02X", $0) }.joined()
            }
        }
        return UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16).uppercased()
    }
}
