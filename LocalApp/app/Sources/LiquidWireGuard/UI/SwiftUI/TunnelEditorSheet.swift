// SPDX-License-Identifier: MIT
// Copyright © 2018-2023 WireGuard LLC. All Rights Reserved.

import AppKit
import CoreWLAN
import SwiftUI

struct TunnelEditorSheet: View {
    let tunnelsManager: TunnelsManager
    let tunnel: TunnelContainer?
    let onSaved: (TunnelContainer) -> Void

    @Environment(\.dismiss) private var dismiss

    @ViewState private var name: String = ""
    @ViewState private var confText: String = ""
    @ViewState private var externalConfRevision: Int = 0
    @ViewState private var derivedPublicKey: String = ""
    @ViewState private var hasSyntaxError: Bool = false
    @ViewState private var singlePeerAllowedIPs: [String]?

    @ViewState private var isEthernetOnDemand: Bool = false
    @ViewState private var isWiFiOnDemand: Bool = false
    @ViewState private var ssidOption: ActivateOnDemandViewModel.OnDemandSSIDOption = .anySSID
    @ViewState private var selectedSSIDs: [String] = []
    @ViewState private var newSSIDInput: String = ""
    @ViewState private var availableSSIDs: [String] = []

    @ViewState private var shouldShowExcludePrivateIPs: Bool = false
    @ViewState private var isExcludePrivateIPsOn: Bool = false
    @ViewState private var dnsServersAddedToAllowedIPs: String?

    @ViewState private var isSaving: Bool = false
    @ViewState private var didCopyPublicKey: Bool = false

    private var sheetTitle: String {
        tunnel == nil ? tr("newTunnelViewTitle") : tr("editTunnelViewTitle")
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().opacity(0.6)

            VStack(alignment: .leading, spacing: 14) {
                metadataCard
                onDemandEditorCard
                configEditorSection
            }
            .padding(20)
            .disabled(isSaving)

            Divider().opacity(0.6)
            footerBar
        }
        .frame(minWidth: 640, idealWidth: 720, minHeight: 540, idealHeight: 620)
        .onAppear {
            populateInitialState()
        }
    }

    @ViewBuilder
    private var headerBar: some View {
        HStack(spacing: 10) {
            Image(systemName: tunnel == nil ? "plus.circle.fill" : "slider.horizontal.3")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Color.accentColor)
            Text(sheetTitle)
                .font(.title3.weight(.semibold))
            Spacer()
            if hasSyntaxError {
                Label("Syntax error", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .glassEffect(.regular.tint(.red.opacity(0.16)), in: .capsule)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var metadataCard: some View {
        VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Text(tr(format: "macFieldKey (%@)", TunnelViewModel.InterfaceField.name.localizedUIString))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 110, alignment: .trailing)

                TextField(tr("tunnelEditPlaceholderTextRequired"), text: $name)
                    .textFieldStyle(.roundedBorder)
            }

            HStack(alignment: .center, spacing: 12) {
                Text(tr(format: "macFieldKey (%@)", TunnelViewModel.InterfaceField.publicKey.localizedUIString))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 110, alignment: .trailing)

                Text(derivedPublicKey.isEmpty ? "—" : derivedPublicKey)
                    .font(.system(.subheadline, design: .monospaced))
                    .foregroundStyle(derivedPublicKey.isEmpty ? .tertiary : .primary)
                    .textSelection(.enabled)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if !derivedPublicKey.isEmpty {
                    Button {
                        let pasteboard = NSPasteboard.general
                        pasteboard.clearContents()
                        pasteboard.setString(derivedPublicKey, forType: .string)
                        withAnimation(.snappy) { didCopyPublicKey = true }
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.5))
                            withAnimation(.snappy) { didCopyPublicKey = false }
                        }
                    } label: {
                        Image(systemName: didCopyPublicKey ? "checkmark" : "doc.on.doc")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(didCopyPublicKey ? .green : .secondary)
                    }
                    .buttonStyle(.glass)
                    .help(tr("macMenuCopy"))
                }
            }
        }
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.regularMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(.primary.opacity(0.08), lineWidth: 1)
                }
        }
    }

    @ViewBuilder
    private var onDemandEditorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Text(tr("macFieldOnDemand"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 110, alignment: .trailing)

                Toggle(tr("tunnelOnDemandEthernet"), isOn: $isEthernetOnDemand)
                    .toggleStyle(.checkbox)

                Toggle(tr("tunnelOnDemandWiFi"), isOn: $isWiFiOnDemand)
                    .toggleStyle(.checkbox)

                if isWiFiOnDemand {
                    Picker("", selection: $ssidOption) {
                        Text(ActivateOnDemandViewModel.OnDemandSSIDOption.anySSID.localizedUIString)
                            .tag(ActivateOnDemandViewModel.OnDemandSSIDOption.anySSID)
                        Text(ActivateOnDemandViewModel.OnDemandSSIDOption.onlySpecificSSIDs.localizedUIString)
                            .tag(ActivateOnDemandViewModel.OnDemandSSIDOption.onlySpecificSSIDs)
                        Text(ActivateOnDemandViewModel.OnDemandSSIDOption.exceptSpecificSSIDs.localizedUIString)
                            .tag(ActivateOnDemandViewModel.OnDemandSSIDOption.exceptSpecificSSIDs)
                    }
                    .labelsHidden()
                    .frame(maxWidth: 190)
                }

                Spacer(minLength: 0)
            }

            if isWiFiOnDemand && ssidOption != .anySSID {
                HStack(alignment: .top, spacing: 12) {
                    Text(tr("macFieldOnDemandSSIDs"))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 110, alignment: .trailing)
                        .padding(.top, 4)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            TextField(tr("tunnelOnDemandSSIDTextFieldPlaceholder"), text: $newSSIDInput)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit {
                                    addSSID(newSSIDInput)
                                }

                            Button(tr("tunnelOnDemandAddMessageAddNewSSID")) {
                                addSSID(newSSIDInput)
                            }
                            .buttonStyle(.glass)
                            .disabled(newSSIDInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                            let suggestedSSIDs = availableSSIDs.filter { !selectedSSIDs.contains($0) }
                            if let connectedSSID = suggestedSSIDs.first {
                                Button(tr(format: "tunnelOnDemandAddMessageAddConnectedSSID (%@)", connectedSSID)) {
                                    addSSID(connectedSSID)
                                }
                                .buttonStyle(.glass)
                            }
                        }

                        if !selectedSSIDs.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(selectedSSIDs, id: \.self) { ssid in
                                        HStack(spacing: 5) {
                                            Text(ssid)
                                                .font(.caption.weight(.medium))
                                            Button {
                                                selectedSSIDs.removeAll { $0 == ssid }
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .glassEffect(.regular, in: .capsule)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.regularMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(.primary.opacity(0.08), lineWidth: 1)
                }
        }
    }

    @ViewBuilder
    private var configEditorSection: some View {
        ConfEditorTextView(
            text: $confText,
            externalRevision: externalConfRevision,
            onSyntaxStateChanged: { hasError, privateKey, allowedIPs in
                hasSyntaxError = hasError
                if let privateKeyString = privateKey,
                   let key = PrivateKey(base64Key: privateKeyString) {
                    derivedPublicKey = key.publicKey.base64Key
                } else {
                    derivedPublicKey = ""
                }
                singlePeerAllowedIPs = allowedIPs
                updateExcludePrivateIPsVisibility(singlePeerAllowedIPs: allowedIPs)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    hasSyntaxError ? Color.red.opacity(0.55) : Color.primary.opacity(0.12),
                    lineWidth: 1
                )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var footerBar: some View {
        HStack(spacing: 12) {
            if shouldShowExcludePrivateIPs {
                Toggle(tr("tunnelPeerExcludePrivateIPs"), isOn: Binding(
                    get: { isExcludePrivateIPsOn },
                    set: { newValue in
                        toggleExcludePrivateIPs(isOn: newValue)
                    }
                ))
                .toggleStyle(.checkbox)
                .disabled(isSaving)
            }

            Spacer()

            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button(tr("macEditDiscard")) {
                        dismiss()
                    }
                    .buttonStyle(.glass)
                    .keyboardShortcut(.cancelAction)
                    .disabled(isSaving)

                    Button {
                        handleSave()
                    } label: {
                        HStack(spacing: 6) {
                            if isSaving {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            Text(tr("macEditSave"))
                        }
                    }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut("s", modifiers: [.command])
                    .disabled(hasSyntaxError || isSaving)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: - Logic

    private func populateInitialState() {
        availableSSIDs = CWWiFiClient.shared().interfaces()?.compactMap { $0.ssid() } ?? []

        let onDemandVM = tunnel.map { ActivateOnDemandViewModel(tunnel: $0) } ?? ActivateOnDemandViewModel()
        isEthernetOnDemand = onDemandVM.isNonWiFiInterfaceEnabled
        isWiFiOnDemand = onDemandVM.isWiFiInterfaceEnabled
        ssidOption = onDemandVM.ssidOption
        selectedSSIDs = onDemandVM.selectedSSIDs

        if let tunnel = tunnel, let config = tunnel.tunnelConfiguration {
            name = tunnel.name
            confText = config.asWgQuickConfig()
            derivedPublicKey = config.interface.privateKey.publicKey.base64Key
            let singlePeer = config.peers.count == 1 ? config.peers.first : nil
            let allowedIPs = singlePeer?.allowedIPs.map { $0.stringRepresentation }
            singlePeerAllowedIPs = allowedIPs
            updateExcludePrivateIPsVisibility(singlePeerAllowedIPs: allowedIPs)
            dnsServersAddedToAllowedIPs = isExcludePrivateIPsOn
                ? config.interface.dns.map { $0.stringRepresentation }.joined(separator: ", ")
                : nil
        } else {
            let privateKey = PrivateKey()
            name = ""
            derivedPublicKey = privateKey.publicKey.base64Key
            confText = "[Interface]\nPrivateKey = \(privateKey.base64Key)\n"
            updateExcludePrivateIPsVisibility(singlePeerAllowedIPs: nil)
            dnsServersAddedToAllowedIPs = nil
        }
        externalConfRevision += 1
    }

    private func addSSID(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !selectedSSIDs.contains(trimmed) {
            selectedSSIDs.append(trimmed)
        }
        newSSIDInput = ""
    }

    private func updateExcludePrivateIPsVisibility(singlePeerAllowedIPs: [String]?) {
        let shouldAllow: Bool
        let isExcluded: Bool
        if let allowedIPs = singlePeerAllowedIPs {
            (shouldAllow, isExcluded) = TunnelViewModel.PeerData.excludePrivateIPsFieldStates(
                isSinglePeer: true,
                allowedIPs: Set(allowedIPs)
            )
        } else {
            (shouldAllow, isExcluded) = TunnelViewModel.PeerData.excludePrivateIPsFieldStates(
                isSinglePeer: false,
                allowedIPs: Set()
            )
        }
        shouldShowExcludePrivateIPs = shouldAllow
        isExcludePrivateIPsOn = isExcluded
    }

    private func toggleExcludePrivateIPs(isOn: Bool) {
        guard let config = try? TunnelConfiguration(fromWgQuickConfig: confText, called: name) else { return }
        let tunnelViewModel = TunnelViewModel(tunnelConfiguration: config)
        tunnelViewModel.peersData.first?.excludePrivateIPsValueChanged(
            isOn: isOn,
            dnsServers: tunnelViewModel.interfaceData[.dns],
            oldDNSServers: dnsServersAddedToAllowedIPs
        )
        if let modifiedConfig = tunnelViewModel.asWgQuickConfig() {
            confText = modifiedConfig
            externalConfRevision += 1
            isExcludePrivateIPsOn = isOn
            dnsServersAddedToAllowedIPs = isOn ? tunnelViewModel.interfaceData[.dns] : nil
        }
    }

    private func handleSave() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            ErrorPresenter.showErrorAlert(title: tr("macAlertNameIsEmpty"), message: "", from: nil)
            return
        }

        let isSameTunnel = (tunnel != nil && tunnel?.name == trimmedName)
        guard isSameTunnel || tunnelsManager.tunnel(named: trimmedName) == nil else {
            ErrorPresenter.showErrorAlert(
                title: tr(format: "macAlertDuplicateName (%@)", trimmedName),
                message: "",
                from: nil
            )
            return
        }

        let onDemandVM = ActivateOnDemandViewModel()
        onDemandVM.isNonWiFiInterfaceEnabled = isEthernetOnDemand
        onDemandVM.isWiFiInterfaceEnabled = isWiFiOnDemand
        onDemandVM.ssidOption = ssidOption
        onDemandVM.selectedSSIDs = selectedSSIDs
        let onDemandOption = onDemandVM.toOnDemandOption()

        var tunnelConfiguration: TunnelConfiguration
        do {
            tunnelConfiguration = try TunnelConfiguration(fromWgQuickConfig: confText, called: trimmedName)
        } catch let error as WireGuardAppError {
            ErrorPresenter.showErrorAlert(error: error, from: nil)
            return
        } catch {
            ErrorPresenter.showErrorAlert(title: tr("alertBadConfigImportTitle"), message: error.localizedDescription, from: nil)
            return
        }

        if isExcludePrivateIPsOn,
           tunnelConfiguration.peers.count == 1,
           let dnsServersAddedToAllowedIPs = dnsServersAddedToAllowedIPs {
            let tunnelViewModel = TunnelViewModel(tunnelConfiguration: tunnelConfiguration)
            let originalAllowedIPs = tunnelViewModel.peersData[0][.allowedIPs]
                .splitToArray(trimmingCharacters: .whitespacesAndNewlines)
            let dnsServersInAllowedIPs = TunnelViewModel.PeerData.normalizedIPAddressRangeStrings(
                dnsServersAddedToAllowedIPs.splitToArray(trimmingCharacters: .whitespacesAndNewlines)
            )
            let dnsServersCurrent = TunnelViewModel.PeerData.normalizedIPAddressRangeStrings(
                tunnelViewModel.interfaceData[.dns].splitToArray(trimmingCharacters: .whitespacesAndNewlines)
            )
            let modifiedAllowedIPs = originalAllowedIPs.filter { !dnsServersInAllowedIPs.contains($0) } + dnsServersCurrent
            tunnelViewModel.peersData[0][.allowedIPs] = modifiedAllowedIPs.joined(separator: ", ")
            if case .saved(let modifiedConfig) = tunnelViewModel.save() {
                tunnelConfiguration = modifiedConfig
            }
        }

        isSaving = true

        if let tunnel = tunnel {
            tunnelsManager.modify(
                tunnel: tunnel,
                tunnelConfiguration: tunnelConfiguration,
                onDemandOption: onDemandOption
            ) { error in
                Task { @MainActor in
                    isSaving = false
                    if let error = error {
                        ErrorPresenter.showErrorAlert(error: error, from: nil)
                        return
                    }
                    onSaved(tunnel)
                    dismiss()
                }
            }
        } else {
            tunnelsManager.add(
                tunnelConfiguration: tunnelConfiguration,
                onDemandOption: onDemandOption
            ) { result in
                Task { @MainActor in
                    isSaving = false
                    switch result {
                    case .failure(let error):
                        ErrorPresenter.showErrorAlert(error: error, from: nil)
                    case .success(let createdTunnel):
                        onSaved(createdTunnel)
                        dismiss()
                    }
                }
            }
        }
    }
}

struct ConfEditorTextView: NSViewRepresentable {
    @Binding var text: String
    let externalRevision: Int
    let onSyntaxStateChanged: (Bool, String?, [String]?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        let textView = ConfTextView()
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.autoresizingMask = [.width]
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.textContainerInset = NSSize(width: 10, height: 10)
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        if let textContainer = textView.textContainer {
            textContainer.size = NSSize(width: 480, height: CGFloat.greatestFiniteMagnitude)
            textContainer.widthTracksTextView = true
        }

        scrollView.documentView = textView
        context.coordinator.attach(textView: textView)
        textView.string = text
        context.coordinator.lastAppliedRevision = externalRevision
        context.coordinator.emitState(from: textView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? ConfTextView else { return }
        if context.coordinator.lastAppliedRevision != externalRevision {
            context.coordinator.lastAppliedRevision = externalRevision
            if textView.string != text {
                textView.setConfText(text)
                context.coordinator.emitState(from: textView)
            }
        }
    }

    final class Coordinator: NSObject {
        var parent: ConfEditorTextView
        var lastAppliedRevision: Int = -1
        private var observations: [NSKeyValueObservation] = []
        private var textChangeObserver: NSObjectProtocol?

        init(parent: ConfEditorTextView) {
            self.parent = parent
        }

        deinit {
            if let token = textChangeObserver {
                NotificationCenter.default.removeObserver(token)
            }
        }

        func attach(textView: ConfTextView) {
            observations = [
                textView.observe(\.hasError) { [weak self] tv, _ in
                    self?.emitState(from: tv)
                },
                textView.observe(\.privateKeyString) { [weak self] tv, _ in
                    self?.emitState(from: tv)
                },
                textView.observe(\.singlePeerAllowedIPs) { [weak self] tv, _ in
                    self?.emitState(from: tv)
                }
            ]

            textChangeObserver = NotificationCenter.default.addObserver(
                forName: NSText.didChangeNotification,
                object: textView,
                queue: .main
            ) { [weak self, weak textView] _ in
                guard let self = self, let textView = textView else { return }
                let updated = textView.string
                if self.parent.text != updated {
                    self.parent.text = updated
                }
                self.emitState(from: textView)
            }
        }

        func emitState(from textView: ConfTextView) {
            let hasError = textView.hasError
            let privateKey = textView.privateKeyString
            let allowedIPs = textView.singlePeerAllowedIPs
            DispatchQueue.main.async {
                self.parent.onSyntaxStateChanged(hasError, privateKey, allowedIPs)
            }
        }
    }
}
