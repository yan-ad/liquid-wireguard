// SPDX-License-Identifier: MIT
// Copyright © 2018-2023 WireGuard LLC. All Rights Reserved.

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct LogViewerSheet: View {
    @Environment(\.dismiss) private var dismiss

    private struct DisplayedLogEntry: Identifiable {
        let id: Int
        let timestamp: String
        let message: String

        var fullLine: String {
            "\(timestamp) \(message)"
        }
    }

    @State private var logHelper: LogViewHelper?
    @State private var entries: [DisplayedLogEntry] = []
    @State private var selectedEntryIDs: Set<Int> = []
    @State private var filterText: String = ""
    @State private var autoScroll: Bool = true
    @State private var isInitialLoading: Bool = true
    @State private var isFetching: Bool = false
    @State private var didCopy: Bool = false

    private var filteredEntries: [DisplayedLogEntry] {
        let query = filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return entries }
        return entries.filter {
            $0.message.localizedCaseInsensitiveContains(query) ||
            $0.timestamp.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().opacity(0.6)
            logContentView
            Divider().opacity(0.6)
            footerBar
        }
        .frame(minWidth: 700, idealWidth: 820, minHeight: 460, idealHeight: 560)
        .task {
            await startPollingLogs()
        }
    }

    @ViewBuilder
    private var headerBar: some View {
        HStack(spacing: 12) {
            Label(tr("logViewTitle"), systemImage: "text.alignleft")
                .font(.title3.weight(.semibold))

            Spacer()

            TextField("Filter log…", text: $filterText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 220)

            Toggle(isOn: $autoScroll) {
                Image(systemName: "arrow.down.to.line")
            }
            .toggleStyle(.button)
            .buttonStyle(.glass)
            .help("Auto-scroll to latest entry")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var logContentView: some View {
        ZStack {
            if isInitialLoading && entries.isEmpty {
                VStack(spacing: 10) {
                    ProgressView()
                    Text(tr("logViewTitle"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredEntries.isEmpty {
                ContentUnavailableView(
                    tr("logViewTitle"),
                    systemImage: "doc.text.magnifyingglass",
                    description: Text(filterText.isEmpty ? "No log entries yet." : "No matching log entries.")
                )
            } else {
                ScrollViewReader { proxy in
                    Table(filteredEntries, selection: $selectedEntryIDs) {
                        TableColumn(tr("macLogColumnTitleTime")) { entry in
                            Text(entry.timestamp)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                        .width(min: 170, ideal: 190, max: 230)

                        TableColumn(tr("macLogColumnTitleLogMessage")) { entry in
                            Text(entry.message)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                    .scrollEdgeEffectStyle(.soft, for: .all)
                    .onChange(of: entries.count) { _, _ in
                        if autoScroll, let lastID = filteredEntries.last?.id {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var footerBar: some View {
        HStack(spacing: 12) {
            Button(tr("macLogButtonTitleClose")) {
                dismiss()
            }
            .buttonStyle(.glass)
            .keyboardShortcut(.cancelAction)

            Spacer()

            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        copyLogEntries()
                    } label: {
                        Label(
                            didCopy ? "Copied" : tr("macMenuCopy"),
                            systemImage: didCopy ? "checkmark" : "doc.on.doc"
                        )
                    }
                    .buttonStyle(.glass)
                    .disabled(filteredEntries.isEmpty)

                    Button {
                        saveLogToFile()
                    } label: {
                        Label(tr("macLogButtonTitleSave"), systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(isInitialLoading)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private func startPollingLogs() async {
        if logHelper == nil {
            logHelper = LogViewHelper(logFilePath: FileManager.logFileURL?.path)
        }
        if logHelper == nil {
            isInitialLoading = false
            return
        }

        while !Task.isCancelled {
            fetchNewEntries()
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private func fetchNewEntries() {
        guard !isFetching, let helper = logHelper else { return }
        isFetching = true
        helper.fetchLogEntriesSinceLastFetch { fetched in
            Task { @MainActor in
                isFetching = false
                isInitialLoading = false
                guard !fetched.isEmpty else { return }
                let startID = entries.count
                let mapped = fetched.enumerated().map { offset, entry in
                    DisplayedLogEntry(
                        id: startID + offset,
                        timestamp: entry.timestamp,
                        message: entry.message
                    )
                }
                entries.append(contentsOf: mapped)
            }
        }
    }

    private func copyLogEntries() {
        let lines: [String]
        if !selectedEntryIDs.isEmpty {
            lines = filteredEntries
                .filter { selectedEntryIDs.contains($0.id) }
                .map(\.fullLine)
        } else {
            lines = filteredEntries.map(\.fullLine)
        }
        let text = lines.joined(separator: "\n") + "\n"
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        withAnimation(.snappy) { didCopy = true }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation(.snappy) { didCopy = false }
        }
    }

    private func saveLogToFile() {
        let savePanel = NSSavePanel()
        savePanel.prompt = tr("macSheetButtonExportLog")
        savePanel.nameFieldLabel = tr("macNameFieldExportLog")
        savePanel.allowedContentTypes = [.plainText]

        let dateFormatter = ISO8601DateFormatter()
        dateFormatter.formatOptions = [.withFullDate, .withTime, .withTimeZone]
        let timeStampString = dateFormatter.string(from: Date())
        savePanel.nameFieldStringValue = "wireguard-log-\(timeStampString).txt"

        let window = AppDelegate.shared?.manageTunnelsWindow() ?? NSApp.keyWindow
        let handleResponse: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let destinationURL = savePanel.url else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                let isWritten = Logger.global?.writeLog(to: destinationURL.path) ?? false
                Task { @MainActor in
                    if !isWritten {
                        ErrorPresenter.showErrorAlert(
                            title: tr("alertUnableToWriteLogTitle"),
                            message: tr("alertUnableToWriteLogMessage"),
                            from: window
                        )
                    } else {
                        dismiss()
                    }
                }
            }
        }

        if let window = window, window.isVisible {
            savePanel.beginSheetModal(for: window, completionHandler: handleResponse)
        } else {
            handleResponse(savePanel.runModal())
        }
    }
}
