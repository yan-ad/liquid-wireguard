import AppKit
import CLiquidWireGuard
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

    @ViewState private var appLogHelper: LocalAppLogHelper?
    @ViewState private var lastDaemonSeq: UInt64 = 0
    @ViewState private var entries: [DisplayedLogEntry] = []
    @ViewState private var selectedEntryIDs: Set<Int> = []
    @ViewState private var filterText: String = ""
    @ViewState private var autoScroll: Bool = true
    @ViewState private var isInitialLoading: Bool = true
    @ViewState private var didCopy: Bool = false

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
                    .disabled(entries.isEmpty)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private func startPollingLogs() async {
        if appLogHelper == nil {
            appLogHelper = LocalAppLogHelper(logFilePath: FileManager.logFileURL?.path)
        }

        while !Task.isCancelled {
            var newRows: [(timestamp: String, message: String)] = []

            if let helper = appLogHelper {
                let appEntries = await helper.fetchNext()
                for item in appEntries {
                    newRows.append((item.timestamp, item.message))
                }
            }

            if let daemonEntries = try? await LocalDaemonClient.shared.logs(since: lastDaemonSeq),
               !daemonEntries.isEmpty {
                lastDaemonSeq = daemonEntries.last?.seq ?? lastDaemonSeq
                for item in daemonEntries {
                    newRows.append((item.timestamp, "[DAEMON/\(item.level)] \(item.message)"))
                }
            }

            isInitialLoading = false
            if !newRows.isEmpty {
                let startID = entries.count
                let mapped = newRows.enumerated().map { offset, row in
                    DisplayedLogEntry(id: startID + offset, timestamp: row.timestamp, message: row.message)
                }
                entries.append(contentsOf: mapped)
            }

            try? await Task.sleep(for: .seconds(1))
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

        let textToWrite = entries.map(\.fullLine).joined(separator: "\n") + "\n"
        let window = AppDelegate.shared?.manageTunnelsWindow() ?? NSApp.keyWindow
        let handleResponse: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let destinationURL = savePanel.url else { return }
            do {
                try textToWrite.write(to: destinationURL, atomically: true, encoding: .utf8)
                dismiss()
            } catch {
                ErrorPresenter.showErrorAlert(
                    title: tr("alertUnableToWriteLogTitle"),
                    message: error.localizedDescription,
                    from: window
                )
            }
        }

        if let window = window, window.isVisible {
            savePanel.beginSheetModal(for: window, completionHandler: handleResponse)
        } else {
            handleResponse(savePanel.runModal())
        }
    }
}

private final class LocalAppLogHelper: @unchecked Sendable {
    private var log: OpaquePointer
    private var cursor: UInt32 = UINT32_MAX

    private static let formatOptions: ISO8601DateFormatter.Options = [
        .withYear, .withMonth, .withDay, .withTime,
        .withDashSeparatorInDate, .withColonSeparatorInTime, .withSpaceBetweenDateAndTime,
        .withFractionalSeconds
    ]

    struct Entry: Sendable {
        let timestamp: String
        let message: String
    }

    private final class EntriesBox {
        var entries: [Entry] = []
    }

    init?(logFilePath: String?) {
        guard let logFilePath = logFilePath, let log = open_log(logFilePath) else { return nil }
        self.log = log
    }

    deinit {
        close_log(log)
    }

    func fetchNext() async -> [Entry] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self = self else {
                    continuation.resume(returning: [])
                    return
                }
                var box = EntriesBox()
                let newCursor = view_lines_from_cursor(self.log, self.cursor, &box) { cStr, timestamp, ctx in
                    let message = cStr != nil ? String(cString: cStr!) : ""
                    let date = Date(timeIntervalSince1970: Double(timestamp) / 1_000_000_000)
                    let dateString = ISO8601DateFormatter.string(
                        from: date,
                        timeZone: TimeZone.current,
                        formatOptions: LocalAppLogHelper.formatOptions
                    )
                    if let boxPtr = ctx?.bindMemory(to: EntriesBox.self, capacity: 1) {
                        boxPtr.pointee.entries.append(Entry(timestamp: dateString, message: message))
                    }
                }
                self.cursor = newCursor
                continuation.resume(returning: box.entries)
            }
        }
    }
}
