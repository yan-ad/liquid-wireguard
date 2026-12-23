import AppKit
import SwiftUI

struct MenuBarPopoverView: View {
    @Bindable var appModel: WireGuardAppModel
    @Environment(\.openWindow) private var openWindow

    @ViewState private var quickFilter = ""

    private var availableTunnels: [TunnelRowSnapshot] {
        appModel.tunnels.filter(\.isTunnelAvailableToUser)
    }

    private var visibleTunnels: [TunnelRowSnapshot] {
        let query = quickFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return availableTunnels }
        return availableTunnels.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if appModel.hasCheckedDaemonOnce && !appModel.isDaemonConnected {
                daemonWarningBanner
            }

            if availableTunnels.count > 6 {
                TextField("Filter tunnels…", text: $quickFilter)
                    .textFieldStyle(.roundedBorder)
            }

            tunnelListSection

            Divider().opacity(0.45)

            footerActions
        }
        .padding(12)
        .frame(width: 300)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var daemonWarningBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text("Helper daemon not running")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Button(appModel.isInstallingDaemon ? "Installing…" : "Install") {
                appModel.installDaemonHelper()
            }
            .buttonStyle(.glassProminent)
            .tint(.orange)
            .controlSize(.mini)
            .disabled(appModel.isInstallingDaemon)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .glassEffect(.regular.tint(.orange.opacity(0.14)), in: .rect(cornerRadius: 10, style: .continuous))
    }

    @ViewBuilder
    private var tunnelListSection: some View {
        if availableTunnels.isEmpty {
            HStack(spacing: 10) {
                Image(systemName: "shield.slash")
                    .font(.body)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("macMenuTitle"))
                        .font(.subheadline.weight(.semibold))
                    Text("No tunnels configured yet")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .glassEffect(.regular, in: .rect(cornerRadius: 12, style: .continuous))
        } else if visibleTunnels.isEmpty {
            Text("No matching tunnels")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 12)
        } else if visibleTunnels.count <= 6 {
            VStack(spacing: 4) {
                ForEach(visibleTunnels) { snapshot in
                    tunnelRow(for: snapshot)
                }
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(visibleTunnels) { snapshot in
                        tunnelRow(for: snapshot)
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(height: 276)
            .scrollEdgeEffectStyle(.soft, for: .all)
        }
    }

    @ViewBuilder
    private func tunnelRow(for snapshot: TunnelRowSnapshot) -> some View {
        MenuBarTunnelRow(
            snapshot: snapshot,
            detail: appModel.detailSnapshot(for: snapshot.id)
        ) {
            if let tunnel = appModel.tunnel(for: snapshot.id) {
                appModel.toggleTunnel(tunnel)
            }
        }
    }

    @ViewBuilder
    private var footerActions: some View {
        VStack(spacing: 8) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        openMainWindow()
                    } label: {
                        Label(tr("macMenuManageTunnels"), systemImage: "macwindow")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.regular)

                    Button {
                        openMainWindow()
                        appModel.presentImportPanel()
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .buttonStyle(.glass)
                    .help(tr("macMenuImportTunnels"))

                    Button {
                        openMainWindow()
                        appModel.showLogViewer()
                    } label: {
                        Image(systemName: "text.alignleft")
                    }
                    .buttonStyle(.glass)
                    .help(tr("macMenuViewLog"))
                }
            }

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        AppDelegate.shared?.aboutClicked()
                    } label: {
                        Image(systemName: "info.circle")
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .help(tr("macMenuAbout"))

                    Spacer()

                    Button {
                        AppDelegate.shared?.quit()
                    } label: {
                        Image(systemName: "power")
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .help(tr("macMenuQuit"))
                }
            }
        }
    }

    private func openMainWindow() {
        AppDelegate.shared?.setDockIconAndMainMenuVisibility(isVisible: true) {
            openWindow(id: WireGuardWindowID.manageTunnels)
            NSApp.activate()
        }
    }
}

private struct MenuBarTunnelRow: View {
    let snapshot: TunnelRowSnapshot
    let detail: TunnelDetailSnapshot?
    let action: () -> Void

    @ViewState private var isHovered = false

    private var isActive: Bool {
        snapshot.status == .active
    }

    private var subtitleText: String? {
        if isActive {
            if !snapshot.addressesSummary.isEmpty {
                return "\(snapshot.localizedStatusText) · \(snapshot.addressesSummary)"
            }
            return snapshot.localizedStatusText
        }
        if snapshot.isTransitional {
            return snapshot.localizedStatusText
        }
        if snapshot.isActivateOnDemandEnabled {
            return tr("tunnelListCaptionOnDemand")
        }
        return snapshot.addressesSummary.isEmpty ? nil : snapshot.addressesSummary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                HStack(spacing: 10) {
                    if snapshot.isTransitional {
                        ProgressView()
                            .controlSize(.mini)
                            .frame(width: 15, height: 15)
                    } else {
                        TunnelStatusDot(snapshot: snapshot, size: 8)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(snapshot.name)
                            .font(.subheadline.weight(isActive ? .semibold : .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if let subtitle = subtitleText {
                            Text(subtitle)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(isActive ? .green : .secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if snapshot.canToggle {
                        action()
                    }
                }

                Toggle("", isOn: Binding(
                    get: { snapshot.isSwitchOn },
                    set: { newValue in
                        if newValue != snapshot.isSwitchOn {
                            action()
                        }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(!snapshot.canToggle)
            }

            if isActive {
                HStack(spacing: 10) {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(.blue)
                        Text(detail?.totalRxBytes ?? "0 B")
                            .font(.caption2.weight(.medium).monospacedDigit())
                    }
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(.purple)
                        Text(detail?.totalTxBytes ?? "0 B")
                            .font(.caption2.weight(.medium).monospacedDigit())
                    }
                    Spacer(minLength: 2)
                    if let handshake = detail?.latestHandshake, !handshake.isEmpty {
                        HStack(spacing: 3) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.caption2)
                                .foregroundStyle(.green)
                            Text(handshake)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.leading, 22)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background {
            if isActive {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.green.opacity(isHovered ? 0.18 : 0.12))
                    .overlay {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(Color.green.opacity(0.28), lineWidth: 1)
                    }
            } else {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.08) : Color.primary.opacity(0.03))
            }
        }
        .onHover { hovering in
            isHovered = hovering
        }
    }
}
