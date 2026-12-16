import Testing
import Foundation
@testable import OnePasshole

/// Covers `OPVaultSession.derivedNativeMasterKey()` — the key that stands in for
/// 1passhole's own master password when an OPVault connection is the primary vault.
/// It must be deterministic (same OPVault password → same key every unlock) and unique
/// per vault (different OPVault key material → different key).
struct OPVaultServiceTests {
    private func makeSession(masterEnc: Data, masterMac: Data, overviewEnc: Data, overviewMac: Data) -> OPVaultSession {
        OPVaultSession(
            connectionID: UUID(),
            folderURL: URL(fileURLWithPath: "/tmp/not-a-real-vault"),
            profileDir: URL(fileURLWithPath: "/tmp/not-a-real-vault/default"),
            masterEnc: masterEnc,
            masterMac: masterMac,
            overviewEnc: overviewEnc,
            overviewMac: overviewMac
        )
    }

    @Test func derivedKeyIsDeterministic() {
        let masterEnc = Data(repeating: 0x01, count: 32)
        let masterMac = Data(repeating: 0x02, count: 32)
        let overviewEnc = Data(repeating: 0x03, count: 32)
        let overviewMac = Data(repeating: 0x04, count: 32)

        let key1 = makeSession(masterEnc: masterEnc, masterMac: masterMac, overviewEnc: overviewEnc, overviewMac: overviewMac).derivedNativeMasterKey()
        let key2 = makeSession(masterEnc: masterEnc, masterMac: masterMac, overviewEnc: overviewEnc, overviewMac: overviewMac).derivedNativeMasterKey()

        #expect(key1.data == key2.data)
        #expect(key1.data.count == 32)
    }

    @Test func derivedKeyDiffersPerVault() {
        let keyA = makeSession(
            masterEnc: Data(repeating: 0x01, count: 32),
            masterMac: Data(repeating: 0x02, count: 32),
            overviewEnc: Data(repeating: 0x03, count: 32),
            overviewMac: Data(repeating: 0x04, count: 32)
        ).derivedNativeMasterKey()

        let keyB = makeSession(
            masterEnc: Data(repeating: 0xAA, count: 32),
            masterMac: Data(repeating: 0xBB, count: 32),
            overviewEnc: Data(repeating: 0xCC, count: 32),
            overviewMac: Data(repeating: 0xDD, count: 32)
        ).derivedNativeMasterKey()

        #expect(keyA.data != keyB.data)
    }
}

extension OPVaultServiceTests {
    @Test func encryptedSearchIndexTracksBandChanges() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = OPVaultSession(connectionID: UUID(), folderURL: root, profileDir: root,
                                     masterEnc: Data(repeating: 1, count: 32), masterMac: Data(repeating: 2, count: 32),
                                     overviewEnc: Data(repeating: 3, count: 32), overviewMac: Data(repeating: 4, count: 32))
        let payload = ItemPayload(fields: [], notes: "unique search text")
        let item = try OPVaultService.createItem(session: session, title: "Example", type: .login, payload: payload)
        let cold = await OPVaultSearchIndex.load(session: session, cacheRoot: root)
        #expect(cold.first?.searchableText.contains("unique search text") == true)
        let cache = root.appending(path: "com.1passhole.osx/Search/v1/\(session.connectionID)/\(item.uuid.prefix(1)).index")
        let bytes = try Data(contentsOf: cache)
        #expect(bytes.range(of: Data("unique search text".utf8)) == nil)
        let warm = await OPVaultSearchIndex.load(session: session, cacheRoot: root)
        #expect(warm == cold)
        #expect(try Data(contentsOf: cache) == bytes)
        try Data("broken".utf8).write(to: cache)
        let repaired = await OPVaultSearchIndex.load(session: session, cacheRoot: root)
        #expect(repaired == cold)
        #expect(try Data(contentsOf: cache).count > 6)
        try OPVaultService.updateItem(session: session, uuid: item.uuid, title: "Changed", payload: payload)
        let edited = await OPVaultSearchIndex.load(session: session, cacheRoot: root)
        #expect(edited.first?.summary.title == "Changed")
        try OPVaultService.trashItem(session: session, uuid: item.uuid)
        let removed = await OPVaultSearchIndex.load(session: session, cacheRoot: root)
        #expect(removed.isEmpty)
    }
}
