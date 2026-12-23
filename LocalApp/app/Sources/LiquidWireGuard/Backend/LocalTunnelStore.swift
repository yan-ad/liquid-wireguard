import Foundation

struct StoredTunnelRecord: Codable, Equatable {
    let id: String
    var name: String
    var onDemandOption: ActivateOnDemandOption
    var isOnDemandEnabled: Bool
}

private struct StoredTunnelIndex: Codable {
    var records: [StoredTunnelRecord]
}

final class LocalTunnelStore {
    static let shared = LocalTunnelStore()

    private let fm = FileManager.default
    private let tunnelsDir: URL
    private let indexURL: URL
    private let lock = NSLock()

    init(directory: URL = FileManager.tunnelsDirectoryURL) {
        self.tunnelsDir = directory
        self.indexURL = directory.appendingPathComponent("index.json")
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    func loadAll() -> [(record: StoredTunnelRecord, configuration: TunnelConfiguration)] {
        lock.lock()
        defer { lock.unlock() }

        let index = readIndexLocked()
        var loaded: [(StoredTunnelRecord, TunnelConfiguration)] = []
        var validRecords: [StoredTunnelRecord] = []

        for record in index.records {
            let confURL = confFileURL(forID: record.id)
            guard let raw = try? String(contentsOf: confURL, encoding: .utf8),
                  let config = try? TunnelConfiguration(fromWgQuickConfig: raw, called: record.name) else {
                continue
            }
            validRecords.append(record)
            loaded.append((record, config))
        }

        if validRecords.count != index.records.count {
            try? writeIndexLocked(StoredTunnelIndex(records: validRecords))
        }

        return loaded
    }

    func saveNew(configuration: TunnelConfiguration, onDemandOption: ActivateOnDemandOption, isOnDemandEnabled: Bool) throws -> StoredTunnelRecord {
        lock.lock()
        defer { lock.unlock() }

        let name = configuration.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var index = readIndexLocked()
        let record = StoredTunnelRecord(
            id: UUID().uuidString,
            name: name,
            onDemandOption: onDemandOption,
            isOnDemandEnabled: isOnDemandEnabled
        )
        try writeConfLocked(configuration.asWgQuickConfig(), id: record.id)
        index.records.append(record)
        try writeIndexLocked(index)
        return record
    }

    func update(recordID: String, configuration: TunnelConfiguration, onDemandOption: ActivateOnDemandOption, isOnDemandEnabled: Bool) throws -> StoredTunnelRecord {
        lock.lock()
        defer { lock.unlock() }

        var index = readIndexLocked()
        let name = configuration.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        try writeConfLocked(configuration.asWgQuickConfig(), id: recordID)

        if let idx = index.records.firstIndex(where: { $0.id == recordID }) {
            index.records[idx].name = name
            index.records[idx].onDemandOption = onDemandOption
            index.records[idx].isOnDemandEnabled = isOnDemandEnabled
            try writeIndexLocked(index)
            return index.records[idx]
        }

        let record = StoredTunnelRecord(
            id: recordID,
            name: name,
            onDemandOption: onDemandOption,
            isOnDemandEnabled: isOnDemandEnabled
        )
        index.records.append(record)
        try writeIndexLocked(index)
        return record
    }

    func updateOnDemand(recordID: String, isEnabled: Bool) throws {
        lock.lock()
        defer { lock.unlock() }

        var index = readIndexLocked()
        guard let idx = index.records.firstIndex(where: { $0.id == recordID }) else { return }
        index.records[idx].isOnDemandEnabled = isEnabled
        try writeIndexLocked(index)
    }

    func delete(recordID: String) throws {
        lock.lock()
        defer { lock.unlock() }

        var index = readIndexLocked()
        index.records.removeAll { $0.id == recordID }
        try writeIndexLocked(index)
        let confURL = confFileURL(forID: recordID)
        if fm.fileExists(atPath: confURL.path) {
            try fm.removeItem(at: confURL)
        }
    }

    private func confFileURL(forID id: String) -> URL {
        tunnelsDir.appendingPathComponent("\(id).conf")
    }

    private func writeConfLocked(_ content: String, id: String) throws {
        let url = confFileURL(forID: id)
        try content.write(to: url, atomically: true, encoding: .utf8)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func readIndexLocked() -> StoredTunnelIndex {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode(StoredTunnelIndex.self, from: data) else {
            return StoredTunnelIndex(records: [])
        }
        return decoded
    }

    private func writeIndexLocked(_ index: StoredTunnelIndex) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(index)
        try data.write(to: indexURL, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: indexURL.path)
    }
}
