// SPDX-License-Identifier: MIT
// Copyright © 2018-2023 WireGuard LLC. All Rights Reserved.

import AppKit
import SwiftUI

@main
struct WireGuardMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appModel = WireGuardAppModel.shared
    @State private var isMenuBarExtraInserted = true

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

        MenuBarExtra(isInserted: $isMenuBarExtraInserted) {
            MenuBarPopoverView(appModel: appModel)
        } label: {
            Image(nsImage: appModel.menuBarNSImage)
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
                appDelegate.bringManageTunnelsWindowToFront()
            }
    }
}
