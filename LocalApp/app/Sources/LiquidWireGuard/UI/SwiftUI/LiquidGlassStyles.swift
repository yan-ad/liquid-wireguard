// SPDX-License-Identifier: MIT
// Copyright © 2018-2023 WireGuard LLC. All Rights Reserved.

import AppKit
import SwiftUI

/// Explicit alias to the SwiftUI.State property wrapper so Command Line Tools builds
/// without Xcode's SwiftUIMacros plugin compile cleanly on macOS 27+.
typealias ViewState<Value> = SwiftUI.State<Value>

enum TunnelVisualStatus {
    case active
    case transitional
    case onDemandArmed
    case inactive

    init(snapshot: TunnelRowSnapshot) {
        switch snapshot.status {
        case .active, .restarting, .reasserting:
            self = .active
        case .activating, .waiting, .deactivating:
            self = .transitional
        case .inactive:
            self = snapshot.isActivateOnDemandEnabled ? .onDemandArmed : .inactive
        }
    }

    var tintColor: Color {
        switch self {
        case .active: return .green
        case .transitional: return .orange
        case .onDemandArmed: return .yellow
        case .inactive: return .secondary
        }
    }

    var symbolName: String {
        switch self {
        case .active: return "checkmark.shield.fill"
        case .transitional: return "arrow.trianglehead.2.clockwise.rotate.90.circle.fill"
        case .onDemandArmed: return "bolt.shield.fill"
        case .inactive: return "shield.slash"
        }
    }
}

struct TunnelStatusDot: View {
    let snapshot: TunnelRowSnapshot
    var size: CGFloat = 9

    private var visualStatus: TunnelVisualStatus {
        TunnelVisualStatus(snapshot: snapshot)
    }

    var body: some View {
        ZStack {
            if visualStatus == .active {
                Circle()
                    .fill(visualStatus.tintColor.opacity(0.28))
                    .frame(width: size + 6, height: size + 6)
            }
            Circle()
                .fill(visualStatus.tintColor)
                .frame(width: size, height: size)
                .overlay {
                    if visualStatus == .inactive {
                        Circle()
                            .strokeBorder(.secondary.opacity(0.5), lineWidth: 1)
                    }
                }
        }
        .frame(width: size + 6, height: size + 6)
        .animation(.smooth(duration: 0.25), value: snapshot.status)
    }
}

struct TunnelStatusPill: View {
    let snapshot: TunnelRowSnapshot

    private var visualStatus: TunnelVisualStatus {
        TunnelVisualStatus(snapshot: snapshot)
    }

    var body: some View {
        HStack(spacing: 6) {
            if snapshot.isTransitional {
                ProgressView()
                    .controlSize(.mini)
            } else {
                TunnelStatusDot(snapshot: snapshot, size: 8)
            }
            Text(snapshot.localizedStatusDescription)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .glassEffect(
            visualStatus == .inactive
                ? .regular
                : .regular.tint(visualStatus.tintColor.opacity(0.22)),
            in: .capsule
        )
    }
}

struct DetailSectionCard<HeaderAccessory: View, Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder let headerAccessory: HeaderAccessory
    @ViewBuilder let content: Content

    init(
        title: String,
        systemImage: String,
        @ViewBuilder headerAccessory: () -> HeaderAccessory = { EmptyView() },
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.systemImage = systemImage
        self.headerAccessory = headerAccessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.headline)
                Spacer(minLength: 8)
                headerAccessory
            }

            VStack(alignment: .leading, spacing: 0) {
                content
            }
        }
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.regularMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(.primary.opacity(0.08), lineWidth: 1)
                }
        }
    }
}

struct KeyValueDetailRow: View {
    let label: String
    let value: String
    var isMonospaced = false
    var isCopyable = false
    var isStacked = false
    var showDivider = true

    @ViewState private var didCopy = false

    var body: some View {
        VStack(spacing: 0) {
            if isStacked {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(label)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)

                        Text(value)
                            .font(isMonospaced ? .system(.footnote, design: .monospaced) : .subheadline)
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if isCopyable {
                        copyButton
                    }
                }
                .padding(.vertical, 7)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(label)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(width: 110, alignment: .trailing)

                    Text(value)
                        .font(isMonospaced ? .system(.subheadline, design: .monospaced) : .subheadline)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if isCopyable {
                        copyButton
                    }
                }
                .padding(.vertical, 7)
            }

            if showDivider {
                Divider()
                    .opacity(0.5)
            }
        }
    }

    @ViewBuilder
    private var copyButton: some View {
        Button {
            copyToPasteboard(value)
            withAnimation(.snappy) {
                didCopy = true
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                withAnimation(.snappy) {
                    didCopy = false
                }
            }
        } label: {
            Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                .font(.caption.weight(.semibold))
                .foregroundStyle(didCopy ? .green : .secondary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 22, height: 22)
        }
        .buttonStyle(.glass)
        .help(tr("macMenuCopy"))
    }

    private func copyToPasteboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}

struct LiveMetricGlassTile: View {
    let title: String
    let value: String
    let systemImage: String
    let tint: Color
    var isPlaceholder = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(isPlaceholder ? Color.secondary.opacity(0.6) : tint)
                .frame(width: 28, height: 28)
                .background(
                    (isPlaceholder ? Color.secondary.opacity(0.1) : tint.opacity(0.14)),
                    in: Circle()
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(value)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(isPlaceholder ? .tertiary : .primary)
                    .contentTransition(.numericText())
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .glassEffect(.regular, in: .rect(cornerRadius: 14, style: .continuous))
        .animation(.smooth(duration: 0.25), value: isPlaceholder)
    }
}
