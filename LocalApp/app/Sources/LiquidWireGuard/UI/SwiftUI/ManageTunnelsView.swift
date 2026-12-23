import AppKit
import SwiftUI

struct ManageTunnelsView: View {
    @Bindable var appModel: WireGuardAppModel

    @ViewState private var isDropTargeted = false

    private var activeVisualStatus: TunnelVisualStatus {
        appModel.currentTunnelSnapshot.map { TunnelVisualStatus(snapshot: $0) } ?? .inactive
    }

    var body: some View {
        VStack(spacing: 0) {
            if appModel.hasCheckedDaemonOnce && !appModel.isDaemonConnected {
                daemonSetupBanner
            }

            if appModel.tunnels.count > 4 {
                searchBar
            }

            mainContent
        }
        .background {
            LinearGradient(
                colors: [
                    activeVisualStatus.tintColor.opacity(activeVisualStatus == .inactive ? 0.03 : 0.10),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
            .animation(.smooth(duration: 0.4), value: appModel.currentTunnelSnapshot?.status)
        }
        .navigationTitle(tr("macMenuTitle"))
        .toolbar(removing: .title)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Menu {
                    Button {
                        appModel.beginAddEmptyTunnel()
                    } label: {
                        Label(tr("macMenuAddEmptyTunnel"), systemImage: "doc.badge.plus")
                    }
                    Button {
                        appModel.presentImportPanel()
                    } label: {
                        Label(tr("macMenuImportTunnels"), systemImage: "square.and.arrow.down")
                    }
                } label: {
                    Label(tr("tunnelsListCenteredAddTunnelButtonTitle"), systemImage: "plus")
                }
                .help(tr("addTunnelMenuHeader"))
            }

            ToolbarItem(placement: .principal) {
                HStack(spacing: 6) {
                    if let current = appModel.currentTunnelSnapshot, current.status == .active {
                        TunnelStatusDot(snapshot: current, size: 7)
                    }
                    Text(tr("macMenuTitle"))
                        .font(.headline)
                        .lineLimit(1)
                }
            }
            .sharedBackgroundVisibility(.hidden)

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    appModel.showLogViewer()
                } label: {
                    Label(tr("macMenuViewLog"), systemImage: "text.alignleft")
                }
                .help(tr("macMenuViewLog"))

                Button {
                    appModel.presentExportZipPanel()
                } label: {
                    Label(tr("macMenuExportTunnels"), systemImage: "square.and.arrow.up")
                }
                .disabled(appModel.tunnels.isEmpty)
                .help(tr("macMenuExportTunnels"))
            }
        }
        .overlay {
            if isDropTargeted {
                dropOverlay
            }
        }
        .dropDestination(for: URL.self) { items, _ in
            guard !items.isEmpty else { return false }
            appModel.importFiles(urls: items)
            return true
        } isTargeted: { targeted in
            isDropTargeted = targeted
        }
        .sheet(item: $appModel.editorRequest) { request in
            if let manager = appModel.tunnelsManager {
                TunnelEditorSheet(
                    tunnelsManager: manager,
                    tunnel: request.tunnel
                ) { savedTunnel in
                    appModel.handleTunnelSaved(savedTunnel)
                }
            }
        }
        .sheet(isPresented: $appModel.isShowingLogViewer) {
            LogViewerSheet()
        }
        .alert(
            appModel.deleteConfirmation?.messageText ?? "",
            isPresented: Binding(
                get: { appModel.deleteConfirmation != nil },
                set: { isPresented in
                    if !isPresented && !appModel.isDeletingTunnels {
                        appModel.deleteConfirmation = nil
                    }
                }
            ),
            presenting: appModel.deleteConfirmation
        ) { _ in
            Button(
                appModel.isDeletingTunnels
                    ? tr("macDeleteTunnelConfirmationAlertButtonTitleDeleting")
                    : tr("macDeleteTunnelConfirmationAlertButtonTitleDelete"),
                role: .destructive
            ) {
                appModel.confirmDeleteTunnels()
            }
            .disabled(appModel.isDeletingTunnels)

            Button(tr("macDeleteTunnelConfirmationAlertButtonTitleCancel"), role: .cancel) {
                appModel.deleteConfirmation = nil
            }
            .disabled(appModel.isDeletingTunnels)
        } message: { _ in
            Text(tr("macDeleteTunnelConfirmationAlertInfo"))
        }
        .onAppear {
            appModel.start()
        }
    }

    @ViewBuilder
    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(tr("macTunnelsMenuTitle"), text: $appModel.searchText)
                .textFieldStyle(.plain)
                .font(.subheadline)
            if !appModel.searchText.isEmpty {
                Button {
                    appModel.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }

    @ViewBuilder
    private var daemonSetupBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "bolt.shield.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 1) {
                Text("Helper Daemon Not Running")
                    .font(.caption.weight(.semibold))
                Text("One-time install for passwordless connect.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 4)

            Button {
                appModel.installDaemonHelper()
            } label: {
                if appModel.isInstallingDaemon {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Text("Install")
                }
            }
            .buttonStyle(.glassProminent)
            .tint(.orange)
            .controlSize(.small)
            .disabled(appModel.isInstallingDaemon)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .glassEffect(.regular.tint(.orange.opacity(0.14)), in: .rect(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 14)
        .padding(.top, 10)
    }

    @ViewBuilder
    private var mainContent: some View {
        if appModel.isLoading {
            ProgressView()
                .controlSize(.regular)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if appModel.tunnels.isEmpty {
            EmptyTunnelsView(appModel: appModel)
        } else if appModel.filteredTunnels.isEmpty {
            ContentUnavailableView.search(text: appModel.searchText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(appModel.filteredTunnels) { snapshot in
                        if let tunnel = appModel.tunnel(for: snapshot.id) {
                            CompactTunnelCard(
                                appModel: appModel,
                                tunnel: tunnel,
                                snapshot: snapshot,
                                detail: appModel.detailSnapshot(for: snapshot.id),
                                isExpanded: appModel.expandedTunnelIDs.contains(snapshot.id)
                            )
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .scrollEdgeEffectStyle(.soft, for: .all)
        }
    }

    @ViewBuilder
    private var dropOverlay: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                }

            VStack(spacing: 8) {
                Image(systemName: "square.and.arrow.down.on.square.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text(tr("macMenuImportTunnels"))
                    .font(.headline)
            }
            .padding(20)
            .glassEffect(.regular.tint(Color.accentColor.opacity(0.14)), in: .rect(cornerRadius: 16, style: .continuous))
        }
        .padding(12)
        .allowsHitTesting(false)
    }
}

private struct CompactTunnelCard: View {
    let appModel: WireGuardAppModel
    let tunnel: TunnelContainer
    let snapshot: TunnelRowSnapshot
    let detail: TunnelDetailSnapshot?
    let isExpanded: Bool

    @ViewState private var isHovered = false

    private var isActive: Bool {
        snapshot.status == .active
    }

    private var subtitleText: String {
        var parts: [String] = []
        if isActive || snapshot.isTransitional {
            parts.append(snapshot.localizedStatusText)
        }
        if !snapshot.addressesSummary.isEmpty {
            parts.append(snapshot.addressesSummary)
        }
        if snapshot.isActivateOnDemandEnabled {
            parts.append(tr("tunnelListCaptionOnDemand"))
        }
        return parts.isEmpty ? "—" : parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Compact Header Row (matches Menu Bar feel)
            HStack(spacing: 10) {
                HStack(spacing: 10) {
                    if snapshot.isTransitional {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 15, height: 15)
                    } else {
                        TunnelStatusDot(snapshot: snapshot, size: 8)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(snapshot.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Text(subtitleText)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(isActive ? .green : .secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        appModel.toggleExpanded(snapshot.id)
                    }
                }

                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        appModel.toggleExpanded(snapshot.id)
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(isExpanded ? "Hide Details" : "Show Details")

                Toggle("", isOn: Binding(
                    get: { snapshot.isSwitchOn },
                    set: { newValue in
                        if newValue != snapshot.isSwitchOn {
                            appModel.toggleTunnel(tunnel)
                        }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(!snapshot.canToggle)
                .help(snapshot.localizedToggleActionTitle)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 8)

            // Compact Icon Telemetry Summary (Received / Sent / Handshake)
            compactTelemetryStrip
                .padding(.horizontal, 12)
                .padding(.bottom, 10)

            // Expandable Details Drawer
            if isExpanded, let detail = detail {
                Divider()
                    .opacity(0.45)
                    .padding(.horizontal, 12)

                expandedDetails(detail)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background {
            if isActive {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.green.opacity(isHovered ? 0.14 : 0.10))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.green.opacity(0.30), lineWidth: 1)
                    }
            } else {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.regularMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(.primary.opacity(isHovered ? 0.14 : 0.08), lineWidth: 1)
                    }
            }
        }
        .onHover { hovering in
            isHovered = hovering
        }
        .contextMenu {
            Button {
                appModel.toggleTunnel(tunnel)
            } label: {
                Label(
                    snapshot.localizedToggleActionTitle,
                    systemImage: snapshot.isSwitchOn ? "stop.circle" : "play.circle"
                )
            }
            .disabled(!snapshot.canToggle)

            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                    appModel.toggleExpanded(snapshot.id)
                }
            } label: {
                Label(isExpanded ? "Collapse Details" : "Expand Details", systemImage: isExpanded ? "chevron.up" : "chevron.down")
            }

            Divider()

            Button {
                appModel.beginEditTunnel(tunnel)
            } label: {
                Label(tr("macMenuEditTunnel"), systemImage: "pencil")
            }

            Divider()

            Button(role: .destructive) {
                appModel.requestDeleteTunnel(tunnel)
            } label: {
                Label(tr("deleteTunnelConfirmationAlertButtonTitle"), systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private var compactTelemetryStrip: some View {
        let rxValue = isActive ? (detail?.totalRxBytes ?? "0 B") : "—"
        let txValue = isActive ? (detail?.totalTxBytes ?? "0 B") : "—"
        let handshakeValue = isActive ? (detail?.latestHandshake ?? "—") : "—"

        HStack(spacing: 12) {
            CompactMetricBadge(
                systemImage: "arrow.down.circle.fill",
                value: rxValue,
                tint: .blue,
                isActive: isActive,
                helpText: tr("tunnelPeerRxBytes")
            )

            CompactMetricBadge(
                systemImage: "arrow.up.circle.fill",
                value: txValue,
                tint: .purple,
                isActive: isActive,
                helpText: tr("tunnelPeerTxBytes")
            )

            Spacer(minLength: 4)

            CompactMetricBadge(
                systemImage: "clock.arrow.circlepath",
                value: handshakeValue,
                tint: .green,
                isActive: isActive,
                helpText: tr("tunnelPeerLastHandshakeTime")
            )
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            Color.primary.opacity(isActive ? 0.06 : 0.04),
            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
        )
    }

    @ViewBuilder
    private func expandedDetails(_ detail: TunnelDetailSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // Action buttons row
            HStack(spacing: 8) {
                Button {
                    appModel.beginEditTunnel(tunnel)
                } label: {
                    Label(tr("macButtonEdit"), systemImage: "pencil")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.glass)
                .controlSize(.small)

                if let endpoint = detail.peers.first?.endpoint, !endpoint.isEmpty {
                    Text(endpoint)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 4)

                Button(role: .destructive) {
                    appModel.requestDeleteTunnel(tunnel)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.glass)
                .tint(.red)
                .controlSize(.small)
                .help(tr("deleteTunnelConfirmationAlertButtonTitle"))
            }

            // Interface details
            CompactInfoSection(title: tr("tunnelSectionTitleInterface"), systemImage: "network") {
                if !detail.publicKey.isEmpty {
                    CompactInfoRow(label: tr("tunnelInterfacePublicKey"), value: detail.publicKey, isMonospaced: true, isCopyable: true)
                }
                if !detail.addresses.isEmpty {
                    CompactInfoRow(label: tr("tunnelInterfaceAddresses"), value: detail.addresses, isMonospaced: true, isCopyable: true)
                }
                if !detail.listenPort.isEmpty {
                    CompactInfoRow(label: tr("tunnelInterfaceListenPort"), value: detail.listenPort, isMonospaced: true)
                }
                if !detail.mtu.isEmpty {
                    CompactInfoRow(label: tr("tunnelInterfaceMTU"), value: detail.mtu, isMonospaced: true)
                }
                if !detail.dns.isEmpty {
                    CompactInfoRow(label: tr("tunnelInterfaceDNS"), value: detail.dns, isMonospaced: true, isCopyable: true)
                }
            }

            // Peer details
            ForEach(detail.peers) { peer in
                let peerTitle = detail.peers.count > 1
                    ? "\(tr("tunnelSectionTitlePeer")) \(peer.index + 1)"
                    : tr("tunnelSectionTitlePeer")

                CompactInfoSection(title: peerTitle, systemImage: "server.rack", badge: peer.hasPresharedKey ? "PSK" : nil) {
                    if !peer.publicKey.isEmpty {
                        CompactInfoRow(label: tr("tunnelPeerPublicKey"), value: peer.publicKey, isMonospaced: true, isCopyable: true)
                    }
                    if !peer.endpoint.isEmpty {
                        CompactInfoRow(label: tr("tunnelPeerEndpoint"), value: peer.endpoint, isMonospaced: true, isCopyable: true)
                    }
                    if !peer.allowedIPs.isEmpty {
                        CompactInfoRow(label: tr("tunnelPeerAllowedIPs"), value: peer.allowedIPs, isMonospaced: true, isCopyable: true)
                    }
                    if !peer.persistentKeepalive.isEmpty {
                        CompactInfoRow(label: tr("tunnelPeerPersistentKeepalive"), value: peer.persistentKeepalive)
                    }
                }
            }

            // On-Demand details
            CompactInfoSection(title: tr("tunnelSectionTitleOnDemand"), systemImage: "bolt.shield") {
                CompactInfoRow(label: tr("tunnelOnDemandKey"), value: detail.onDemandDescription)
                if let ssid = detail.onDemandSSIDDescription {
                    CompactInfoRow(label: tr("tunnelOnDemandSSIDsKey"), value: ssid)
                }
            }
        }
    }
}

private struct CompactMetricBadge: View {
    let systemImage: String
    let value: String
    let tint: Color
    let isActive: Bool
    let helpText: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isActive ? tint : .secondary.opacity(0.6))

            Text(value)
                .font(.caption.weight(.medium).monospacedDigit())
                .foregroundStyle(isActive ? .primary : .tertiary)
                .contentTransition(.numericText())
                .lineLimit(1)
        }
        .help(helpText)
    }
}

private struct CompactInfoSection<Content: View>: View {
    let title: String
    let systemImage: String
    var badge: String? = nil
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                if let badge = badge {
                    Text(badge)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                content
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
    }
}

private struct CompactInfoRow: View {
    let label: String
    let value: String
    var isMonospaced: Bool = false
    var isCopyable: Bool = false

    @ViewState private var didCopy = false

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(isMonospaced ? .system(.caption, design: .monospaced) : .caption)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isCopyable {
                Button {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(value, forType: .string)
                    withAnimation(.snappy) { didCopy = true }
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1.2))
                        withAnimation(.snappy) { didCopy = false }
                    }
                } label: {
                    Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(didCopy ? .green : .secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help(tr("macMenuCopy"))
            }
        }
    }
}
