// SPDX-License-Identifier: MIT
// Copyright © 2018-2023 WireGuard LLC. All Rights Reserved.

import SwiftUI

struct ManageTunnelsView: View {
    @Bindable var appModel: WireGuardAppModel

    @State private var isDropTargeted = false

    private var toolbarTitle: String {
        if let selected = appModel.singleSelectedSnapshot {
            return selected.name
        }
        return tr("macWindowTitleManageTunnels")
    }

    private var canEditSelectedTunnel: Bool {
        appModel.singleSelectedSnapshot?.isTunnelAvailableToUser ?? false
    }

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            TunnelSidebarView(appModel: appModel)
        } detail: {
            detailContent
        }
        .navigationTitle(toolbarTitle)
        .toolbar(removing: .title)
        .searchable(
            text: $appModel.searchText,
            placement: .sidebar,
            prompt: tr("macTunnelsMenuTitle")
        )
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
                Text(toolbarTitle)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .contentTransition(.interpolate)
                    .animation(.smooth(duration: 0.2), value: toolbarTitle)
            }
            .sharedBackgroundVisibility(.hidden)

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    appModel.beginEditSelectedTunnel()
                } label: {
                    Label(tr("macButtonEdit"), systemImage: "pencil")
                }
                .disabled(!canEditSelectedTunnel)
                .help(tr("macToolTipEditTunnel"))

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
            appModel.selectTunnelInOperation()
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        if appModel.isLoading {
            ProgressView()
                .controlSize(.large)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if appModel.tunnels.isEmpty {
            EmptyTunnelsView(appModel: appModel)
        } else if appModel.selectedTunnelIDs.count > 1 {
            MultiSelectionDetailView(appModel: appModel, tunnels: appModel.selectedTunnels)
        } else if let tunnel = appModel.singleSelectedTunnel,
                  let snapshot = appModel.singleSelectedSnapshot {
            if tunnel.isTunnelAvailableToUser {
                let detail = appModel.activeDetailSnapshot
                    ?? TunnelDetailSnapshot(tunnel: tunnel, configuration: tunnel.tunnelConfiguration)
                TunnelDetailView(
                    appModel: appModel,
                    tunnel: tunnel,
                    snapshot: snapshot,
                    detail: detail
                )
            } else {
                UnusableTunnelView(appModel: appModel, tunnel: tunnel)
            }
        } else {
            EmptyTunnelsView(appModel: appModel)
        }
    }

    @ViewBuilder
    private var dropOverlay: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                }

            VStack(spacing: 10) {
                Image(systemName: "square.and.arrow.down.on.square.fill")
                    .font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text(tr("macMenuImportTunnels"))
                    .font(.title3.weight(.semibold))
            }
            .padding(24)
            .glassEffect(.regular.tint(Color.accentColor.opacity(0.14)), in: .rect(cornerRadius: 18, style: .continuous))
        }
        .padding(16)
        .allowsHitTesting(false)
    }
}
