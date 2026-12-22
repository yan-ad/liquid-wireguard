// SPDX-License-Identifier: MIT
// Copyright © 2018-2023 WireGuard LLC. All Rights Reserved.

import SwiftUI

struct WireGuardCommands: Commands {
    let appModel: WireGuardAppModel

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button(tr("macMenuAbout")) {
                AppDelegate.shared?.aboutClicked()
            }

            Divider()

            Button(tr("macMenuViewLog")) {
                appModel.showLogViewer()
            }
            .keyboardShortcut("l", modifiers: [.command])
        }

        CommandGroup(replacing: .appTermination) {
            Button(tr("macMenuQuit")) {
                AppDelegate.shared?.confirmAndQuit()
            }
            .keyboardShortcut("q", modifiers: [.command])
        }

        CommandGroup(replacing: .newItem) {
            Button(tr("macMenuAddEmptyTunnel")) {
                appModel.beginAddEmptyTunnel()
            }
            .keyboardShortcut("n", modifiers: [.command])

            Button(tr("macMenuImportTunnels")) {
                appModel.presentImportPanel()
            }
            .keyboardShortcut("o", modifiers: [.command])

            Divider()

            Button(tr("macMenuExportTunnels")) {
                appModel.presentExportZipPanel()
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(appModel.tunnels.isEmpty)
        }

        CommandMenu(tr("macMenuTunnel")) {
            Button(tr("macMenuToggleStatus")) {
                appModel.toggleSelectedTunnel()
            }
            .keyboardShortcut("t", modifiers: [.command])
            .disabled(!(appModel.singleSelectedSnapshot?.canToggle ?? false) || !(appModel.singleSelectedSnapshot?.isTunnelAvailableToUser ?? false))

            Divider()

            Button(tr("macMenuEditTunnel")) {
                appModel.beginEditSelectedTunnel()
            }
            .keyboardShortcut("e", modifiers: [.command])
            .disabled(!(appModel.singleSelectedSnapshot?.isTunnelAvailableToUser ?? false))

            Button(tr("macMenuDeleteSelected")) {
                appModel.requestDeleteSelectedTunnels()
            }
            .disabled(appModel.selectedTunnelIDs.isEmpty)
        }
    }
}
