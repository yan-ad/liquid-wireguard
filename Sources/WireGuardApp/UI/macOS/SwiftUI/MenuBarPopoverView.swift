// SPDX-License-Identifier: MIT
// Copyright © 2018-2023 WireGuard LLC. All Rights Reserved.

import AppKit
import SwiftUI

struct MenuBarPopoverView: View {
    @Bindable var appModel: WireGuardAppModel
    @Environment(\.openWindow) private var openWindow

    @State private var quickFilter = ""

    private var visibleTunnels: [TunnelRowSnapshot] {
        let available = appModel.tunnels.filter(\.isTunnelAvailableToUser)
        let query = quickFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return available }
        return available.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            statusHeaderCard

            if appModel.tunnels.filter(\.isTunnelAvailableToUser).count > 8 {
                TextField("Filter tunnels…", text: $quickFilter)
                    .textFieldStyle(.roundedBorder)
            }

            if !visibleTunnels.isEmpty {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(visibleTunnels) { snapshot in
                            MenuBarTunnelRow(snapshot: snapshot) {
                                if let tunnel = appModel.tunnel(for: snapshot.id) {
                                    appModel.toggleTunnel(tunnel)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxHeight: 230)
                .scrollEdgeEffectStyle(.soft, for: .all)
            }

            Divider().opacity(0.5)

            footerActions
        }
        .padding(14)
        .frame(width: 310)
    }

    @ViewBuilder
    private var statusHeaderCard: some View {
        let current = appModel.currentTunnelSnapshot
        let statusText = current?.localizedStatusText ?? tr("tunnelStatusInactive")
        let isActive = current?.status == .active
        let visualStatus: TunnelVisualStatus = current.map { TunnelVisualStatus(snapshot: $0) } ?? .inactive

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: visualStatus.symbolName)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(visualStatus.tintColor)
                    .frame(width: 30, height: 30)
                    .background(visualStatus.tintColor.opacity(0.14), in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(current?.name ?? tr("macMenuTitle"))
                        .font(.headline)
                        .lineLimit(1)
                    Text(tr(format: "macStatus (%@)", statusText))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 4)

                if isActive {
                    Button(tr("macToggleStatusButtonDeactivate")) {
                        appModel.deactivateCurrentTunnel()
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.red)
                    .controlSize(.small)
                }
            }

            if let current = current, current.status != .inactive {
                Text(current.networksMenuText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(12)
        .glassEffect(
            visualStatus == .inactive
                ? .regular
                : .regular.tint(visualStatus.tintColor.opacity(0.16)),
            in: .rect(cornerRadius: 14, style: .continuous)
        )
    }

    @ViewBuilder
    private var footerActions: some View {
        VStack(spacing: 6) {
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

            HStack {
                Button(tr("macMenuAbout")) {
                    AppDelegate.shared?.aboutClicked()
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)

                Spacer()

                Button(tr("macMenuQuit")) {
                    AppDelegate.shared?.quit()
                }
                .buttonStyle(.plain)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)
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
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            if snapshot.isTransitional {
                ProgressView()
                    .controlSize(.mini)
                    .frame(width: 15, height: 15)
            } else {
                TunnelStatusDot(snapshot: snapshot, size: 8)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(snapshot.name)
                    .font(.subheadline.weight(snapshot.status == .active ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if snapshot.isActivateOnDemandEnabled {
                    Text(tr("tunnelListCaptionOnDemand"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 4)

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
            .controlSize(.mini)
            .disabled(!snapshot.canToggle)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isHovered ? Color.primary.opacity(0.08) : Color.clear)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if snapshot.canToggle {
                action()
            }
        }
        .onHover { hovering in
            isHovered = hovering
        }
    }
}
