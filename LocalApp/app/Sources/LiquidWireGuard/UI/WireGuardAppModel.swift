import AppKit
import Foundation
import Observation
import UniformTypeIdentifiers

enum WireGuardWindowID {
    static let manageTunnels = "manage-tunnels"
}

struct TunnelRowSnapshot: Identifiable, Equatable {
    let id: ObjectIdentifier
    let name: String
    let status: TunnelStatus
    let isActivateOnDemandEnabled: Bool
    let hasOnDemandRules: Bool
    let isTunnelAvailableToUser: Bool
    let addressesSummary: String
    let allowedIPsSummary: String

    var isTransitional: Bool {
        switch status {
        case .activating, .deactivating, .waiting, .reasserting, .restarting:
            return true
        case .active, .inactive:
            return false
        }
    }

    var canToggle: Bool {
        hasOnDemandRules || status == .active || status == .inactive
    }

    var isSwitchOn: Bool {
        if hasOnDemandRules {
            return isActivateOnDemandEnabled
        }
        switch status {
        case .active, .activating, .restarting, .reasserting:
            return true
        case .inactive, .deactivating, .waiting:
            return false
        }
    }

    var localizedStatusText: String {
        switch status {
        case .inactive: return tr("tunnelStatusInactive")
        case .activating: return tr("tunnelStatusActivating")
        case .active: return tr("tunnelStatusActive")
        case .deactivating: return tr("tunnelStatusDeactivating")
        case .reasserting: return tr("tunnelStatusReasserting")
        case .restarting: return tr("tunnelStatusRestarting")
        case .waiting: return tr("tunnelStatusWaiting")
        }
    }

    var localizedStatusDescription: String {
        var text = localizedStatusText
        if hasOnDemandRules {
            text += isActivateOnDemandEnabled
                ? tr("tunnelStatusAddendumOnDemandEnabled")
                : tr("tunnelStatusAddendumOnDemandDisabled")
        }
        return text
    }

    var localizedToggleActionTitle: String {
        if hasOnDemandRules {
            let turnOn = !isActivateOnDemandEnabled
            if turnOn {
                return tr("macToggleStatusButtonEnableOnDemand")
            } else {
                if status == .active {
                    return tr("macToggleStatusButtonDisableOnDemandDeactivate")
                } else {
                    return tr("macToggleStatusButtonDisableOnDemand")
                }
            }
        } else {
            switch status {
            case .waiting: return tr("macToggleStatusButtonWaiting")
            case .inactive: return tr("macToggleStatusButtonActivate")
            case .activating: return tr("macToggleStatusButtonActivating")
            case .active: return tr("macToggleStatusButtonDeactivate")
            case .deactivating: return tr("macToggleStatusButtonDeactivating")
            case .reasserting: return tr("macToggleStatusButtonReasserting")
            case .restarting: return tr("macToggleStatusButtonRestarting")
            }
        }
    }

    var networksMenuText: String {
        if allowedIPsSummary.isEmpty {
            return tr("macMenuNetworksNone")
        }
        return tr(format: "macMenuNetworks (%@)", allowedIPsSummary)
    }

    init(tunnel: TunnelContainer) {
        self.id = ObjectIdentifier(tunnel)
        self.name = tunnel.name
        self.status = tunnel.status
        self.isActivateOnDemandEnabled = tunnel.isActivateOnDemandEnabled
        self.hasOnDemandRules = tunnel.hasOnDemandRules
        self.isTunnelAvailableToUser = tunnel.isTunnelAvailableToUser
        self.addressesSummary = tunnel.tunnelConfiguration?.interface.addresses
            .map { $0.stringRepresentation }
            .joined(separator: ", ") ?? ""
        self.allowedIPsSummary = tunnel.tunnelConfiguration?.peers
            .flatMap { $0.allowedIPs }
            .map { $0.stringRepresentation }
            .joined(separator: ", ") ?? ""
    }
}

struct TunnelDetailSnapshot: Equatable {
    struct PeerSnapshot: Identifiable, Equatable {
        let id: String
        let index: Int
        let publicKey: String
        let hasPresharedKey: Bool
        let endpoint: String
        let allowedIPs: String
        let persistentKeepalive: String
        let rxBytes: String
        let txBytes: String
        let lastHandshakeTime: String
    }

    let tunnelID: ObjectIdentifier
    let name: String
    let publicKey: String
    let addresses: String
    let listenPort: String
    let mtu: String
    let dns: String
    let peers: [PeerSnapshot]
    let onDemandDescription: String
    let onDemandSSIDDescription: String?

    var totalRxBytes: String? {
        peers.first(where: { !$0.rxBytes.isEmpty })?.rxBytes
    }

    var totalTxBytes: String? {
        peers.first(where: { !$0.txBytes.isEmpty })?.txBytes
    }

    var latestHandshake: String? {
        peers.first(where: { !$0.lastHandshakeTime.isEmpty })?.lastHandshakeTime
    }

    init(tunnel: TunnelContainer, configuration: TunnelConfiguration?) {
        let viewModel = TunnelViewModel(tunnelConfiguration: configuration ?? tunnel.tunnelConfiguration)
        let onDemandViewModel = ActivateOnDemandViewModel(tunnel: tunnel)

        self.tunnelID = ObjectIdentifier(tunnel)
        self.name = viewModel.interfaceData[.name].isEmpty ? tunnel.name : viewModel.interfaceData[.name]
        self.publicKey = viewModel.interfaceData[.publicKey]
        self.addresses = viewModel.interfaceData[.addresses]
        self.listenPort = viewModel.interfaceData[.listenPort]
        self.mtu = viewModel.interfaceData[.mtu]
        self.dns = viewModel.interfaceData[.dns]

        self.peers = viewModel.peersData.enumerated().map { idx, peer in
            let keepAliveRaw = peer[.persistentKeepAlive]
            let keepAliveFormatted = keepAliveRaw.isEmpty
                ? ""
                : tr(format: "tunnelPeerPersistentKeepaliveValue (%@)", keepAliveRaw)
            return PeerSnapshot(
                id: peer[.publicKey].isEmpty ? "peer-\(idx)" : peer[.publicKey],
                index: idx,
                publicKey: peer[.publicKey],
                hasPresharedKey: !peer[.preSharedKey].isEmpty,
                endpoint: peer[.endpoint],
                allowedIPs: peer[.allowedIPs],
                persistentKeepalive: keepAliveFormatted,
                rxBytes: peer[.rxBytes],
                txBytes: peer[.txBytes],
                lastHandshakeTime: peer[.lastHandshakeTime]
            )
        }

        self.onDemandDescription = onDemandViewModel.localizedInterfaceDescription
        if onDemandViewModel.isWiFiInterfaceEnabled {
            if onDemandViewModel.ssidOption == .anySSID {
                self.onDemandSSIDDescription = onDemandViewModel.ssidOption.localizedUIString
            } else {
                self.onDemandSSIDDescription = tr(
                    format: "tunnelOnDemandSSIDOptionDescriptionMac (%1$@: %2$@)",
                    onDemandViewModel.ssidOption.localizedUIString,
                    onDemandViewModel.selectedSSIDs.joined(separator: ", ")
                )
            }
        } else {
            self.onDemandSSIDDescription = nil
        }
    }
}

enum EditorSheetRequest: Identifiable {
    case create
    case edit(TunnelContainer)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let tunnel): return "edit-\(ObjectIdentifier(tunnel).hashValue)"
        }
    }

    var tunnel: TunnelContainer? {
        switch self {
        case .create: return nil
        case .edit(let tunnel): return tunnel
        }
    }
}

struct DeleteConfirmationRequest: Identifiable {
    let id = UUID()
    let tunnels: [TunnelContainer]

    var messageText: String {
        if tunnels.count == 1, let first = tunnels.first {
            return tr(format: "macDeleteTunnelConfirmationAlertMessage (%@)", first.name)
        }
        return tr(format: "macDeleteMultipleTunnelsConfirmationAlertMessage (%d)", tunnels.count)
    }
}

@Observable
@MainActor
final class WireGuardAppModel {
    static let shared = WireGuardAppModel()

    private(set) var tunnelsManager: TunnelsManager?
    private(set) var isLoading = true
    private(set) var tunnels: [TunnelRowSnapshot] = []
    private(set) var currentTunnelID: ObjectIdentifier?
    private(set) var activeDetailSnapshot: TunnelDetailSnapshot?
    private(set) var detailSnapshotsByID: [ObjectIdentifier: TunnelDetailSnapshot] = [:]
    private(set) var menuBarAnimationFrame = 0

    // Local daemon state
    private(set) var isDaemonConnected = false
    private(set) var hasCheckedDaemonOnce = false
    private(set) var isInstallingDaemon = false
    private(set) var daemonWGGoVersion: String?
    private(set) var activeInterfaceName: String?

    var expandedTunnelIDs: Set<ObjectIdentifier> = []
    var searchText = ""
    var selectedTunnelIDs: Set<ObjectIdentifier> = [] {
        didSet {
            if selectedTunnelIDs != oldValue {
                refreshSelectedTunnelDetail()
            }
        }
    }

    var editorRequest: EditorSheetRequest?
    var isShowingLogViewer = false
    var deleteConfirmation: DeleteConfirmationRequest?
    var isDeletingTunnels = false

    private var hasStarted = false
    private var pendingImportURLs: [URL] = []
    private var tunnelContainersByID: [ObjectIdentifier: TunnelContainer] = [:]
    private var observationTokensByID: [ObjectIdentifier: [NSKeyValueObservation]] = [:]
    private var runtimePollTask: Task<Void, Never>?
    private var menuBarAnimationTask: Task<Void, Never>?
    private var delegateBridge: ManagerDelegateBridge?

    var filteredTunnels: [TunnelRowSnapshot] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return tunnels }
        return tunnels.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var currentTunnel: TunnelContainer? {
        guard let id = currentTunnelID else { return nil }
        return tunnelContainersByID[id]
    }

    var currentTunnelSnapshot: TunnelRowSnapshot? {
        guard let id = currentTunnelID else { return nil }
        return tunnels.first(where: { $0.id == id })
    }

    var selectedTunnels: [TunnelContainer] {
        tunnels.compactMap { snapshot in
            guard selectedTunnelIDs.contains(snapshot.id) else { return nil }
            return tunnelContainersByID[snapshot.id]
        }
    }

    var singleSelectedTunnel: TunnelContainer? {
        guard selectedTunnelIDs.count == 1, let id = selectedTunnelIDs.first else { return nil }
        return tunnelContainersByID[id]
    }

    var singleSelectedSnapshot: TunnelRowSnapshot? {
        guard selectedTunnelIDs.count == 1, let id = selectedTunnelIDs.first else { return nil }
        return tunnels.first(where: { $0.id == id })
    }

    var menuBarIconName: String {
        guard let snapshot = currentTunnelSnapshot else {
            return "StatusBarIconDimmed"
        }
        switch snapshot.status {
        case .inactive:
            return "StatusBarIconDimmed"
        case .active:
            return "StatusBarIcon"
        case .activating, .waiting, .reasserting, .restarting, .deactivating:
            let frames = ["StatusBarIconDot1", "StatusBarIconDot2", "StatusBarIconDot3"]
            return frames[menuBarAnimationFrame % frames.count]
        }
    }

    var menuBarSymbolName: String {
        guard let snapshot = currentTunnelSnapshot else {
            return "shield"
        }
        switch snapshot.status {
        case .inactive:
            return snapshot.isActivateOnDemandEnabled ? "shield.lefthalf.filled" : "shield"
        case .active:
            return "shield.checkered"
        case .activating, .waiting, .reasserting, .restarting, .deactivating:
            return "shield.lefthalf.filled.badge.checkmark"
        }
    }

    var menuBarNSImage: NSImage {
        let name = menuBarIconName
        if let rawImage = NSImage(named: name) ?? Bundle.main.image(forResource: name),
           let copy = rawImage.copy() as? NSImage {
            copy.isTemplate = true
            copy.size = NSSize(width: 18, height: 18)
            copy.accessibilityDescription = tr("macMenuTitle")
            return copy
        }
        let fallback = NSImage(systemSymbolName: menuBarSymbolName, accessibilityDescription: tr("macMenuTitle"))
            ?? NSImage(size: NSSize(width: 18, height: 18))
        fallback.isTemplate = true
        return fallback
    }

    func tunnel(for id: ObjectIdentifier) -> TunnelContainer? {
        tunnelContainersByID[id]
    }

    func detailSnapshot(for id: ObjectIdentifier) -> TunnelDetailSnapshot? {
        if let cached = detailSnapshotsByID[id] {
            return cached
        }
        guard let tunnel = tunnelContainersByID[id] else { return nil }
        return TunnelDetailSnapshot(tunnel: tunnel, configuration: tunnel.tunnelConfiguration)
    }

    func toggleExpanded(_ id: ObjectIdentifier) {
        if expandedTunnelIDs.contains(id) {
            expandedTunnelIDs.remove(id)
        } else {
            expandedTunnelIDs.insert(id)
            selectedTunnelIDs = [id]
        }
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        isLoading = true

        TunnelsManager.create { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.isLoading = false
                switch result {
                case .failure(let error):
                    ErrorPresenter.showErrorAlert(error: error, from: nil)
                case .success(let manager):
                    self.attach(tunnelsManager: manager)
                }
            }
        }
    }

    func installDaemonHelper() {
        guard !isInstallingDaemon else { return }
        isInstallingDaemon = true
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            defer { self.isInstallingDaemon = false }
            do {
                try await DaemonInstaller.installAndStartWithAdminPrompt()
                self.tunnelsManager?.syncWithDaemon()
            } catch {
                ErrorPresenter.showErrorAlert(
                    title: "Helper Daemon Setup Failed",
                    message: error.localizedDescription,
                    from: AppDelegate.shared?.manageTunnelsWindow()
                )
            }
        }
    }

    private func attach(tunnelsManager: TunnelsManager) {
        self.tunnelsManager = tunnelsManager
        let bridge = ManagerDelegateBridge(model: self)
        self.delegateBridge = bridge
        tunnelsManager.tunnelsListDelegate = bridge
        tunnelsManager.activationDelegate = bridge
        tunnelsManager.onDaemonStatusUpdated = { [weak self] connected, wgGoVer, iface in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.hasCheckedDaemonOnce = true
                self.isDaemonConnected = connected
                if let wgGoVer = wgGoVer {
                    self.daemonWGGoVersion = wgGoVer
                }
                self.activeInterfaceName = iface
            }
        }

        syncAllTunnelsFromManager()
        selectInitialTunnelIfNeeded()

        if !pendingImportURLs.isEmpty {
            let urlsToImport = pendingImportURLs
            pendingImportURLs = []
            importFiles(urls: urlsToImport)
        }

        autoImportLegacyConfigsIfNeeded()
    }

    private func autoImportLegacyConfigsIfNeeded() {
        guard tunnelsManager != nil else { return }
        guard tunnels.isEmpty, !LegacyConfigAutoLoader.hasAttemptedAutoImport else { return }
        LegacyConfigAutoLoader.hasAttemptedAutoImport = true

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let discovered = LegacyConfigAutoLoader.discoverLegacyConfigurations()
            guard !discovered.isEmpty else { return }
            wg_log(.info, message: "Auto-importing \(discovered.count) legacy WireGuard configuration(s)")
            Task { @MainActor [weak self] in
                guard let self = self, let manager = self.tunnelsManager else { return }
                manager.addMultiple(tunnelConfigurations: discovered) { [weak model = self] numSucceeded, _ in
                    Task { @MainActor [weak model] in
                        wg_log(.info, message: "Auto-imported \(numSucceeded) of \(discovered.count) legacy WireGuard configuration(s)")
                        model?.syncAllTunnelsFromManager()
                        model?.selectInitialTunnelIfNeeded()
                    }
                }
            }
        }
    }

    func syncAllTunnelsFromManager() {
        guard let manager = tunnelsManager else { return }

        var newContainers: [ObjectIdentifier: TunnelContainer] = [:]
        var newSnapshots: [TunnelRowSnapshot] = []
        let count = manager.numberOfTunnels()
        newSnapshots.reserveCapacity(count)

        for index in 0 ..< count {
            let tunnel = manager.tunnel(at: index)
            let id = ObjectIdentifier(tunnel)
            newContainers[id] = tunnel
            newSnapshots.append(TunnelRowSnapshot(tunnel: tunnel))
            if observationTokensByID[id] == nil {
                observationTokensByID[id] = makeObservations(for: tunnel)
            }
        }

        let validIDs = Set(newContainers.keys)
        for existingID in observationTokensByID.keys where !validIDs.contains(existingID) {
            observationTokensByID.removeValue(forKey: existingID)
        }

        tunnelContainersByID = newContainers
        tunnels = newSnapshots
        selectedTunnelIDs = selectedTunnelIDs.intersection(validIDs)
        expandedTunnelIDs = expandedTunnelIDs.intersection(validIDs)

        var updatedDetails: [ObjectIdentifier: TunnelDetailSnapshot] = [:]
        for (id, container) in newContainers {
            if container.status == .active, let existing = detailSnapshotsByID[id] {
                updatedDetails[id] = existing
            } else {
                updatedDetails[id] = TunnelDetailSnapshot(tunnel: container, configuration: container.tunnelConfiguration)
            }
        }
        detailSnapshotsByID = updatedDetails

        if selectedTunnelIDs.isEmpty {
            selectInitialTunnelIfNeeded()
        }

        recomputeCurrentTunnel()
        refreshSelectedTunnelDetail()
        updateActiveTunnelRuntimePolling()
    }

    private func makeObservations(for tunnel: TunnelContainer) -> [NSKeyValueObservation] {
        let onChange: @Sendable (TunnelContainer, Any) -> Void = { [weak self] changedTunnel, _ in
            Task { @MainActor [weak self] in
                self?.handleTunnelPropertyChanged(changedTunnel)
            }
        }
        return [
            tunnel.observe(\.name, changeHandler: onChange),
            tunnel.observe(\.status, changeHandler: onChange),
            tunnel.observe(\.isActivateOnDemandEnabled, changeHandler: onChange),
            tunnel.observe(\.hasOnDemandRules, changeHandler: onChange)
        ]
    }

    private func handleTunnelPropertyChanged(_ tunnel: TunnelContainer) {
        let id = ObjectIdentifier(tunnel)
        if let index = tunnels.firstIndex(where: { $0.id == id }) {
            tunnels[index] = TunnelRowSnapshot(tunnel: tunnel)
        }
        let freshDetail = TunnelDetailSnapshot(tunnel: tunnel, configuration: tunnel.tunnelConfiguration)
        detailSnapshotsByID[id] = freshDetail
        recomputeCurrentTunnel()
        updateActiveTunnelRuntimePolling()
        if selectedTunnelIDs.count == 1, selectedTunnelIDs.first == id {
            activeDetailSnapshot = freshDetail
        }
        if tunnel.status == .active {
            fetchRuntimeConfiguration(for: tunnel)
        }
    }

    private func recomputeCurrentTunnel() {
        let activeOrOperating = tunnelsManager?.tunnelInOperation()
        currentTunnelID = activeOrOperating.map { ObjectIdentifier($0) }
        updateMenuBarAnimationState()
    }

    private func updateMenuBarAnimationState() {
        let shouldAnimate = currentTunnelSnapshot?.isTransitional ?? false
        if shouldAnimate {
            guard menuBarAnimationTask == nil else { return }
            menuBarAnimationTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(300))
                    guard let self = self, !Task.isCancelled else { break }
                    self.menuBarAnimationFrame = (self.menuBarAnimationFrame + 1) % 3
                }
            }
        } else {
            menuBarAnimationTask?.cancel()
            menuBarAnimationTask = nil
            menuBarAnimationFrame = 0
        }
    }

    func selectInitialTunnelIfNeeded() {
        if let active = tunnelsManager?.tunnelInOperation() {
            selectedTunnelIDs = [ObjectIdentifier(active)]
        } else if let first = tunnels.first {
            selectedTunnelIDs = [first.id]
        } else {
            selectedTunnelIDs = []
        }
    }

    func selectTunnelInOperation() {
        if let active = tunnelsManager?.tunnelInOperation() {
            selectedTunnelIDs = [ObjectIdentifier(active)]
        }
    }

    func selectTunnel(_ tunnel: TunnelContainer) {
        selectedTunnelIDs = [ObjectIdentifier(tunnel)]
    }

    func refreshSelectedTunnelDetail() {
        guard let tunnel = singleSelectedTunnel, tunnel.isTunnelAvailableToUser else {
            activeDetailSnapshot = nil
            return
        }

        let snapshot = detailSnapshotsByID[ObjectIdentifier(tunnel)]
            ?? TunnelDetailSnapshot(tunnel: tunnel, configuration: tunnel.tunnelConfiguration)
        activeDetailSnapshot = snapshot
    }

    private func updateActiveTunnelRuntimePolling() {
        let activeTunnel = tunnelContainersByID.values.first { $0.status == .active }
        guard let activeTunnel = activeTunnel else {
            runtimePollTask?.cancel()
            runtimePollTask = nil
            return
        }

        let targetID = ObjectIdentifier(activeTunnel)
        fetchRuntimeConfiguration(for: activeTunnel)

        runtimePollTask?.cancel()
        runtimePollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self = self, !Task.isCancelled else { break }
                guard let current = self.tunnelContainersByID[targetID],
                      current.status == .active else {
                    break
                }
                self.fetchRuntimeConfiguration(for: current)
            }
        }
    }

    private func fetchRuntimeConfiguration(for tunnel: TunnelContainer) {
        let targetID = ObjectIdentifier(tunnel)
        tunnel.getRuntimeTunnelConfiguration { [weak self] runtimeConfig in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                let detail = TunnelDetailSnapshot(
                    tunnel: tunnel,
                    configuration: runtimeConfig ?? tunnel.tunnelConfiguration
                )
                self.detailSnapshotsByID[targetID] = detail
                if self.selectedTunnelIDs.count == 1,
                   self.selectedTunnelIDs.first == targetID {
                    self.activeDetailSnapshot = detail
                }
            }
        }
    }

    // MARK: - Tunnel Actions

    func toggleTunnel(_ tunnel: TunnelContainer) {
        guard let tunnelsManager = tunnelsManager else { return }
        if tunnel.hasOnDemandRules {
            let turnOn = !tunnel.isActivateOnDemandEnabled
            tunnelsManager.setOnDemandEnabled(turnOn, on: tunnel) { error in
                Task { @MainActor in
                    if let error = error {
                        ErrorPresenter.showErrorAlert(error: error, from: nil)
                    } else if !turnOn {
                        tunnelsManager.startDeactivation(of: tunnel)
                    }
                }
            }
        } else {
            if tunnel.status == .inactive {
                tunnelsManager.startActivation(of: tunnel)
            } else if tunnel.status == .active {
                tunnelsManager.startDeactivation(of: tunnel)
            }
        }
    }

    func toggleSelectedTunnel() {
        guard let tunnel = singleSelectedTunnel, tunnel.isTunnelAvailableToUser else { return }
        toggleTunnel(tunnel)
    }

    func deactivateCurrentTunnel() {
        guard let currentTunnel = currentTunnel else { return }
        tunnelsManager?.startDeactivation(of: currentTunnel)
    }

    func beginAddEmptyTunnel() {
        guard tunnelsManager != nil else { return }
        AppDelegate.shared?.presentManageTunnelsWindow { [weak self] _ in
            self?.editorRequest = .create
        }
    }

    func beginEditTunnel(_ tunnel: TunnelContainer) {
        guard tunnel.isTunnelAvailableToUser else { return }
        PrivateDataConfirmation.confirmAccess(to: tr("macViewPrivateData")) { [weak self] in
            Task { @MainActor [weak self] in
                self?.editorRequest = .edit(tunnel)
            }
        }
    }

    func beginEditSelectedTunnel() {
        guard let tunnel = singleSelectedTunnel, tunnel.isTunnelAvailableToUser else { return }
        beginEditTunnel(tunnel)
    }

    func handleTunnelSaved(_ tunnel: TunnelContainer) {
        syncAllTunnelsFromManager()
        selectTunnel(tunnel)
        activeDetailSnapshot = TunnelDetailSnapshot(tunnel: tunnel, configuration: tunnel.tunnelConfiguration)
    }

    func requestDeleteSelectedTunnels() {
        let targets = selectedTunnels
        guard !targets.isEmpty else { return }
        deleteConfirmation = DeleteConfirmationRequest(tunnels: targets)
    }

    func requestDeleteTunnel(_ tunnel: TunnelContainer) {
        deleteConfirmation = DeleteConfirmationRequest(tunnels: [tunnel])
    }

    func confirmDeleteTunnels() {
        guard let request = deleteConfirmation, let tunnelsManager = tunnelsManager else { return }
        let targets = request.tunnels
        guard !targets.isEmpty else {
            deleteConfirmation = nil
            return
        }

        isDeletingTunnels = true
        tunnelsManager.removeMultiple(tunnels: targets) { [weak self] error in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.isDeletingTunnels = false
                self.deleteConfirmation = nil
                self.syncAllTunnelsFromManager()
                if let error = error {
                    ErrorPresenter.showErrorAlert(error: error, from: nil)
                }
            }
        }
    }

    func showLogViewer() {
        AppDelegate.shared?.presentManageTunnelsWindow { [weak self] _ in
            self?.isShowingLogViewer = true
        }
    }

    func presentImportPanel() {
        guard tunnelsManager != nil else { return }
        AppDelegate.shared?.presentManageTunnelsWindow { [weak self] window in
            guard let self = self, let tunnelsManager = self.tunnelsManager else { return }
            let openPanel = NSOpenPanel()
            openPanel.prompt = tr("macSheetButtonImport")
            var types: [UTType] = [.zip]
            if let confType = UTType(filenameExtension: "conf") {
                types.insert(confType, at: 0)
            }
            openPanel.allowedContentTypes = types
            openPanel.allowsMultipleSelection = true

            let handleResponse: (NSApplication.ModalResponse) -> Void = { [weak manager = tunnelsManager] response in
                guard let manager = manager, response == .OK else { return }
                TunnelImporter.importFromFile(
                    urls: openPanel.urls,
                    into: manager,
                    sourceVC: window,
                    errorPresenterType: ErrorPresenter.self
                )
            }

            if let window = window, window.isVisible {
                openPanel.beginSheetModal(for: window, completionHandler: handleResponse)
            } else {
                handleResponse(openPanel.runModal())
            }
        }
    }

    func importFiles(urls: [URL]) {
        guard !urls.isEmpty else { return }
        let supportedURLs = urls.filter { url in
            let ext = url.pathExtension.lowercased()
            return ext == "conf" || ext == "zip"
        }
        guard !supportedURLs.isEmpty else { return }
        guard let tunnelsManager = tunnelsManager else {
            pendingImportURLs.append(contentsOf: supportedURLs)
            return
        }
        TunnelImporter.importFromFile(
            urls: supportedURLs,
            into: tunnelsManager,
            sourceVC: AppDelegate.shared?.manageTunnelsWindow(),
            errorPresenterType: ErrorPresenter.self
        )
    }

    func presentExportZipPanel() {
        guard tunnelsManager != nil else { return }
        PrivateDataConfirmation.confirmAccess(to: tr("macExportPrivateData")) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self = self, let tunnelsManager = self.tunnelsManager else { return }
                let window = AppDelegate.shared?.manageTunnelsWindow()
                let savePanel = NSSavePanel()
                savePanel.allowedContentTypes = [.zip]
                savePanel.prompt = tr("macSheetButtonExportZip")
                savePanel.nameFieldLabel = tr("macNameFieldExportZip")
                savePanel.nameFieldStringValue = "wireguard-export.zip"

                let handleResponse: (NSApplication.ModalResponse) -> Void = { [weak manager = tunnelsManager] response in
                    guard let manager = manager, response == .OK,
                          let destinationURL = savePanel.url else { return }
                    let count = manager.numberOfTunnels()
                    let tunnelConfigurations = (0 ..< count).compactMap {
                        manager.tunnel(at: $0).tunnelConfiguration
                    }
                    ZipExporter.exportConfigFiles(tunnelConfigurations: tunnelConfigurations, to: destinationURL) { error in
                        if let error = error {
                            ErrorPresenter.showErrorAlert(error: error, from: window)
                        }
                    }
                }

                if let window = window, window.isVisible {
                    savePanel.beginSheetModal(for: window, completionHandler: handleResponse)
                } else {
                    handleResponse(savePanel.runModal())
                }
            }
        }
    }

    // MARK: - Delegate Notifications

    fileprivate func handleTunnelAdded(at index: Int) {
        syncAllTunnelsFromManager()
        if tunnels.count == 1, let first = tunnels.first {
            selectedTunnelIDs = [first.id]
        } else if let manager = tunnelsManager, index >= 0 && index < manager.numberOfTunnels() {
            let added = manager.tunnel(at: index)
            if selectedTunnelIDs.isEmpty {
                selectedTunnelIDs = [ObjectIdentifier(added)]
            }
        }
        if !NSApp.isActive {
            NSApp.activate()
        }
    }

    fileprivate func handleTunnelModified(at index: Int) {
        syncAllTunnelsFromManager()
    }

    fileprivate func handleTunnelMoved(from oldIndex: Int, to newIndex: Int) {
        syncAllTunnelsFromManager()
    }

    fileprivate func handleTunnelRemoved(at index: Int, tunnel: TunnelContainer) {
        let removedID = ObjectIdentifier(tunnel)
        let wasSingleSelected = selectedTunnelIDs.count == 1 && selectedTunnelIDs.contains(removedID)
        syncAllTunnelsFromManager()
        if wasSingleSelected && !tunnels.isEmpty {
            let newIndex = min(index, tunnels.count - 1)
            selectedTunnelIDs = [tunnels[newIndex].id]
        }
    }
}

private final class ManagerDelegateBridge: NSObject, TunnelsManagerListDelegate, TunnelsManagerActivationDelegate {
    weak var model: WireGuardAppModel?

    init(model: WireGuardAppModel) {
        self.model = model
    }

    func tunnelAdded(at index: Int) {
        Task { @MainActor [weak model] in
            model?.handleTunnelAdded(at: index)
        }
    }

    func tunnelModified(at index: Int) {
        Task { @MainActor [weak model] in
            model?.handleTunnelModified(at: index)
        }
    }

    func tunnelMoved(from oldIndex: Int, to newIndex: Int) {
        Task { @MainActor [weak model] in
            model?.handleTunnelMoved(from: oldIndex, to: newIndex)
        }
    }

    func tunnelRemoved(at index: Int, tunnel: TunnelContainer) {
        Task { @MainActor [weak model] in
            model?.handleTunnelRemoved(at: index, tunnel: tunnel)
        }
    }

    func tunnelActivationAttemptFailed(tunnel: TunnelContainer, error: TunnelsManagerActivationAttemptError) {
        Task { @MainActor in
            ErrorPresenter.showErrorAlert(error: error, from: AppDelegate.shared?.manageTunnelsWindow())
        }
    }

    func tunnelActivationAttemptSucceeded(tunnel: TunnelContainer) {}

    func tunnelActivationFailed(tunnel: TunnelContainer, error: TunnelsManagerActivationError) {
        Task { @MainActor in
            ErrorPresenter.showErrorAlert(error: error, from: AppDelegate.shared?.manageTunnelsWindow())
        }
    }

    func tunnelActivationSucceeded(tunnel: TunnelContainer) {}
}
