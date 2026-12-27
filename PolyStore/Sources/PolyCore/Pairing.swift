import Foundation
import PolyObjC

public enum PairingError: Error, LocalizedError {
    case invalidPlist
    case missingFields
    public var errorDescription: String? {
        switch self {
        case .invalidPlist: return "This file is not a valid pairing record."
        case .missingFields: return "Pairing record is missing required keys."
        }
    }
}

public enum PairingManager {
    private static let fileName = "pairing.plist"

    /// Parses and validates a RemotePairing / lockdown pairing plist (compatible with BariStore, SideStore, StikDebug, idevice).
    public static func parse(plistData: Data) throws -> PairingRecord {
        guard let dict = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any] else {
            throw PairingError.invalidPlist
        }
        let identifier = (dict["identifier"] as? String)
            ?? (dict["SystemBUID"] as? String)
            ?? (dict["HostID"] as? String)
            ?? ""
        let hostID = (dict["HostID"] as? String) ?? ""
        let udid = (dict["UDID"] as? String) ?? (dict["udid"] as? String) ?? ""
        let name = (dict["DeviceName"] as? String) ?? (dict["deviceName"] as? String) ?? PSDeviceInfo.deviceName()

        guard !identifier.isEmpty || dict["RootCertificate"] != nil || dict["private_key"] != nil else {
            throw PairingError.missingFields
        }
        return PairingRecord(identifier: identifier, hostID: hostID, udid: udid, deviceName: name, rawPlistData: plistData)
    }

    public static func load(from storage: PolyStoreStorage) -> PairingRecord? {
        let url = storage.url(for: fileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? parse(plistData: data)
    }

    public static func save(_ record: PairingRecord, to storage: PolyStoreStorage) throws {
        try storage.writePrivate(record.rawPlistData, to: storage.url(for: fileName))
    }

    public static func isLoopbackVPNActive() -> Bool {
        PSDeviceInfo.isLoopbackVPNConnected()
    }

    public static func wifiIPv4() -> String? {
        PSDeviceInfo.wifiIPv4Address()
    }
}
