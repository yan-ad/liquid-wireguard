import Foundation

enum ZipArchiveError: WireGuardAppError {
    case cantOpenInputZipFile
    case cantOpenOutputZipFileForWriting
    case badArchive
    case noTunnelsInZipArchive

    var alertText: AlertText {
        switch self {
        case .cantOpenInputZipFile:
            return (tr("alertCantOpenInputZipFileTitle"), tr("alertCantOpenInputZipFileMessage"))
        case .cantOpenOutputZipFileForWriting:
            return (tr("alertCantOpenOutputZipFileForWritingTitle"), tr("alertCantOpenOutputZipFileForWritingMessage"))
        case .badArchive:
            return (tr("alertBadArchiveTitle"), tr("alertBadArchiveMessage"))
        case .noTunnelsInZipArchive:
            return (tr("alertNoTunnelsInImportedZipArchiveTitle"), tr("alertNoTunnelsInImportedZipArchiveMessage"))
        }
    }
}

enum ZipArchive {
    static func archive(inputs: [(fileName: String, contents: Data)], to destinationURL: URL) throws {
        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory.appendingPathComponent("lwg-zip-export-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: stagingDir) }

        var relativeNames: [String] = []
        for input in inputs {
            let safeName = URL(fileURLWithPath: input.fileName).lastPathComponent
            let fileURL = stagingDir.appendingPathComponent(safeName)
            try input.contents.write(to: fileURL, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            relativeNames.append(safeName)
        }

        if fm.fileExists(atPath: destinationURL.path) {
            try? fm.removeItem(at: destinationURL)
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = stagingDir
        process.arguments = ["-q", destinationURL.path] + relativeNames
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            throw ZipArchiveError.cantOpenOutputZipFileForWriting
        }
        guard process.terminationStatus == 0 else {
            throw ZipArchiveError.cantOpenOutputZipFileForWriting
        }
    }

    static func unarchive(url: URL, requiredFileExtensions: [String]) throws -> [(fileBaseName: String, contents: Data)] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else {
            throw ZipArchiveError.cantOpenInputZipFile
        }

        let extractDir = fm.temporaryDirectory.appendingPathComponent("lwg-zip-import-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: extractDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: extractDir) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-qq", "-o", url.path, "-d", extractDir.path]
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            throw ZipArchiveError.cantOpenInputZipFile
        }
        guard process.terminationStatus == 0 else {
            throw ZipArchiveError.badArchive
        }

        let allowed = Set(requiredFileExtensions.map { $0.lowercased() })
        guard let enumerator = fm.enumerator(at: extractDir, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else {
            throw ZipArchiveError.badArchive
        }

        var results: [(fileBaseName: String, contents: Data)] = []
        for case let fileURL as URL in enumerator {
            guard (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
                continue
            }
            if allowed.contains(fileURL.pathExtension.lowercased()),
               let data = try? Data(contentsOf: fileURL) {
                results.append((
                    fileBaseName: fileURL.deletingPathExtension().lastPathComponent,
                    contents: data
                ))
            }
        }
        return results
    }
}
