//
//  OpenInAgentApp.swift
//  OpenInAgent — host app. Holds the Finder extension, installs its helper
//  script, and is where the user picks which tools appear in Finder.
//

import AppKit
import SwiftUI

@main
struct OpenInAgentApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("OpenInAgent") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 560, minHeight: 640)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    // The user may have just enabled the extension or installed an app.
                    model.refresh()
                }
        }
        .windowResizability(.contentMinSize)
    }
}
