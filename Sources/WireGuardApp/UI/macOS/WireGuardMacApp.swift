// SPDX-License-Identifier: MIT
// Copyright © 2018-2023 WireGuard LLC. All Rights Reserved.

import AppKit
import SwiftUI

@main
struct WireGuardMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appModel = WireGuardAppModel.shared

    var body: some Scene {
        Window(tr("macWindowTitleManageTunnels"), id: WireGuardWindowID.manageTunnels) {
            MainWindowHostView(appModel: appModel, appDelegate: appDelegate)
        }
        .defaultSize(width: 960, height: 640)
        .windowToolbarStyle(.unified)
        .windowResizability(.contentMinSize)
        .commands {
            WireGuardCommands(appModel: appModel)
        }

        MenuBarExtra {
            MenuBarPopoverView(appModel: appModel)
        } label: {
            MenuBarStatusIcon(
                assetName: appModel.menuBarIconName,
                fallbackSymbol: appModel.menuBarSymbolName
            )
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MainWindowHostView: View {
    @Bindable var appModel: WireGuardAppModel
    let appDelegate: AppDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ManageTunnelsView(appModel: appModel)
            .frame(minWidth: 680, minHeight: 440)
            .onAppear {
                appDelegate.openManageTunnelsWindow = {
                    openWindow(id: WireGuardWindowID.manageTunnels)
                }
            }
    }
}

private struct MenuBarStatusIcon: View {
    let assetName: String
    let fallbackSymbol: String

    var body: some View {
        if let nsImage = NSImage(named: assetName) {
            Image(nsImage: nsImage)
                .renderingMode(.template)
        } else {
            Image(systemName: fallbackSymbol)
                .symbolRenderingMode(.hierarchical)
        }
    }
}
