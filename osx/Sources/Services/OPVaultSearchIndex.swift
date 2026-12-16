import CryptoKit
import Foundation

struct SearchableEntry: Codable, Equatable, Sendable {
    let summary: OPVaultItemSummary
    let searchableText: String
    let usernamePreview: String?
}

/// Cache one encrypted index per band outside the synced vault. Authenticate the
/// exact bytes used to build it, even when sync preserves file size and mtime.
enum OPVaultSearchIndex {
    nonisolated static func load(session: OPVaultSession, cacheRoot: URL = .cachesDirectory) async -> [SearchableEntry] {
        let directory = cacheRoot.appending(path: "com.1passhole.osx/Search/v1/\(session.connectionID)")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        let key = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: session.masterEnc + session.masterMac + session.overviewEnc + session.overviewMac),
            info: Data("1passhole-search-v1/\(session.connectionID)".utf8),
            outputByteCount: 32
        )
        var entries: [SearchableEntry] = []
        for letter in OPVaultFileStore.bandLetters {
            guard !Task.isCancelled else { return [] }
            let source = OPVaultFileStore.bandURL(profileDir: session.profileDir, letter: letter)
            guard let data = try? Data(contentsOf: source) else { continue }
            let url = directory.appending(path: "\(letter).index")
            let digest = Data(SHA256.hash(data: data))
            if let encrypted = try? Data(contentsOf: url),
               let box = try? AES.GCM.SealedBox(combined: encrypted),
               let plain = try? AES.GCM.open(box, using: key, authenticating: digest),
               let cached = try? JSONDecoder().decode([SearchableEntry].self, from: plain) {
                entries += cached
                continue
            }

            var band: [SearchableEntry] = []
            for item in OPVaultFileStore.decodeBand(data).values {
                guard !Task.isCancelled else { return [] }
                guard item.trashed != true,
                      let summary = OPVaultService.summary(session: session, item: item) else { continue }
                let payload = try? OPVaultService.decryptPayload(session: session, item: item)
                let text = payload.map { summary.title + " " + $0.nonSecretSearchableText } ?? summary.title
                band.append(SearchableEntry(summary: summary, searchableText: text, usernamePreview: payload?.usernamePreview))
            }
            entries += band
            // A missing, damaged, or unwritable cache must never prevent vault access.
            if !Task.isCancelled, let plain = try? JSONEncoder().encode(band),
               let encrypted = try? AES.GCM.seal(plain, using: key, authenticating: digest).combined {
                try? encrypted.write(to: url, options: .atomic)
            }
        }
        return entries
    }
}
