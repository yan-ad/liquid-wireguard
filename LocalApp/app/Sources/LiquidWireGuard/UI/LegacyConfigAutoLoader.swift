// SPDX-License-Identifier: MIT
// Copyright © 2018-2023 WireGuard LLC. All Rights Reserved.
// Copyright © 2026 Liquid WireGuard Contributors.

import Foundation
import Security

enum LegacyConfigAutoLoader {
    private static let attemptedKey = "hasAttemptedLegacyConfigAutoImport"
    private static let legacyServiceIdentifiers = [
        "com.wireguard.macos",
        "com.wireguard.ios"
    ]

    static var hasAttemptedAutoImport: Bool {
        get { UserDefaults.standard.bool(forKey: attemptedKey) }
        set { UserDefaults.standard.set(newValue, forKey: attemptedKey) }
    }

    static func discoverLegacyConfigurations(excluding existingNames: Set<String> = []) -> [TunnelConfiguration] {
        var seenNames = existingNames
        var configurations: [TunnelConfiguration] = []

        for config in loadFromLegacyKeychain() {
            guard let name = config.name, !name.isEmpty, !seenNames.contains(name) else { continue }
            seenNames.insert(name)
            configurations.append(config)
        }

        for config in loadFromStandardDirectories() {
            guard let name = config.name, !name.isEmpty, !seenNames.contains(name) else { continue }
            seenNames.insert(name)
            configurations.append(config)
        }

        return configurations
    }

    private static func loadFromLegacyKeychain() -> [TunnelConfiguration] {
        var discovered: [TunnelConfiguration] = []
        let currentBundleID = Bundle.main.bundleIdentifier

        for service in legacyServiceIdentifiers where service != currentBundleID {
            let query: [CFString: Any] = [
                kSecClass: kSecClassGenericPassword,
                kSecAttrService: service,
                kSecAttrDescription: "wg-quick(8) config",
                kSecMatchLimit: kSecMatchLimitAll,
                kSecReturnAttributes: true,
                kSecReturnData: true
            ]

            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            guard status == errSecSuccess, let items = result as? [[CFString: Any]] else {
                continue
            }

            for item in items {
                guard let data = item[kSecValueData] as? Data,
                      let wgQuickConfig = String(data: data, encoding: .utf8) else {
                    continue
                }

                let name = extractTunnelName(from: item)
                guard !name.isEmpty else { continue }

                if let parsed = try? TunnelConfiguration(fromWgQuickConfig: wgQuickConfig, called: name) {
                    discovered.append(parsed)
                }
            }
        }

        return discovered
    }

    private static func extractTunnelName(from item: [CFString: Any]) -> String {
        if let label = item[kSecAttrLabel] as? String {
            let prefix = "WireGuard Tunnel: "
            if label.hasPrefix(prefix) {
                return String(label.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if !label.isEmpty {
                return label.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        if let account = item[kSecAttrAccount] as? String {
            if let range = account.range(of: ": ") {
                return String(account[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return account.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ""
    }

    private static func loadFromStandardDirectories() -> [TunnelConfiguration] {
        let fileManager = FileManager.default
        let homeDirectory = fileManager.homeDirectoryForCurrentUser
        let candidateDirectories: [URL] = [
            homeDirectory.appendingPathComponent(".config/wireguard", isDirectory: true),
            URL(fileURLWithPath: "/opt/homebrew/etc/wireguard", isDirectory: true),
            URL(fileURLWithPath: "/usr/local/etc/wireguard", isDirectory: true),
            URL(fileURLWithPath: "/etc/wireguard", isDirectory: true)
        ]

        var discovered: [TunnelConfiguration] = []
        for directory in candidateDirectories {
            guard let files = try? fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            for fileURL in files where fileURL.pathExtension.lowercased() == "conf" {
                let tunnelName = fileURL.deletingPathExtension().lastPathComponent
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !tunnelName.isEmpty,
                      let content = try? String(contentsOf: fileURL, encoding: .utf8),
                      let parsed = try? TunnelConfiguration(fromWgQuickConfig: content, called: tunnelName) else {
                    continue
                }
                discovered.append(parsed)
            }
        }

        return discovered
    }
}
