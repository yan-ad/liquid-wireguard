// SPDX-License-Identifier: MIT
// Copyright © 2018-2023 WireGuard LLC. All Rights Reserved.

import SwiftUI

struct EmptyTunnelsView: View {
    let appModel: WireGuardAppModel

    var body: some View {
        VStack(spacing: 22) {
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.accentColor.opacity(0.14))
                    .frame(width: 76, height: 76)
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .glassEffect(.regular.tint(Color.accentColor.opacity(0.12)), in: .rect(cornerRadius: 24, style: .continuous))

            VStack(spacing: 6) {
                Text(tr("tunnelsListTitle"))
                    .font(.title.weight(.bold))
                Text(tr("addTunnelMenuHeader"))
                    .font(.body)
                    .foregroundStyle(.secondary)
            }

            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    Button {
                        appModel.presentImportPanel()
                    } label: {
                        Label(tr("macButtonImportTunnels"), systemImage: "square.and.arrow.down")
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)

                    Button {
                        appModel.beginAddEmptyTunnel()
                    } label: {
                        Label(tr("macMenuAddEmptyTunnel"), systemImage: "plus")
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                }
            }
        }
        .padding(36)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct MultiSelectionDetailView: View {
    let appModel: WireGuardAppModel
    let tunnels: [TunnelContainer]

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "checklist")
                .font(.system(size: 36, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 68, height: 68)
                .glassEffect(.regular, in: .rect(cornerRadius: 20, style: .continuous))

            VStack(spacing: 6) {
                Text(tr(format: "tunnelsListSelectedTitle (%d)", tunnels.count))
                    .font(.title2.weight(.bold))

                Text(tunnels.prefix(5).map(\.name).joined(separator: ", ") + (tunnels.count > 5 ? "…" : ""))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
            }

            GlassEffectContainer {
                Button(role: .destructive) {
                    appModel.requestDeleteSelectedTunnels()
                } label: {
                    Label(
                        tr(format: "macButtonDeleteTunnels (%d)", tunnels.count),
                        systemImage: "trash"
                    )
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                }
                .buttonStyle(.glassProminent)
                .tint(.red)
                .controlSize(.large)
            }
        }
        .padding(36)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct UnusableTunnelView: View {
    let appModel: WireGuardAppModel
    let tunnel: TunnelContainer

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 36, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: 68, height: 68)
                .glassEffect(.regular.tint(.orange.opacity(0.14)), in: .rect(cornerRadius: 20, style: .continuous))

            VStack(spacing: 8) {
                Text(tr("macUnusableTunnelMessage"))
                    .font(.headline)
                    .multilineTextAlignment(.center)

                Text(tr("macUnusableTunnelInfo"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
            }

            GlassEffectContainer {
                Button(role: .destructive) {
                    appModel.requestDeleteTunnel(tunnel)
                } label: {
                    Label(tr("macUnusableTunnelButtonTitleDeleteTunnel"), systemImage: "trash")
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                }
                .buttonStyle(.glassProminent)
                .tint(.red)
                .controlSize(.large)
            }
        }
        .padding(36)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
