//
//  ReplcatAppDelegate.swift
//  Replcat
//

import AppKit

/// Keeps Replcat to one main window: activating the app (Dock, Spotlight,
/// Launchpad, etc.) focuses the existing window instead of opening another.
final class ReplcatAppDelegate: NSObject, NSApplicationDelegate {
  func applicationDidFinishLaunching(_ notification: Notification) {
    ReplcatTermsPreferences.migrateLegacyAcceptanceIfNeeded()
    ReplcatSessionCrashMonitor.shared.installHandlersIfNeeded()
  }

  func applicationWillTerminate(_ notification: Notification) {
    ReplcatSessionCrashMonitor.shared.endSessionCleanly()
  }

  func applicationShouldHandleReopen(
    _ sender: NSApplication,
    hasVisibleWindows flag: Bool
  ) -> Bool {
    focusMainWindow(on: sender)
    return true
  }

  func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
    focusMainWindow(on: sender)
    return false
  }

  private func focusMainWindow(on app: NSApplication) {
    let main =
      app.windows.first(where: \.canBecomeMain)
      ?? app.windows.first
    main?.makeKeyAndOrderFront(nil)
    app.activate(ignoringOtherApps: true)
  }
}