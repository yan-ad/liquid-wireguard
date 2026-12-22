// SPDX-License-Identifier: MIT
// Copyright © 2018-2023 WireGuard LLC. All Rights Reserved.

import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    static weak var shared: AppDelegate?

    var appModel: WireGuardAppModel { WireGuardAppModel.shared }
    var openManageTunnelsWindow: (() -> Void)?

    func applicationWillFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Logger.configureGlobal(tagged: "APP", withFilePath: FileManager.logFileURL?.path)
        registerLoginItem(shouldLaunchAtLogin: true)

        var isLaunchedAtLogin = false
        if let appleEvent = NSAppleEventManager.shared().currentAppleEvent {
            isLaunchedAtLogin = LaunchedAtLoginDetector.isLaunchedAtLogin(openAppleEvent: appleEvent)
        }

        setDockIconAndMainMenuVisibility(isVisible: !isLaunchedAtLogin)

        appModel.start()

        if !isLaunchedAtLogin {
            DispatchQueue.main.async { [weak self] in
                self?.presentManageTunnelsWindow()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            presentManageTunnelsWindow()
        }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        presentManageTunnelsWindow { [weak self] _ in
            self?.appModel.importFiles(urls: urls)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let currentTunnel = appModel.currentTunnel,
              currentTunnel.status == .active || currentTunnel.status == .activating else {
            return .terminateNow
        }
        guard let appleEvent = NSAppleEventManager.shared().currentAppleEvent else {
            return .terminateNow
        }
        guard MacAppStoreUpdateDetector.isUpdatingFromMacAppStore(quitAppleEvent: appleEvent) else {
            return .terminateNow
        }

        let alert = NSAlert()
        alert.messageText = tr("macAppStoreUpdatingAlertMessage")
        if currentTunnel.isActivateOnDemandEnabled {
            alert.informativeText = tr(format: "macAppStoreUpdatingAlertInfoWithOnDemand (%@)", currentTunnel.name)
        } else {
            alert.informativeText = tr(format: "macAppStoreUpdatingAlertInfoWithoutOnDemand (%@)", currentTunnel.name)
        }

        NSApp.activate()
        if let manageWindow = manageTunnelsWindow() {
            alert.beginSheetModal(for: manageWindow) { _ in }
        } else {
            alert.runModal()
        }
        return .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ application: NSApplication) -> Bool {
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(200)) { [weak self] in
            guard let self = self else { return }
            if self.manageTunnelsWindow()?.isVisible != true {
                self.setDockIconAndMainMenuVisibility(isVisible: false)
            }
        }
        return false
    }

    func manageTunnelsWindow() -> NSWindow? {
        return NSApp.windows.first { window in
            if let rawID = window.identifier?.rawValue,
               rawID == WireGuardWindowID.manageTunnels || rawID.hasPrefix(WireGuardWindowID.manageTunnels) {
                return true
            }
            return window.title == tr("macWindowTitleManageTunnels")
        } ?? NSApp.windows.first { window in
            !(window is NSPanel) && window.styleMask.contains(.titled) && window.canBecomeMain
        }
    }

    func bringManageTunnelsWindowToFront() {
        setDockIconAndMainMenuVisibility(isVisible: true) { [weak self] in
            guard let self = self else { return }
            NSRunningApplication.current.activate(options: [.activateAllWindows])
            NSApp.activate()
            if let window = self.manageTunnelsWindow() ?? NSApp.keyWindow ?? NSApp.mainWindow {
                window.orderFrontRegardless()
                window.makeKeyAndOrderFront(self)
            }
        }
    }

    func presentManageTunnelsWindow(completion: ((NSWindow?) -> Void)? = nil) {
        setDockIconAndMainMenuVisibility(isVisible: true) { [weak self] in
            guard let self = self else { return }
            self.openManageTunnelsWindow?()
            DispatchQueue.main.async {
                NSRunningApplication.current.activate(options: [.activateAllWindows])
                NSApp.activate()
                let window = self.manageTunnelsWindow() ?? NSApp.keyWindow ?? NSApp.mainWindow
                window?.orderFrontRegardless()
                window?.makeKeyAndOrderFront(self)
                completion?(window)
            }
        }
    }

    func setDockIconAndMainMenuVisibility(isVisible: Bool, completion: (() -> Void)? = nil) {
        let newActivationPolicy: NSApplication.ActivationPolicy = isVisible ? .regular : .accessory
        if NSApp.activationPolicy() != newActivationPolicy {
            NSApp.setActivationPolicy(newActivationPolicy)
        }
        if newActivationPolicy == .regular {
            NSRunningApplication.current.activate(options: [.activateAllWindows])
            NSApp.activate()
        }
        completion?()
    }

    func aboutClicked() {
        var appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Unknown"
        if let appBuild = Bundle.main.infoDictionary?["CFBundleVersion"] as? String {
            appVersion += " (\(appBuild))"
        }
        let appVersionString = [
            tr(format: "macAppVersion (%@)", appVersion),
            tr(format: "macGoBackendVersion (%@)", WIREGUARD_GO_VERSION)
        ].joined(separator: "\n")
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationVersion: appVersionString,
            .version: "",
            .credits: ""
        ])
    }

    func confirmAndQuit() {
        let alert = NSAlert()
        alert.messageText = tr("macConfirmAndQuitAlertMessage")
        if let currentTunnel = appModel.currentTunnel,
           currentTunnel.status == .active || currentTunnel.status == .activating {
            alert.informativeText = tr(format: "macConfirmAndQuitInfoWithActiveTunnel (%@)", currentTunnel.name)
        } else {
            alert.informativeText = tr("macConfirmAndQuitAlertInfo")
        }
        alert.addButton(withTitle: tr("macConfirmAndQuitAlertCloseWindow"))
        alert.addButton(withTitle: tr("macConfirmAndQuitAlertQuitWireGuard"))

        NSApp.activate()
        if let manageWindow = manageTunnelsWindow(), manageWindow.isVisible {
            manageWindow.orderFront(self)
            alert.beginSheetModal(for: manageWindow) { response in
                switch response {
                case .alertFirstButtonReturn:
                    manageWindow.close()
                case .alertSecondButtonReturn:
                    NSApp.terminate(nil)
                default:
                    break
                }
            }
        } else {
            let response = alert.runModal()
            if response == .alertSecondButtonReturn {
                NSApp.terminate(nil)
            }
        }
    }

    func quit() {
        if let manageWindow = manageTunnelsWindow(), manageWindow.attachedSheet != nil {
            NSApp.activate()
            manageWindow.orderFront(self)
            return
        }
        registerLoginItem(shouldLaunchAtLogin: false)
        guard let currentTunnel = appModel.currentTunnel,
              currentTunnel.status == .active || currentTunnel.status == .activating else {
            NSApp.terminate(nil)
            return
        }
        let alert = NSAlert()
        alert.messageText = tr("macAppExitingWithActiveTunnelMessage")
        alert.informativeText = tr("macAppExitingWithActiveTunnelInfo")
        NSApp.activate()
        if let manageWindow = manageTunnelsWindow(), manageWindow.isVisible {
            manageWindow.orderFront(self)
            alert.beginSheetModal(for: manageWindow) { _ in
                NSApp.terminate(nil)
            }
        } else {
            alert.runModal()
            NSApp.terminate(nil)
        }
    }
}

@discardableResult
func registerLoginItem(shouldLaunchAtLogin: Bool) -> Bool {
    let service = SMAppService.mainApp
    do {
        if shouldLaunchAtLogin {
            if service.status != .enabled {
                try service.register()
            }
        } else {
            if service.status == .enabled {
                try service.unregister()
            }
        }
        return true
    } catch {
        wg_log(.debug, message: "SMAppService login item update skipped: \(error.localizedDescription)")
        return false
    }
}
