import XCTest
@testable import PolyCore
import PolyObjC

final class PolyCoreTests: XCTestCase {

    func testTLV8RoundTripAndFragmentation() {
        let big = Data(repeating: 0xAB, count: 300)
        let encoded = TLV8.encode([
            TLV8.Item(type: 0x01, value: Data([0x06])),
            TLV8.Item(type: 0x03, value: big)
        ])
        let decoded = TLV8.dictionary(encoded)
        XCTAssertEqual(decoded[0x01], Data([0x06]))
        XCTAssertEqual(decoded[0x03], big)
    }

    func testSipHash24OfficialTestVector() {
        let key = Data((0..<16).map { UInt8($0) })
        let msg = Data((0..<15).map { UInt8($0) })
        // Official RFC / SipHash-2-4 test vector for 15-byte message
        XCTAssertEqual(SipHash24.hash(key: key, message: msg), 0xA129CA6149BE45E5)
    }

    func testOPACKRoundTrip() {
        let value: OPACKValue = .dictionary([
            (.string("state"), .int(42)),
            (.string("ok"), .bool(true)),
            (.string("bytes"), .data(Data([1, 2, 3, 4]))),
            (.string("items"), .array([.string("a"), .null, .int(0)]))
        ])
        let encoded = OPACK.encode(value)
        XCTAssertEqual(OPACK.decode(encoded), value)
    }

    func testRemoteXPCFrameRoundTrip() {
        let payload = Data("hello xpc".utf8)
        let frame = RemoteXPCFrame(flags: 0x0201, streamID: 7, body: payload)
        let decoded = RemoteXPCFrame.decode(from: frame.encode())
        XCTAssertEqual(decoded?.frame, frame)
        XCTAssertEqual(decoded?.consumed, 24 + payload.count)
    }

    func testAccountPoolPickBestFailover() {
        let a1 = AppleAccount(id: "", email: "one@example.com", teamID: "T1",
                              quota: AccountQuota(used: 10, max: 10, free: true, sessionOK: true))
        let a2 = AppleAccount(id: "0123456789abcdef", email: "two@example.com", teamID: "T2",
                              quota: AccountQuota(used: 3, max: 10, free: true, sessionOK: true))
        let a3 = AppleAccount(id: "fedcba9876543210", email: "three@example.com", teamID: "T3",
                              quota: AccountQuota(used: 0, max: 10, free: true, sessionOK: false))

        // a1 full, a3 expired -> selects a2
        let picked = AccountPool.pickBest(needed: 1, preferred: a1.id, accounts: [a1, a2, a3])
        XCTAssertEqual(picked?.id, a2.id)

        // All full -> returns nil
        let f1 = AppleAccount(id: "1", email: "a@x.com", teamID: "T1",
                              quota: AccountQuota(used: 10, max: 10, free: true, sessionOK: true))
        XCTAssertNil(AccountPool.pickBest(needed: 1, preferred: "1", accounts: [f1]))

        // Paid beats free even if free has room
        let paid = AppleAccount(id: "p", email: "paid@x.com", teamID: "TP", isFree: false,
                                quota: AccountQuota(used: nil, max: 100, free: false, sessionOK: true))
        XCTAssertEqual(AccountPool.pickBest(needed: 1, preferred: a1.id, accounts: [a1, a2, paid])?.id, "p")
    }

    func testAccountPoolSummary() {
        let a1 = AppleAccount(id: "", email: "one@x.com", teamID: "T1",
                              quota: AccountQuota(used: 4, max: 10, free: true, sessionOK: true))
        let a2 = AppleAccount(id: "a2", email: "two@x.com", teamID: "T2",
                              quota: AccountQuota(used: 10, max: 10, free: true, sessionOK: false))
        let apps = [
            InstalledApp(bundleID: "com.a.T1", name: "A", team: "T1"),
            InstalledApp(bundleID: "com.b.T2", name: "B", team: "T2")
        ]
        let s = AccountPool.summary(accounts: [a1, a2], installed: apps, auto: true)
        XCTAssertEqual(s.accountCount, 2)
        XCTAssertEqual(s.totalUsed, 14)
        XCTAssertEqual(s.totalMax, 20)
        XCTAssertEqual(s.totalLeft, 6)
        XCTAssertEqual(s.needsAuth, 1)
        XCTAssertEqual(s.totalApps, 2)
    }

    func testRefreshAllIsolatedPreservesHealthyAccounts() async {
        var accts = [
            AppleAccount(id: "", email: "one@x.com", teamID: "T1", quota: AccountQuota(used: 2, max: 10, free: true, sessionOK: true)),
            AppleAccount(id: "a2", email: "two@x.com", teamID: "T2", quota: AccountQuota(used: 3, max: 10, free: true, sessionOK: true))
        ]
        let apps = [
            InstalledApp(bundleID: "com.a.T1", name: "A", team: "T1"),
            InstalledApp(bundleID: "com.b.T2", name: "B", team: "T2")
        ]
        let outcome = await AccountPool.refreshAllIsolated(accounts: &accts, apps: apps, activeAccountID: "") { acct, group in
            if acct.id == "" { throw AccountPoolError.sessionEnded("expired") }
            return group.map(\.bundleID)
        }
        XCTAssertEqual(outcome.refreshedBundleIDs, ["com.b.T2"])
        XCTAssertEqual(outcome.expiredAccountIDs, [""])
        XCTAssertEqual(accts[0].isSessionOK, false)
        XCTAssertEqual(accts[1].isSessionOK, true)
    }

    func testCatalogParserAndVersionComparison() throws {
        let json = """
        {
          "name": "Test Source",
          "tintColor": "#5EEAD4",
          "featuredApps": ["com.example.demo"],
          "apps": [{
            "name": "Demo",
            "bundleIdentifier": "com.example.demo",
            "developerName": "Dev",
            "category": "utilities",
            "versions": [{
              "version": "1.2.3",
              "date": "2026-12-20",
              "size": 5000000,
              "downloadURL": "https://example.com/demo.ipa"
            }]
          }],
          "news": [{
            "identifier": "n1",
            "title": "Hello",
            "caption": "World"
          }]
        }
        """.data(using: .utf8)!
        let parsed = try CatalogParser.parseSource(data: json, sourceURL: "https://example.com/source.json")
        XCTAssertEqual(parsed.apps.count, 1)
        XCTAssertEqual(parsed.apps[0].recommended, true)
        XCTAssertEqual(parsed.apps[0].category, .utilities)
        XCTAssertEqual(parsed.news.count, 1)
        XCTAssertEqual(CatalogParser.compareVersions("1.2.3", "1.10.0"), .orderedAscending)
        XCTAssertEqual(CatalogParser.compareVersions("2.0", "1.9.9"), .orderedDescending)
    }

    func testBariStoreImporterNonDestructive() throws {
        let fm = FileManager.default
        let src = fm.temporaryDirectory.appendingPathComponent("bs-src-\(UUID().uuidString)")
        let dst = fm.temporaryDirectory.appendingPathComponent("ps-dst-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: src); try? fm.removeItem(at: dst) }

        try fm.createDirectory(at: src.appendingPathComponent("accounts/0123456789abcdef"), withIntermediateDirectories: true)
        try "TEAM1\nPrimary\nfree\n".write(to: src.appendingPathComponent("team"), atomically: true, encoding: .utf8)
        let plist = try PropertyListSerialization.data(fromPropertyList: ["email": "one@example.com", "first_name": "Alec"], format: .xml, options: 0)
        try plist.write(to: src.appendingPathComponent("account.plist"))
        try "TEAM2\nAlt\nfree\n".write(to: src.appendingPathComponent("accounts/0123456789abcdef/team"), atomically: true, encoding: .utf8)
        try plist.write(to: src.appendingPathComponent("accounts/0123456789abcdef/account.plist"))
        try "[{\"bundle_id\":\"com.test.app.TEAM1\",\"name\":\"Test\",\"version\":\"1.0\",\"team\":\"TEAM1\",\"expires\":1800000000}]"
            .write(to: src.appendingPathComponent("installed.json"), atomically: true, encoding: .utf8)
        try "[{\"url\":\"https://example.com/s.json\",\"name\":\"Example\"}]"
            .write(to: src.appendingPathComponent("sources.json"), atomically: true, encoding: .utf8)

        let storage = PolyStoreStorage(rootURL: dst)
        let result = try BariStoreImporter.importDirectory(from: src, into: storage)
        XCTAssertEqual(result.accountsImported, 2)
        XCTAssertEqual(result.appsImported, 1)
        XCTAssertEqual(result.sourcesImported, 1)
        XCTAssertTrue(fm.fileExists(atPath: src.appendingPathComponent("installed.json").path))
        XCTAssertEqual(storage.loadSettings().oledBlack, true)
        XCTAssertEqual(storage.loadSettings().theme, .dark)
    }

    func testLogRedactor() {
        let input = "Sign-in for alice@example.com team TEAM123 with token=secret123"
        let out = LogRedactor.redact(input, teamIDs: ["TEAM123"])
        XCTAssertFalse(out.contains("alice@example.com"))
        XCTAssertFalse(out.contains("TEAM123"))
        XCTAssertFalse(out.contains("secret123"))
    }

    func testObjCMachOCodeDirectoryAndDER() {
        let fakeSlice = Data(repeating: 0xAA, count: 20_000)
        let built = AppSigner.buildEmbeddedSignature(
            machOSlice: fakeSlice,
            identifier: "com.polystore.test",
            teamID: "ABCDE12345",
            infoPlistData: Data("plist".utf8),
            entitlements: ["application-identifier": "ABCDE12345.com.polystore.test", "get-task-allow": true]
        )
        XCTAssertNotNil(built)
        XCTAssertEqual(built?.cdhash.count, 20)
        XCTAssertGreaterThan(built?.superBlob.count ?? 0, 128)
        XCTAssertEqual(PSMachOSigner.detectJITProfile(in: Data([0xA0, 0x01, 0x3E, 0xD4])), "universal")
        XCTAssertEqual(PSMachOSigner.detectJITProfile(in: Data([0x20, 0x0D, 0x20, 0xD4])), "legacy")
    }

    func testObjCZipRoundTrip() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("zip-src-\(UUID().uuidString)")
        let out = fm.temporaryDirectory.appendingPathComponent("zip-dst-\(UUID().uuidString)")
        let zipURL = fm.temporaryDirectory.appendingPathComponent("test-\(UUID().uuidString).ipa")
        defer {
            try? fm.removeItem(at: dir)
            try? fm.removeItem(at: out)
            try? fm.removeItem(at: zipURL)
        }
        try fm.createDirectory(at: dir.appendingPathComponent("Payload/Demo.app"), withIntermediateDirectories: true)
        let payload = Data("hello polystore zip".utf8)
        try payload.write(to: dir.appendingPathComponent("Payload/Demo.app/test.txt"))
        try PSZipArchive.createArchive(fromDirectory: dir, to: zipURL)
        let readBack = try PSZipArchive.readEntryNamed("Payload/Demo.app/test.txt", from: zipURL)
        XCTAssertEqual(readBack, payload)
        try PSZipArchive.extractArchive(at: zipURL, toDirectory: out)
        XCTAssertEqual(try Data(contentsOf: out.appendingPathComponent("Payload/Demo.app/test.txt")), payload)
    }
}
