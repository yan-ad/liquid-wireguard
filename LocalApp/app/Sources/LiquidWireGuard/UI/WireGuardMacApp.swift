import AppKit
import SwiftUI

@main
struct WireGuardMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ViewState private var appModel = WireGuardAppModel.shared
    @ViewState private var isMenuBarExtraInserted = true

    var body: some Scene {
        Window(tr("macWindowTitleManageTunnels"), id: WireGuardWindowID.manageTunnels) {
            MainWindowHostView(appModel: appModel, appDelegate: appDelegate)
        }
        .defaultSize(width: 420, height: 500)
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
            .frame(minWidth: 360, idealWidth: 420, minHeight: 300, idealHeight: 500)
            .onAppear {
                appDelegate.openManageTunnelsWindow = {
                    openWindow(id: WireGuardWindowID.manageTunnels)
                }
                appDelegate.bringManageTunnelsWindowToFront()
            }
    }
}
