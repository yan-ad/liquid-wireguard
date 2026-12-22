// SPDX-License-Identifier: MIT
// Copyright © 2018-2023 WireGuard LLC. All Rights Reserved.

import SwiftUI

struct TunnelDetailView: View {
    let appModel: WireGuardAppModel
    let tunnel: TunnelContainer
    let snapshot: TunnelRowSnapshot
    let detail: TunnelDetailSnapshot

    @Namespace private var glassNamespace

    private var visualStatus: TunnelVisualStatus {
        TunnelVisualStatus(snapshot: snapshot)
    }

    private var primaryButtonTint: Color {
        if snapshot.hasOnDemandRules {
            return snapshot.isActivateOnDemandEnabled ? .red : .accentColor
        }
        return snapshot.status == .active ? .red : .accentColor
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                heroHeaderCard

                if let rx = detail.totalRxBytes, let tx = detail.totalTxBytes {
                    liveTelemetryStrip(rx: rx, tx: tx, handshake: detail.latestHandshake)
                }

                interfaceCard

                ForEach(detail.peers) { peer in
                    peerCard(peer)
                }

                onDemandCard
            }
            .padding(24)
            .frame(maxWidth: 880, alignment: .leading)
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
    private var heroHeaderCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(visualStatus.tintColor.opacity(0.16))
                        .frame(width: 52, height: 52)
                    Image(systemName: visualStatus.symbolName)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(visualStatus.tintColor)
                        .contentTransition(.symbolEffect(.replace))
                }
                .glassEffect(.regular.tint(visualStatus.tintColor.opacity(0.12)), in: .rect(cornerRadius: 16, style: .continuous))

                VStack(alignment: .leading, spacing: 6) {
                    Text(detail.name)
                        .font(.largeTitle.weight(.bold))
                        .lineLimit(1)
                        .textSelection(.enabled)

                    TunnelStatusPill(snapshot: snapshot)
                }

                Spacer(minLength: 12)
            }

            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    Button {
                        appModel.toggleTunnel(tunnel)
                    } label: {
                        HStack(spacing: 8) {
                            if snapshot.isTransitional {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: snapshot.status == .active ? "stop.fill" : "play.fill")
                                    .font(.subheadline.weight(.semibold))
                            }
                            Text(snapshot.localizedToggleActionTitle)
                                .font(.body.weight(.semibold))
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(primaryButtonTint)
                    .controlSize(.large)
                    .disabled(!snapshot.canToggle)
                    .help(tr("macToolTipToggleStatus"))
                    .glassEffectID("toggle-status", in: glassNamespace)

                    Button {
                        appModel.beginEditTunnel(tunnel)
                    } label: {
                        Label(tr("macButtonEdit"), systemImage: "pencil")
                            .font(.body.weight(.medium))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                    .help(tr("macToolTipEditTunnel"))
                    .glassEffectID("edit-tunnel", in: glassNamespace)

                    Spacer(minLength: 0)
                }
            }
        }
        .padding(22)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.regularMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(
                            visualStatus == .active
                                ? Color.green.opacity(0.28)
                                : Color.primary.opacity(0.08),
                            lineWidth: 1
                        )
                }
        }
    }

    @ViewBuilder
    private func liveTelemetryStrip(rx: String, tx: String, handshake: String?) -> some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                LiveMetricGlassTile(
                    title: tr("tunnelPeerRxBytes"),
                    value: rx,
                    systemImage: "arrow.down.circle.fill",
                    tint: .blue
                )

                LiveMetricGlassTile(
                    title: tr("tunnelPeerTxBytes"),
                    value: tx,
                    systemImage: "arrow.up.circle.fill",
                    tint: .purple
                )

                if let handshake = handshake {
                    LiveMetricGlassTile(
                        title: tr("tunnelPeerLastHandshakeTime"),
                        value: handshake,
                        systemImage: "clock.arrow.circlepath",
                        tint: .green
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var interfaceCard: some View {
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
                    showDivider: index < rows.count - 1
                )
            }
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
    private func peerCard(_ peer: TunnelDetailSnapshot.PeerSnapshot) -> some View {
        let rows = peerRows(for: peer)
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
                    showDivider: index < rows.count - 1
                )
            }
        }
    }

    private func peerRows(for peer: TunnelDetailSnapshot.PeerSnapshot) -> [(label: String, value: String, isMonospaced: Bool, isCopyable: Bool)] {
        var rows: [(String, String, Bool, Bool)] = []
        if !peer.publicKey.isEmpty {
            rows.append((tr("tunnelPeerPublicKey"), peer.publicKey, true, true))
        }
        if peer.hasPresharedKey {
            rows.append((tr("tunnelPeerPreSharedKey"), tr("tunnelPeerPresharedKeyEnabled"), false, false))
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
        if !peer.rxBytes.isEmpty {
            rows.append((tr("tunnelPeerRxBytes"), peer.rxBytes, true, false))
        }
        if !peer.txBytes.isEmpty {
            rows.append((tr("tunnelPeerTxBytes"), peer.txBytes, true, false))
        }
        if !peer.lastHandshakeTime.isEmpty {
            rows.append((tr("tunnelPeerLastHandshakeTime"), peer.lastHandshakeTime, false, false))
        }
        return rows
    }

    @ViewBuilder
    private var onDemandCard: some View {
        DetailSectionCard(
            title: tr("tunnelSectionTitleOnDemand"),
            systemImage: "bolt.shield"
        ) {
            KeyValueDetailRow(
                label: tr("tunnelOnDemandKey"),
                value: detail.onDemandDescription,
                showDivider: detail.onDemandSSIDDescription != nil
            )
            if let ssidDescription = detail.onDemandSSIDDescription {
                KeyValueDetailRow(
                    label: tr("tunnelOnDemandSSIDsKey"),
                    value: ssidDescription,
                    showDivider: false
                )
            }
        }
    }
}
