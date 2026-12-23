import AppKit
import Darwin
import Foundation

struct DaemonHealthResponse: Decodable, Sendable {
    let ok: Bool
    let version: String
    let wgGoVersion: String
    let pid: Int

    enum CodingKeys: String, CodingKey {
        case ok
        case version
        case wgGoVersion = "wg_go_version"
        case pid
    }
}

struct DaemonStatusResponse: Decodable, Sendable, Equatable {
    let active: Bool
    let tunnelName: String?
    let interfaceName: String?
    let startedAt: String?
    let uapi: String?
    let wgGoVersion: String

    enum CodingKeys: String, CodingKey {
        case active
        case tunnelName = "tunnel_name"
        case interfaceName = "interface_name"
        case startedAt = "started_at"
        case uapi
        case wgGoVersion = "wg_go_version"
    }
}

struct DaemonLogEntry: Decodable, Sendable, Identifiable {
    let seq: UInt64
    let timestamp: String
    let level: String
    let message: String

    var id: UInt64 { seq }
}

private struct DaemonLogsResponse: Decodable {
    let entries: [DaemonLogEntry]
}

private struct DaemonErrorResponse: Decodable {
    let error: String
}

private struct DaemonUpRequest: Encodable {
    let name: String
    let config: String
}

enum LocalDaemonError: LocalizedError {
    case daemonUnavailable(String)
    case invalidResponse(String)
    case remoteError(String)
    case installerNotFound

    var errorDescription: String? {
        switch self {
        case .daemonUnavailable(let detail):
            return "Liquid WireGuard Helper Daemon is not running (\(detail)). Click \"Install Helper Daemon\" to set it up."
        case .invalidResponse(let detail):
            return "Invalid response from Liquid WireGuard Helper Daemon: \(detail)"
        case .remoteError(let message):
            return message
        case .installerNotFound:
            return "Bundled daemon binary was not found inside Liquid WireGuard.app."
        }
    }
}

final class LocalDaemonClient: @unchecked Sendable {
    static let shared = LocalDaemonClient()
    static let defaultSocketPath = "/var/run/liquid-wireguard/control.sock"

    let socketPath: String
    private let queue = DispatchQueue(label: "com.liquidwireguard.daemon-client", qos: .userInitiated, attributes: .concurrent)

    init(socketPath: String = LocalDaemonClient.defaultSocketPath) {
        self.socketPath = socketPath
    }

    func health() async throws -> DaemonHealthResponse {
        let data = try await sendRequest(method: "GET", path: "/v1/health", body: nil, timeoutSeconds: 3)
        return try JSONDecoder().decode(DaemonHealthResponse.self, from: data)
    }

    func status() async throws -> DaemonStatusResponse {
        let data = try await sendRequest(method: "GET", path: "/v1/status", body: nil, timeoutSeconds: 3)
        return try JSONDecoder().decode(DaemonStatusResponse.self, from: data)
    }

    func up(name: String, config: String) async throws -> DaemonStatusResponse {
        let payload = try JSONEncoder().encode(DaemonUpRequest(name: name, config: config))
        let data = try await sendRequest(method: "POST", path: "/v1/up", body: payload, timeoutSeconds: 20)
        return try JSONDecoder().decode(DaemonStatusResponse.self, from: data)
    }

    func down() async throws -> DaemonStatusResponse {
        let data = try await sendRequest(method: "POST", path: "/v1/down", body: nil, timeoutSeconds: 10)
        return try JSONDecoder().decode(DaemonStatusResponse.self, from: data)
    }

    func logs(since seq: UInt64 = 0) async throws -> [DaemonLogEntry] {
        let data = try await sendRequest(method: "GET", path: "/v1/logs?since=\(seq)", body: nil, timeoutSeconds: 3)
        return try JSONDecoder().decode(DaemonLogsResponse.self, from: data).entries
    }

    private func sendRequest(method: String, path: String, body: Data?, timeoutSeconds: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [socketPath] in
                do {
                    let data = try Self.performUnixHTTPRequest(
                        socketPath: socketPath,
                        method: method,
                        path: path,
                        body: body,
                        timeoutSeconds: timeoutSeconds
                    )
                    continuation.resume(returning: data)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func performUnixHTTPRequest(
        socketPath: String,
        method: String,
        path: String,
        body: Data?,
        timeoutSeconds: Int
    ) throws -> Data {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw LocalDaemonError.daemonUnavailable(String(cString: strerror(errno)))
        }
        defer { close(fd) }

        var timeout = timeval(tv_sec: timeoutSeconds, tv_usec: 0)
        _ = withUnsafePointer(to: &timeout) {
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, $0, socklen_t(MemoryLayout<timeval>.size))
        }
        _ = withUnsafePointer(to: &timeout) {
            setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, $0, socklen_t(MemoryLayout<timeval>.size))
        }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        guard pathBytes.count < maxLen else {
            throw LocalDaemonError.daemonUnavailable("socket path too long")
        }
        withUnsafeMutableBytes(of: &addr.sun_path) { rawPtr in
            rawPtr.initializeMemory(as: UInt8.self, repeating: 0)
            for (idx, byte) in pathBytes.enumerated() {
                rawPtr[idx] = byte
            }
        }

        let addrLen = socklen_t(MemoryLayout<sockaddr_un>.size)
        let connectResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.connect(fd, sockPtr, addrLen)
            }
        }
        guard connectResult == 0 else {
            throw LocalDaemonError.daemonUnavailable(String(cString: strerror(errno)))
        }

        var header = "\(method) \(path) HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n"
        if let body = body {
            header += "Content-Type: application/json\r\nContent-Length: \(body.count)\r\n"
        }
        header += "\r\n"

        var requestData = Data(header.utf8)
        if let body = body {
            requestData.append(body)
        }

        try writeAll(fd: fd, data: requestData)

        let rawResponse = try readAll(fd: fd)
        let separator = Data("\r\n\r\n".utf8)
        guard let splitRange = rawResponse.range(of: separator) else {
            throw LocalDaemonError.invalidResponse("missing HTTP header terminator")
        }

        let headerData = rawResponse[..<splitRange.lowerBound]
        var bodyData = Data(rawResponse[splitRange.upperBound...])

        guard let headerString = String(data: headerData, encoding: .utf8) else {
            throw LocalDaemonError.invalidResponse("non-UTF8 HTTP headers")
        }
        let headerLines = headerString.components(separatedBy: "\r\n")
        guard let statusLine = headerLines.first else {
            throw LocalDaemonError.invalidResponse("empty HTTP status line")
        }
        let statusParts = statusLine.split(separator: " ")
        guard statusParts.count >= 2, let statusCode = Int(statusParts[1]) else {
            throw LocalDaemonError.invalidResponse("malformed status line: \(statusLine)")
        }

        let isChunked = headerLines.contains { line in
            line.lowercased().hasPrefix("transfer-encoding:") && line.lowercased().contains("chunked")
        }
        if isChunked {
            bodyData = decodeChunkedBody(bodyData)
        }

        if statusCode >= 400 {
            if let errObj = try? JSONDecoder().decode(DaemonErrorResponse.self, from: bodyData) {
                throw LocalDaemonError.remoteError(errObj.error)
            }
            let rawText = String(data: bodyData, encoding: .utf8) ?? "HTTP \(statusCode)"
            throw LocalDaemonError.remoteError(rawText.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        return bodyData
    }

    private static func writeAll(fd: Int32, data: Data) throws {
        try data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var totalWritten = 0
            while totalWritten < data.count {
                let n = Darwin.write(fd, base.advanced(by: totalWritten), data.count - totalWritten)
                if n <= 0 {
                    if errno == EINTR { continue }
                    throw LocalDaemonError.daemonUnavailable(String(cString: strerror(errno)))
                }
                totalWritten += n
            }
        }
    }

    private static func readAll(fd: Int32) throws -> Data {
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 16384)
        while true {
            let n = Darwin.read(fd, &buffer, buffer.count)
            if n > 0 {
                result.append(buffer, count: n)
            } else if n == 0 {
                break
            } else {
                if errno == EINTR { continue }
                throw LocalDaemonError.daemonUnavailable(String(cString: strerror(errno)))
            }
        }
        return result
    }

    private static func decodeChunkedBody(_ data: Data) -> Data {
        var output = Data()
        var idx = data.startIndex
        let crlf = Data("\r\n".utf8)
        while idx < data.endIndex {
            guard let lineEnd = data.range(of: crlf, in: idx..<data.endIndex) else { break }
            let sizeStr = String(data: data[idx..<lineEnd.lowerBound], encoding: .utf8)?
                .split(separator: ";").first
                .map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
            guard let chunkSize = Int(sizeStr, radix: 16), chunkSize > 0 else { break }
            let chunkStart = lineEnd.upperBound
            let chunkEnd = chunkStart + chunkSize
            guard chunkEnd <= data.endIndex else { break }
            output.append(data[chunkStart..<chunkEnd])
            idx = chunkEnd + 2
        }
        return output
    }
}

enum DaemonInstaller {
    static let installedDaemonPath = "/Library/PrivilegedHelperTools/liquid-wg-daemon"
    static let launchDaemonPlistPath = "/Library/LaunchDaemons/com.liquidwireguard.daemon.plist"
    static let launchDaemonLabel = "com.liquidwireguard.daemon"

    static func bundledDaemonBinaryURL() -> URL? {
        let fm = FileManager.default
        if let bundleHelpers = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Helpers/liquid-wg-daemon", isDirectory: false) as URL?,
           fm.isExecutableFile(atPath: bundleHelpers.path) {
            return bundleHelpers
        }
        // Fallback for running directly via `swift run` during development
        let cwdCandidate = URL(fileURLWithPath: fm.currentDirectoryPath)
            .appendingPathComponent("LocalApp/build/liquid-wg-daemon")
        if fm.isExecutableFile(atPath: cwdCandidate.path) {
            return cwdCandidate
        }
        return nil
    }

    static func installAndStartWithAdminPrompt() async throws {
        guard let daemonURL = bundledDaemonBinaryURL() else {
            throw LocalDaemonError.installerNotFound
        }

        let uid = getuid()
        let gid = getgid()

        let plistContent = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(launchDaemonLabel)</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(installedDaemonPath)</string>
                <string>-socket</string>
                <string>\(LocalDaemonClient.defaultSocketPath)</string>
                <string>-uid</string>
                <string>\(uid)</string>
                <string>-gid</string>
                <string>\(gid)</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>KeepAlive</key>
            <true/>
            <key>StandardOutPath</key>
            <string>/var/log/liquid-wireguard.log</string>
            <key>StandardErrorPath</key>
            <string>/var/log/liquid-wireguard.log</string>
        </dict>
        </plist>
        """

        let tempPlist = FileManager.default.temporaryDirectory
            .appendingPathComponent("com.liquidwireguard.daemon-\(UUID().uuidString).plist")
        try plistContent.write(to: tempPlist, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: tempPlist) }

        let escapedDaemon = shellSingleQuote(daemonURL.path)
        let escapedPlist = shellSingleQuote(tempPlist.path)

        let shellCommand = """
        mkdir -p /Library/PrivilegedHelperTools /var/run/liquid-wireguard && \
        cp -f \(escapedDaemon) '\(installedDaemonPath)' && \
        chown root:wheel '\(installedDaemonPath)' && \
        chmod 755 '\(installedDaemonPath)' && \
        cp -f \(escapedPlist) '\(launchDaemonPlistPath)' && \
        chown root:wheel '\(launchDaemonPlistPath)' && \
        chmod 644 '\(launchDaemonPlistPath)' && \
        (launchctl bootout system '\(launchDaemonPlistPath)' >/dev/null 2>&1 || true) && \
        launchctl bootstrap system '\(launchDaemonPlistPath)' && \
        launchctl kickstart -k system/\(launchDaemonLabel)
        """

        try await runElevatedShellScript(shellCommand)

        // Wait briefly for socket readiness.
        for _ in 0..<20 {
            if let health = try? await LocalDaemonClient.shared.health(), health.ok {
                return
            }
            try? await Task.sleep(for: .milliseconds(150))
        }
    }

    private static func runElevatedShellScript(_ command: String) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let appleScriptSource = "do shell script \(appleScriptQuote(command)) with administrator privileges"
                var errorDict: NSDictionary?
                let script = NSAppleScript(source: appleScriptSource)
                _ = script?.executeAndReturnError(&errorDict)
                if let errorDict = errorDict {
                    let message = (errorDict[NSAppleScript.errorMessage] as? String)
                        ?? "Administrator authorization was cancelled or failed."
                    continuation.resume(throwing: LocalDaemonError.remoteError(message))
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }

    private static func shellSingleQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func appleScriptQuote(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}
