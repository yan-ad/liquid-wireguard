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
                        TunnelSidebarRow(snapshot: snapshot)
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
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .scrollEdgeEffectStyle(.soft, for: .all)
        .navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 320)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            sidebarFooterBar
        }
        .onDeleteCommand {
            appModel.requestDeleteSelectedTunnels()
        }
    }

    @ViewBuilder
    private var sidebarFooterBar: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 6) {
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
                    Image(systemName: "plus")
                        .frame(width: 24, height: 22)
                }
                .menuIndicator(.hidden)
                .buttonStyle(.glass)
                .help(tr("addTunnelMenuHeader"))

                Button {
                    appModel.requestDeleteSelectedTunnels()
                } label: {
                    Image(systemName: "minus")
                        .frame(width: 24, height: 22)
                }
                .buttonStyle(.glass)
                .disabled(appModel.selectedTunnelIDs.isEmpty)
                .help(tr("macMenuDeleteSelected"))

                Spacer(minLength: 4)

                Menu {
                    Button {
                        appModel.showLogViewer()
                    } label: {
                        Label(tr("macMenuViewLog"), systemImage: "text.alignleft")
                    }
                    Button {
                        appModel.presentExportZipPanel()
                    } label: {
                        Label(tr("macMenuExportTunnels"), systemImage: "archivebox")
                    }
                    .disabled(appModel.tunnels.isEmpty)
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 24, height: 22)
                }
                .menuIndicator(.hidden)
                .buttonStyle(.glass)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
    }

    @ViewBuilder
    private func rowContextMenu(for snapshot: TunnelRowSnapshot) -> some View {
        if let tunnel = appModel.tunnel(for: snapshot.id) {
            if snapshot.isTunnelAvailableToUser {
                Button(snapshot.localizedToggleActionTitle) {
                    appModel.toggleTunnel(tunnel)
                }
                .disabled(!snapshot.canToggle)

                Divider()

                Button(tr("macMenuEditTunnel")) {
                    appModel.beginEditTunnel(tunnel)
                }
            }

            Button(role: .destructive) {
                appModel.requestDeleteTunnel(tunnel)
            } label: {
                Text(tr("deleteTunnelConfirmationAlertButtonTitle"))
            }
        }
    }
}

private struct TunnelSidebarRow: View {
    let snapshot: TunnelRowSnapshot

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

                if snapshot.isActivateOnDemandEnabled {
                    Text(tr("tunnelListCaptionOnDemand"))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                } else if snapshot.status == .active {
                    Text(tr("tunnelStatusActive"))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.green)
                } else if !snapshot.isTunnelAvailableToUser {
                    Image(systemName: "lock.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
}
