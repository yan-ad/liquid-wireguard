import Foundation

extension FileManager {
    static var liquidAppSupportURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        let dir = base.appendingPathComponent("Liquid WireGuard", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return dir
    }

    static var tunnelsDirectoryURL: URL {
        let dir = liquidAppSupportURL.appendingPathComponent("tunnels", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return dir
    }

    static var logFileURL: URL? {
        return liquidAppSupportURL.appendingPathComponent("app-log.bin")
    }
}
