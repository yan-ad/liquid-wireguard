import CoreWLAN
import Foundation
import Network

@objc enum TunnelStatus: Int {
    case inactive
    case activating
    case active
    case deactivating
    case reasserting
    case restarting
    case waiting
}

extension TunnelStatus: CustomDebugStringConvertible {
    public var debugDescription: String {
        switch self {
        case .inactive: return "inactive"
        case .activating: return "activating"
        case .active: return "active"
        case .deactivating: return "deactivating"
        case .reasserting: return "reasserting"
        case .restarting: return "restarting"
        case .waiting: return "waiting"
        }
    }
}

enum ActivateOnDemandSSIDOption: Equatable, Codable {
    case anySSID
    case onlySpecificSSIDs([String])
    case exceptSpecificSSIDs([String])
}

enum ActivateOnDemandOption: Equatable, Codable {
    case off
    case wiFiInterfaceOnly(ActivateOnDemandSSIDOption)
    case nonWiFiInterfaceOnly
    case anyInterface(ActivateOnDemandSSIDOption)

    var hasRules: Bool {
        self != .off
    }

    func matches(isWiFi: Bool, isWired: Bool, currentSSID: String?) -> Bool {
        switch self {
        case .off:
            return false
        case .nonWiFiInterfaceOnly:
            return isWired && !isWiFi
        case .wiFiInterfaceOnly(let ssidOption):
            guard isWiFi else { return false }
            return Self.matchesSSID(ssidOption, currentSSID: currentSSID)
        case .anyInterface(let ssidOption):
            if isWired { return true }
            if isWiFi { return Self.matchesSSID(ssidOption, currentSSID: currentSSID) }
            return false
        }
    }

    private static func matchesSSID(_ option: ActivateOnDemandSSIDOption, currentSSID: String?) -> Bool {
        switch option {
        case .anySSID:
            return true
        case .onlySpecificSSIDs(let ssids):
            guard let currentSSID = currentSSID else { return false }
            return ssids.contains(currentSSID)
        case .exceptSpecificSSIDs(let ssids):
            guard let currentSSID = currentSSID else { return true }
            return !ssids.contains(currentSSID)
        }
    }
}

enum TunnelsManagerError: WireGuardAppError {
    case tunnelNameEmpty
    case tunnelAlreadyExistsWithThatName
    case systemErrorOnListingTunnels(systemError: Error)
    case systemErrorOnAddTunnel(systemError: Error)
    case systemErrorOnModifyTunnel(systemError: Error)
    case systemErrorOnRemoveTunnel(systemError: Error)

    var alertText: AlertText {
        switch self {
        case .tunnelNameEmpty:
            return (tr("alertTunnelNameEmptyTitle"), tr("alertTunnelNameEmptyMessage"))
        case .tunnelAlreadyExistsWithThatName:
            return (tr("alertTunnelAlreadyExistsWithThatNameTitle"), tr("alertTunnelAlreadyExistsWithThatNameMessage"))
        case .systemErrorOnListingTunnels(let systemError):
            return (tr("alertSystemErrorOnListingTunnelsTitle"), systemError.localizedDescription)
        case .systemErrorOnAddTunnel(let systemError):
            return (tr("alertSystemErrorOnAddTunnelTitle"), systemError.localizedDescription)
        case .systemErrorOnModifyTunnel(let systemError):
            return (tr("alertSystemErrorOnModifyTunnelTitle"), systemError.localizedDescription)
        case .systemErrorOnRemoveTunnel(let systemError):
            return (tr("alertSystemErrorOnRemoveTunnelTitle"), systemError.localizedDescription)
        }
    }
}

enum TunnelsManagerActivationAttemptError: WireGuardAppError {
    case tunnelIsNotInactive
    case failedWhileStarting(systemError: Error)

    var alertText: AlertText {
        switch self {
        case .tunnelIsNotInactive:
            return (tr("alertTunnelActivationErrorTunnelIsNotInactiveTitle"), tr("alertTunnelActivationErrorTunnelIsNotInactiveMessage"))
        case .failedWhileStarting(let systemError):
            return (tr("alertTunnelActivationSystemErrorTitle"), systemError.localizedDescription)
        }
    }
}

enum TunnelsManagerActivationError: WireGuardAppError {
    case activationFailed(message: String)

    var alertText: AlertText {
        switch self {
        case .activationFailed(let message):
            return (tr("alertTunnelActivationFailureTitle"), message)
        }
    }
}

protocol TunnelsManagerListDelegate: AnyObject {
    func tunnelAdded(at index: Int)
    func tunnelModified(at index: Int)
    func tunnelMoved(from oldIndex: Int, to newIndex: Int)
    func tunnelRemoved(at index: Int, tunnel: TunnelContainer)
}

protocol TunnelsManagerActivationDelegate: AnyObject {
    func tunnelActivationAttemptFailed(tunnel: TunnelContainer, error: TunnelsManagerActivationAttemptError)
    func tunnelActivationAttemptSucceeded(tunnel: TunnelContainer)
    func tunnelActivationFailed(tunnel: TunnelContainer, error: TunnelsManagerActivationError)
    func tunnelActivationSucceeded(tunnel: TunnelContainer)
}

class TunnelContainer: NSObject {
    let recordID: String

    @objc dynamic var name: String
    @objc dynamic var status: TunnelStatus
    @objc dynamic var isActivateOnDemandEnabled: Bool
    @objc dynamic var hasOnDemandRules: Bool

    var tunnelConfiguration: TunnelConfiguration?
    var onDemandOption: ActivateOnDemandOption {
        didSet {
            hasOnDemandRules = onDemandOption.hasRules
            if !hasOnDemandRules {
                isActivateOnDemandEnabled = false
            }
        }
    }

    var isTunnelAvailableToUser: Bool { true }
    var activeInterfaceName: String?

    init(record: StoredTunnelRecord, configuration: TunnelConfiguration) {
        self.recordID = record.id
        self.name = record.name
        self.status = .inactive
        self.onDemandOption = record.onDemandOption
        self.hasOnDemandRules = record.onDemandOption.hasRules
        self.isActivateOnDemandEnabled = record.onDemandOption.hasRules && record.isOnDemandEnabled
        self.tunnelConfiguration = configuration
        super.init()
    }

    func getRuntimeTunnelConfiguration(completionHandler: @escaping (TunnelConfiguration?) -> Void) {
        guard status == .active, let base = tunnelConfiguration else {
            completionHandler(tunnelConfiguration)
            return
        }
        Task {
            do {
                let daemonStatus = try await LocalDaemonClient.shared.status()
                guard daemonStatus.active,
                      daemonStatus.tunnelName == self.name,
                      let uapi = daemonStatus.uapi, !uapi.isEmpty,
                      let parsed = try? TunnelConfiguration(fromUapiConfig: uapi, basedOn: base) else {
                    DispatchQueue.main.async { completionHandler(base) }
                    return
                }
                DispatchQueue.main.async {
                    self.activeInterfaceName = daemonStatus.interfaceName
                    completionHandler(parsed)
                }
            } catch {
                DispatchQueue.main.async { completionHandler(base) }
            }
        }
    }
}

final class TunnelsManager {
    private var tunnels: [TunnelContainer]
    private let store: LocalTunnelStore
    private let daemon: LocalDaemonClient
    private var statusPollTimer: Timer?
    private let pathMonitor = NWPathMonitor()
    private let pathMonitorQueue = DispatchQueue(label: "com.liquidwireguard.path-monitor")

    weak var tunnelsListDelegate: TunnelsManagerListDelegate?
    weak var activationDelegate: TunnelsManagerActivationDelegate?
    var onDaemonStatusUpdated: ((Bool, String?, String?) -> Void)?

    init(store: LocalTunnelStore = .shared, daemon: LocalDaemonClient = .shared) {
        self.store = store
        self.daemon = daemon
        self.tunnels = store.loadAll()
            .map { TunnelContainer(record: $0.record, configuration: $0.configuration) }
            .sorted { Self.tunnelNameIsLessThan($0.name, $1.name) }

        startDaemonPolling()
        startNetworkOnDemandMonitor()
    }

    deinit {
        statusPollTimer?.invalidate()
        pathMonitor.cancel()
    }

    static func create(completionHandler: @escaping (Result<TunnelsManager, TunnelsManagerError>) -> Void) {
        DispatchQueue.main.async {
            let manager = TunnelsManager()
            manager.syncWithDaemon()
            completionHandler(.success(manager))
        }
    }

    func syncWithDaemon() {
        Task { [weak self] in
            guard let self = self else { return }
            do {
                let status = try await self.daemon.status()
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    self.onDaemonStatusUpdated?(true, status.wgGoVersion, status.interfaceName)
                    self.applyDaemonStatus(status)
                }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    self.onDaemonStatusUpdated?(false, nil, nil)
                    for tunnel in self.tunnels where tunnel.status == .active {
                        tunnel.status = .inactive
                        tunnel.activeInterfaceName = nil
                    }
                }
            }
        }
    }

    private func applyDaemonStatus(_ daemonStatus: DaemonStatusResponse) {
        for tunnel in tunnels {
            // Do not stomp mid-transition states while an async up/down call is in flight.
            if tunnel.status == .activating || tunnel.status == .deactivating || tunnel.status == .restarting || tunnel.status == .waiting {
                continue
            }
            if daemonStatus.active, daemonStatus.tunnelName == tunnel.name {
                if tunnel.status != .active {
                    tunnel.status = .active
                }
                tunnel.activeInterfaceName = daemonStatus.interfaceName
            } else if tunnel.status == .active {
                tunnel.status = .inactive
                tunnel.activeInterfaceName = nil
            }
        }
    }

    private func startDaemonPolling() {
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.syncWithDaemon()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.statusPollTimer = timer
    }

    private func startNetworkOnDemandMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            guard let self = self else { return }
            let isWiFi = path.usesInterfaceType(.wifi)
            let isWired = path.usesInterfaceType(.wiredEthernet)
            let ssid = CWWiFiClient.shared().interface()?.ssid()
            DispatchQueue.main.async { [weak self] in
                self?.evaluateOnDemandRules(isWiFi: isWiFi, isWired: isWired, currentSSID: ssid)
            }
        }
        pathMonitor.start(queue: pathMonitorQueue)
    }

    private func evaluateOnDemandRules(isWiFi: Bool, isWired: Bool, currentSSID: String?) {
        let armedTunnels = tunnels.filter { $0.hasOnDemandRules && $0.isActivateOnDemandEnabled }
        guard !armedTunnels.isEmpty else { return }

        for tunnel in armedTunnels {
            let shouldBeActive = tunnel.onDemandOption.matches(isWiFi: isWiFi, isWired: isWired, currentSSID: currentSSID)
            if shouldBeActive && tunnel.status == .inactive {
                wg_log(.info, message: "On-Demand activating tunnel '\(tunnel.name)'")
                startActivation(of: tunnel)
                return
            } else if !shouldBeActive && tunnel.status == .active {
                wg_log(.info, message: "On-Demand deactivating tunnel '\(tunnel.name)'")
                startDeactivation(of: tunnel)
            }
        }
    }

    func add(
        tunnelConfiguration: TunnelConfiguration,
        onDemandOption: ActivateOnDemandOption = .off,
        completionHandler: @escaping (Result<TunnelContainer, TunnelsManagerError>) -> Void
    ) {
        let tunnelName = tunnelConfiguration.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if tunnelName.isEmpty {
            completionHandler(.failure(.tunnelNameEmpty))
            return
        }
        if tunnels.contains(where: { $0.name == tunnelName }) {
            completionHandler(.failure(.tunnelAlreadyExistsWithThatName))
            return
        }

        tunnelConfiguration.name = tunnelName
        do {
            let record = try store.saveNew(
                configuration: tunnelConfiguration,
                onDemandOption: onDemandOption,
                isOnDemandEnabled: false
            )
            let tunnel = TunnelContainer(record: record, configuration: tunnelConfiguration)
            tunnels.append(tunnel)
            tunnels.sort { Self.tunnelNameIsLessThan($0.name, $1.name) }
            if let idx = tunnels.firstIndex(of: tunnel) {
                tunnelsListDelegate?.tunnelAdded(at: idx)
            }
            completionHandler(.success(tunnel))
        } catch {
            completionHandler(.failure(.systemErrorOnAddTunnel(systemError: error)))
        }
    }

    func addMultiple(tunnelConfigurations: [TunnelConfiguration], completionHandler: @escaping (UInt, TunnelsManagerError?) -> Void) {
        var succeeded: UInt = 0
        var lastError: TunnelsManagerError?
        for config in tunnelConfigurations {
            let tunnelName = config.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if tunnelName.isEmpty {
                lastError = .tunnelNameEmpty
                continue
            }
            if tunnels.contains(where: { $0.name == tunnelName }) {
                lastError = .tunnelAlreadyExistsWithThatName
                continue
            }
            config.name = tunnelName
            do {
                let record = try store.saveNew(configuration: config, onDemandOption: .off, isOnDemandEnabled: false)
                let tunnel = TunnelContainer(record: record, configuration: config)
                tunnels.append(tunnel)
                tunnels.sort { Self.tunnelNameIsLessThan($0.name, $1.name) }
                if let idx = tunnels.firstIndex(of: tunnel) {
                    tunnelsListDelegate?.tunnelAdded(at: idx)
                }
                succeeded += 1
            } catch {
                lastError = .systemErrorOnAddTunnel(systemError: error)
            }
        }
        completionHandler(succeeded, lastError)
    }

    func modify(
        tunnel: TunnelContainer,
        tunnelConfiguration: TunnelConfiguration,
        onDemandOption: ActivateOnDemandOption,
        completionHandler: @escaping (TunnelsManagerError?) -> Void
    ) {
        let tunnelName = tunnelConfiguration.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if tunnelName.isEmpty {
            completionHandler(.tunnelNameEmpty)
            return
        }

        let oldName = tunnel.name
        let isNameChanged = tunnelName != oldName
        if isNameChanged && tunnels.contains(where: { $0.name == tunnelName && $0 !== tunnel }) {
            completionHandler(.tunnelAlreadyExistsWithThatName)
            return
        }

        let isConfigChanged = tunnel.tunnelConfiguration != tunnelConfiguration || isNameChanged
        tunnelConfiguration.name = tunnelName
        let keepOnDemandEnabled = onDemandOption.hasRules && tunnel.isActivateOnDemandEnabled

        do {
            _ = try store.update(
                recordID: tunnel.recordID,
                configuration: tunnelConfiguration,
                onDemandOption: onDemandOption,
                isOnDemandEnabled: keepOnDemandEnabled
            )
            let oldIndex = tunnels.firstIndex(of: tunnel)
            tunnel.name = tunnelName
            tunnel.tunnelConfiguration = tunnelConfiguration
            tunnel.onDemandOption = onDemandOption
            tunnel.isActivateOnDemandEnabled = keepOnDemandEnabled

            if isNameChanged, let oldIdx = oldIndex {
                tunnels.sort { Self.tunnelNameIsLessThan($0.name, $1.name) }
                if let newIdx = tunnels.firstIndex(of: tunnel) {
                    tunnelsListDelegate?.tunnelMoved(from: oldIdx, to: newIdx)
                }
            }
            if let idx = tunnels.firstIndex(of: tunnel) {
                tunnelsListDelegate?.tunnelModified(at: idx)
            }

            if isConfigChanged && tunnel.status == .active {
                restartTunnel(tunnel)
            }
            completionHandler(nil)
        } catch {
            completionHandler(.systemErrorOnModifyTunnel(systemError: error))
        }
    }

    func remove(tunnel: TunnelContainer, completionHandler: @escaping (TunnelsManagerError?) -> Void) {
        let wasActive = tunnel.status == .active || tunnel.status == .activating
        do {
            try store.delete(recordID: tunnel.recordID)
            if let idx = tunnels.firstIndex(of: tunnel) {
                tunnels.remove(at: idx)
                tunnelsListDelegate?.tunnelRemoved(at: idx, tunnel: tunnel)
            }
            if wasActive {
                Task { _ = try? await self.daemon.down() }
            }
            completionHandler(nil)
        } catch {
            completionHandler(.systemErrorOnRemoveTunnel(systemError: error))
        }
    }

    func removeMultiple(tunnels targets: [TunnelContainer], completionHandler: @escaping (TunnelsManagerError?) -> Void) {
        var firstError: TunnelsManagerError?
        for tunnel in targets {
            let wasActive = tunnel.status == .active || tunnel.status == .activating
            do {
                try store.delete(recordID: tunnel.recordID)
                if let idx = tunnels.firstIndex(of: tunnel) {
                    tunnels.remove(at: idx)
                    tunnelsListDelegate?.tunnelRemoved(at: idx, tunnel: tunnel)
                }
                if wasActive {
                    Task { _ = try? await self.daemon.down() }
                }
            } catch {
                if firstError == nil {
                    firstError = .systemErrorOnRemoveTunnel(systemError: error)
                }
            }
        }
        completionHandler(firstError)
    }

    func setOnDemandEnabled(_ isOnDemandEnabled: Bool, on tunnel: TunnelContainer, completionHandler: @escaping (TunnelsManagerError?) -> Void) {
        do {
            try store.updateOnDemand(recordID: tunnel.recordID, isEnabled: isOnDemandEnabled)
            tunnel.isActivateOnDemandEnabled = tunnel.hasOnDemandRules && isOnDemandEnabled
            if tunnel.isActivateOnDemandEnabled {
                let path = pathMonitor.currentPath
                let ssid = CWWiFiClient.shared().interface()?.ssid()
                evaluateOnDemandRules(
                    isWiFi: path.usesInterfaceType(.wifi),
                    isWired: path.usesInterfaceType(.wiredEthernet),
                    currentSSID: ssid
                )
            }
            completionHandler(nil)
        } catch {
            completionHandler(.systemErrorOnModifyTunnel(systemError: error))
        }
    }

    func numberOfTunnels() -> Int { tunnels.count }
    func tunnel(at index: Int) -> TunnelContainer { tunnels[index] }
    func mapTunnels<T>(transform: (TunnelContainer) throws -> T) rethrows -> [T] { try tunnels.map(transform) }
    func index(of tunnel: TunnelContainer) -> Int? { tunnels.firstIndex(of: tunnel) }
    func tunnel(named tunnelName: String) -> TunnelContainer? { tunnels.first { $0.name == tunnelName } }
    func waitingTunnel() -> TunnelContainer? { tunnels.first { $0.status == .waiting } }

    func tunnelInOperation() -> TunnelContainer? {
        if let waiting = waitingTunnel() {
            return waiting
        }
        return tunnels.first { $0.status != .inactive }
    }

    func startActivation(of tunnel: TunnelContainer) {
        guard tunnels.contains(tunnel) else { return }
        guard tunnel.status == .inactive else {
            activationDelegate?.tunnelActivationAttemptFailed(tunnel: tunnel, error: .tunnelIsNotInactive)
            return
        }
        guard let config = tunnel.tunnelConfiguration else {
            activationDelegate?.tunnelActivationFailed(tunnel: tunnel, error: .activationFailed(message: "Tunnel configuration could not be loaded."))
            return
        }

        // Mark any previously active tunnel as deactivating while daemon switches cleanly.
        let previouslyActive = tunnels.filter { $0 !== tunnel && $0.status != .inactive }
        for prev in previouslyActive {
            prev.status = .deactivating
        }

        tunnel.status = .activating
        activationDelegate?.tunnelActivationAttemptSucceeded(tunnel: tunnel)
        wg_log(.info, message: "Activating tunnel '\(tunnel.name)' via local daemon")

        let rawConf = config.asWgQuickConfig()
        Task { [weak self] in
            guard let self = self else { return }
            do {
                let status = try await self.daemon.up(name: tunnel.name, config: rawConf)
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    for prev in previouslyActive {
                        prev.status = .inactive
                        prev.activeInterfaceName = nil
                    }
                    tunnel.activeInterfaceName = status.interfaceName
                    tunnel.status = .active
                    self.onDaemonStatusUpdated?(true, status.wgGoVersion, status.interfaceName)
                    self.activationDelegate?.tunnelActivationSucceeded(tunnel: tunnel)
                }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    tunnel.status = .inactive
                    tunnel.activeInterfaceName = nil
                    self.syncWithDaemon()
                    wg_log(.error, message: "Failed to activate tunnel '\(tunnel.name)': \(error.localizedDescription)")
                    self.activationDelegate?.tunnelActivationFailed(
                        tunnel: tunnel,
                        error: .activationFailed(message: error.localizedDescription)
                    )
                }
            }
        }
    }

    func startDeactivation(of tunnel: TunnelContainer) {
        guard tunnel.status != .inactive && tunnel.status != .deactivating else { return }
        tunnel.status = .deactivating
        wg_log(.info, message: "Deactivating tunnel '\(tunnel.name)' via local daemon")

        Task { [weak self] in
            guard let self = self else { return }
            _ = try? await self.daemon.down()
            DispatchQueue.main.async { [weak self] in
                tunnel.status = .inactive
                tunnel.activeInterfaceName = nil
                self?.syncWithDaemon()
            }
        }
    }

    private func restartTunnel(_ tunnel: TunnelContainer) {
        guard let config = tunnel.tunnelConfiguration else { return }
        tunnel.status = .restarting
        let rawConf = config.asWgQuickConfig()
        Task { [weak self] in
            guard let self = self else { return }
            do {
                let status = try await self.daemon.up(name: tunnel.name, config: rawConf)
                DispatchQueue.main.async {
                    tunnel.activeInterfaceName = status.interfaceName
                    tunnel.status = .active
                }
            } catch {
                DispatchQueue.main.async {
                    tunnel.status = .inactive
                    tunnel.activeInterfaceName = nil
                    self.activationDelegate?.tunnelActivationFailed(
                        tunnel: tunnel,
                        error: .activationFailed(message: error.localizedDescription)
                    )
                }
            }
        }
    }

    static func tunnelNameIsLessThan(_ lhs: String, _ rhs: String) -> Bool {
        lhs.compare(rhs, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive, .numeric]) == .orderedAscending
    }
}
