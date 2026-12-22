// SPDX-License-Identifier: MIT
// Copyright © 2018-2023 WireGuard LLC. All Rights Reserved.

import AppKit

class ErrorPresenter: ErrorPresenterProtocol {
    static func showErrorAlert(title: String, message: String, from sourceVC: AnyObject?, onPresented: (() -> Void)?, onDismissal: (() -> Void)?) {
        let presentOnMain: @MainActor () -> Void = {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = message
            onPresented?()

            let targetWindow: NSWindow?
            if let window = sourceVC as? NSWindow {
                targetWindow = window
            } else if let viewController = sourceVC as? NSViewController {
                targetWindow = viewController.view.window
            } else {
                targetWindow = AppDelegate.shared?.manageTunnelsWindow() ?? NSApp.keyWindow ?? NSApp.mainWindow
            }

            if let window = targetWindow, window.isVisible {
                NSApp.activate()
                window.makeKeyAndOrderFront(nil)
                alert.beginSheetModal(for: window) { _ in
                    onDismissal?()
                }
            } else {
                NSApp.activate()
                alert.runModal()
                onDismissal?()
            }
        }

        if Thread.isMainThread {
            MainActor.assumeIsolated(presentOnMain)
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated(presentOnMain)
            }
        }
    }
}
