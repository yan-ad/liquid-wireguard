// SPDX-License-Identifier: MIT
// Copyright © 2018-2023 WireGuard LLC. All Rights Reserved.

import SwiftUI

struct TunnelSidebarView: View {
    @Bindable var appModel: WireGuardAppModel

    var body: some View {
        List(selection: $appModel.selectedTunnelIDs) {
            if appModel.filteredTunnels.isEmpty {
                if !appModel.searchText.isEmpty {
                    ContentUnavailableView.search(text: appModel.searchText)
                        .listRowBackground(Color.clear)
                }
            } else {
                Section(tr("macTunnelsMenuTitle")) {
                    ForEach(appModel.filteredTunnels) { snapshot in
                        TunnelSidebarRow(
                            snapshot: snapshot,
                            onToggle: {
                                if let tunnel = appModel.tunnel(for: snapshot.id),
                                   tunnel.isTunnelAvailableToUser {
                                    appModel.toggleTunnel(tunnel)
                                }
                            }
                        )
                        .tag(snapshot.id)
                        .simultaneousGesture(
                            TapGesture(count: 2).onEnded {
                                if let tunnel = appModel.tunnel(for: snapshot.id),
                                   tunnel.isTunnelAvailableToUser {
                                    appModel.toggleTunnel(tunnel)
                                }
                            }
                        )
                        .contextMenu {
                            rowContextMenu(for: snapshot)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if let tunnel = appModel.tunnel(for: snapshot.id) {
                                Button(role: .destructive) {
                                    appModel.requestDeleteTunnel(tunnel)
                                } label: {
                                    Label(tr("tunnelsListSwipeDeleteButtonTitle"), systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .scrollEdgeEffectStyle(.soft, for: .all)
        .navigationSplitViewColumnWidth(min: 230, ideal: 260, max: 340)
        .toolbar(removing: .sidebarToggle)
        .onDeleteCommand {
            appModel.requestDeleteSelectedTunnels()
        }
    }

    @ViewBuilder
    private func rowContextMenu(for snapshot: TunnelRowSnapshot) -> some View {
        if let tunnel = appModel.tunnel(for: snapshot.id) {
            if snapshot.isTunnelAvailableToUser {
                Button {
                    appModel.toggleTunnel(tunnel)
                } label: {
                    Label(
                        snapshot.localizedToggleActionTitle,
                        systemImage: snapshot.isSwitchOn ? "stop.circle" : "play.circle"
                    )
                }
                .disabled(!snapshot.canToggle)

                Divider()

                Button {
                    appModel.beginEditTunnel(tunnel)
                } label: {
                    Label(tr("macMenuEditTunnel"), systemImage: "pencil")
                }

                Divider()
            }

            Button(role: .destructive) {
                appModel.requestDeleteTunnel(tunnel)
            } label: {
                Label(tr("deleteTunnelConfirmationAlertButtonTitle"), systemImage: "trash")
            }
        }
    }
}

private struct TunnelSidebarRow: View {
    let snapshot: TunnelRowSnapshot
    let onToggle: () -> Void

    private var subtitleText: String {
        if !snapshot.addressesSummary.isEmpty {
            return snapshot.addressesSummary
        }
        return "—"
    }

    var body: some View {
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
                    .font(.body.weight(snapshot.status == .active ? .semibold : .regular))
                    .lineLimit(1)

                Text(subtitleText)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 6)

            if snapshot.isTunnelAvailableToUser {
                Toggle("", isOn: Binding(
                    get: { snapshot.isSwitchOn },
                    set: { newValue in
                        if newValue != snapshot.isSwitchOn {
                            onToggle()
                        }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .disabled(!snapshot.canToggle)
                .help(snapshot.localizedToggleActionTitle)
            } else {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
}
