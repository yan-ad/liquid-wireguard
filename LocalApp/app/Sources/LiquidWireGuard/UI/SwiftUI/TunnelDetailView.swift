// SPDX-License-Identifier: MIT
// Copyright © 2018-2023 WireGuard LLC. All Rights Reserved.

import SwiftUI

struct TunnelDetailView: View {
    let appModel: WireGuardAppModel
    let tunnel: TunnelContainer
    let snapshot: TunnelRowSnapshot
    let detail: TunnelDetailSnapshot

    private var visualStatus: TunnelVisualStatus {
        TunnelVisualStatus(snapshot: snapshot)
    }

    private var actionButtonTint: Color {
        if snapshot.isTransitional {
            return .orange
        }
        if snapshot.hasOnDemandRules {
            return snapshot.isActivateOnDemandEnabled ? .red : .green
        }
        return snapshot.status == .active ? .red : .green
    }

    private var actionButtonSymbol: String {
        if snapshot.hasOnDemandRules {
            return snapshot.isActivateOnDemandEnabled ? "bolt.slash.fill" : "bolt.shield.fill"
        }
        return snapshot.status == .active ? "stop.fill" : "play.fill"
    }

    private var extraPeers: [TunnelDetailSnapshot.PeerSnapshot] {
        Array(detail.peers.dropFirst())
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                fullWidthActionButton

                telemetryStrip

                if let firstPeer = detail.peers.first {
                    HStack(alignment: .top, spacing: 14) {
                        interfaceCard(isStacked: true)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                        peerCard(firstPeer, isStacked: true, includeTransferRows: false)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                } else {
                    interfaceCard(isStacked: false)
                }

                if !extraPeers.isEmpty {
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 14, alignment: .top),
                            GridItem(.flexible(), spacing: 14, alignment: .top)
                        ],
                        spacing: 14
                    ) {
                        ForEach(extraPeers) { peer in
                            peerCard(peer, isStacked: true, includeTransferRows: true)
                        }
                    }
                }

                onDemandCard
            }
            .padding(20)
            .frame(maxWidth: 960, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .scrollEdgeEffectStyle(.soft, for: .all)
        .background {
            ambientBackdrop
                .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private var ambientBackdrop: some View {
        LinearGradient(
            colors: [
                visualStatus.tintColor.opacity(visualStatus == .inactive ? 0.04 : 0.12),
                Color.clear
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .backgroundExtensionEffect()
        .animation(.smooth(duration: 0.45), value: snapshot.status)
    }

    @ViewBuilder
    private var fullWidthActionButton: some View {
        GlassEffectContainer {
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    appModel.toggleTunnel(tunnel)
                }
            } label: {
                HStack(spacing: 10) {
                    if snapshot.isTransitional {
                        ProgressView()
                            .controlSize(.small)
                            .transition(.scale.combined(with: .opacity))
                    } else {
                        Image(systemName: actionButtonSymbol)
                            .font(.body.weight(.semibold))
                            .contentTransition(.symbolEffect(.replace))
                    }

                    Text(snapshot.localizedToggleActionTitle)
                        .font(.headline)
                        .contentTransition(.interpolate)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .buttonStyle(.glassProminent)
            .tint(actionButtonTint)
            .controlSize(.large)
            .disabled(!snapshot.canToggle)
            .help(tr("macToolTipToggleStatus"))
            .animation(.spring(response: 0.38, dampingFraction: 0.82), value: snapshot.status)
            .animation(.spring(response: 0.38, dampingFraction: 0.82), value: snapshot.isActivateOnDemandEnabled)
        }
    }

    @ViewBuilder
    private var telemetryStrip: some View {
        let isActiveMetrics = snapshot.status == .active
        let rxValue = isActiveMetrics ? (detail.totalRxBytes ?? "0 B") : "—"
        let txValue = isActiveMetrics ? (detail.totalTxBytes ?? "0 B") : "—"
        let handshakeValue = isActiveMetrics ? (detail.latestHandshake ?? "—") : "—"

        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                LiveMetricGlassTile(
                    title: tr("tunnelPeerRxBytes"),
                    value: rxValue,
                    systemImage: "arrow.down.circle.fill",
                    tint: .blue,
                    isPlaceholder: !isActiveMetrics
                )

                LiveMetricGlassTile(
                    title: tr("tunnelPeerTxBytes"),
                    value: txValue,
                    systemImage: "arrow.up.circle.fill",
                    tint: .purple,
                    isPlaceholder: !isActiveMetrics
                )

                LiveMetricGlassTile(
                    title: tr("tunnelPeerLastHandshakeTime"),
                    value: handshakeValue,
                    systemImage: "clock.arrow.circlepath",
                    tint: .green,
                    isPlaceholder: !isActiveMetrics
                )
            }
        }
    }

    @ViewBuilder
    private func interfaceCard(isStacked: Bool) -> some View {
        let rows = interfaceRows()
        DetailSectionCard(
            title: tr("tunnelSectionTitleInterface"),
            systemImage: "network"
        ) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                KeyValueDetailRow(
                    label: row.label,
                    value: row.value,
                    isMonospaced: row.isMonospaced,
                    isCopyable: row.isCopyable,
                    isStacked: isStacked,
                    showDivider: index < rows.count - 1
                )
            }
            Spacer(minLength: 0)
        }
    }

    private func interfaceRows() -> [(label: String, value: String, isMonospaced: Bool, isCopyable: Bool)] {
        var rows: [(String, String, Bool, Bool)] = []
        if !detail.publicKey.isEmpty {
            rows.append((tr("tunnelInterfacePublicKey"), detail.publicKey, true, true))
        }
        if !detail.addresses.isEmpty {
            rows.append((tr("tunnelInterfaceAddresses"), detail.addresses, true, true))
        }
        if !detail.listenPort.isEmpty {
            rows.append((tr("tunnelInterfaceListenPort"), detail.listenPort, true, false))
        }
        if !detail.mtu.isEmpty {
            rows.append((tr("tunnelInterfaceMTU"), detail.mtu, true, false))
        }
        if !detail.dns.isEmpty {
            rows.append((tr("tunnelInterfaceDNS"), detail.dns, true, true))
        }
        return rows
    }

    @ViewBuilder
    private func peerCard(_ peer: TunnelDetailSnapshot.PeerSnapshot, isStacked: Bool, includeTransferRows: Bool) -> some View {
        let rows = peerRows(for: peer, includeTransferRows: includeTransferRows)
        let title = detail.peers.count > 1
            ? "\(tr("tunnelSectionTitlePeer")) \(peer.index + 1)"
            : tr("tunnelSectionTitlePeer")

        DetailSectionCard(
            title: title,
            systemImage: "server.rack"
        ) {
            if peer.hasPresharedKey {
                Label(tr("tunnelPeerPresharedKeyEnabled"), systemImage: "key.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .glassEffect(.regular, in: .capsule)
            }
        } content: {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                KeyValueDetailRow(
                    label: row.label,
                    value: row.value,
                    isMonospaced: row.isMonospaced,
                    isCopyable: row.isCopyable,
                    isStacked: isStacked,
                    showDivider: index < rows.count - 1
                )
            }
            Spacer(minLength: 0)
        }
    }

    private func peerRows(for peer: TunnelDetailSnapshot.PeerSnapshot, includeTransferRows: Bool) -> [(label: String, value: String, isMonospaced: Bool, isCopyable: Bool)] {
        var rows: [(String, String, Bool, Bool)] = []
        if !peer.publicKey.isEmpty {
            rows.append((tr("tunnelPeerPublicKey"), peer.publicKey, true, true))
        }
        if !peer.endpoint.isEmpty {
            rows.append((tr("tunnelPeerEndpoint"), peer.endpoint, true, true))
        }
        if !peer.allowedIPs.isEmpty {
            rows.append((tr("tunnelPeerAllowedIPs"), peer.allowedIPs, true, true))
        }
        if !peer.persistentKeepalive.isEmpty {
            rows.append((tr("tunnelPeerPersistentKeepalive"), peer.persistentKeepalive, false, false))
        }
        if includeTransferRows {
            if !peer.rxBytes.isEmpty {
                rows.append((tr("tunnelPeerRxBytes"), peer.rxBytes, true, false))
            }
            if !peer.txBytes.isEmpty {
                rows.append((tr("tunnelPeerTxBytes"), peer.txBytes, true, false))
            }
            if !peer.lastHandshakeTime.isEmpty {
                rows.append((tr("tunnelPeerLastHandshakeTime"), peer.lastHandshakeTime, false, false))
            }
        }
        return rows
    }

    @ViewBuilder
    private var onDemandCard: some View {
        DetailSectionCard(
            title: tr("tunnelSectionTitleOnDemand"),
            systemImage: "bolt.shield"
        ) {
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("tunnelOnDemandKey"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(detail.onDemandDescription)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let ssidDescription = detail.onDemandSSIDDescription {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("tunnelOnDemandSSIDsKey"))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text(ssidDescription)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.vertical, 2)
        }
    }
}
