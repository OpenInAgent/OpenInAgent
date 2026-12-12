//
//  main.swift
//  OpenInAgentToolbar ("Open in Agent.app")
//
//  The lightweight, cdto-style mode: a tiny background app that the user
//  ⌘-drags into the Finder toolbar. Each click launches it; it reads Finder's
//  folder, opens it in the default tool, and quits.
//
//    click            → open in the default tool (set in the OpenInAgent app)
//    ⌥- or ⇧-click    → pick a tool from a menu
//
//  It is not sandboxed, so it runs its own bundled copy of the runner script
//  directly and needs no Finder extension at all.
//

import AppKit

final class ToolbarController: NSObject, NSApplicationDelegate, NSMenuDelegate {

    private let settings = SharedSettings.shared
    private var highlighted: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // ⌥ or ⇧ while clicking shows the menu. (Untested which modifiers Finder
        // passes through for toolbar clicks; ⌘ and ⌃ are taken by Finder.)
        let flags = NSEvent.modifierFlags
        let wantsMenu = flags.contains(.option) || flags.contains(.shift)

        let targets: [URL]
        switch FinderBridge.currentTargets() {
        case .success(let urls):
            targets = urls
        case .failure(let error):
            fail("Could not read the Finder folder: \(error.localizedDescription)\n\nAllow “Open in Agent” under System Settings › Privacy & Security › Automation › Finder.")
            return
        }

        let entries = availableTools()
        guard !entries.isEmpty else {
            fail("None of the enabled tools are installed. Open the OpenInAgent app to choose some.")
            return
        }

        if wantsMenu {
            showMenu(entries: entries, targets: targets)
        } else {
            let chosen = entries.first { $0.tool.id == settings.defaultToolID } ?? entries[0]
            launch(chosen, targets: targets)
        }
    }

    // MARK: - Tools

    private typealias Entry = (tool: Tool, appURL: URL?)

    /// Enabled tools that are installed. Terminal agents go by the OpenInAgent
    /// app's last command check (starting a login shell on every click would
    /// be too slow), so both menus agree.
    private func availableTools() -> [Entry] {
        let commandScan = settings.commandScan
        return ToolCatalog.enabled(settings: settings) { tool in
            tool.kind == .cli
                ? CommandLocator.shouldShow(tool, scan: commandScan)
                : AppLocator.locate(tool) != nil
        }.compactMap { (tool: Tool) -> Entry? in
            switch tool.kind {
            case .cli:
                guard CommandLocator.shouldShow(tool, scan: commandScan) else { return nil }
                return (tool: tool, appURL: nil)
            case .app:
                guard let appURL = AppLocator.resolved(tool, settings: settings) ?? AppLocator.locate(tool) else { return nil }
                return (tool: tool, appURL: appURL)
            }
        }
    }

    private func launch(_ entry: Entry, targets: [URL]) {
        guard let args = LaunchPlan.runnerArguments(tool: entry.tool,
                                                    appURL: entry.appURL,
                                                    targets: targets,
                                                    terminalHost: settings.terminalHost) else {
            fail("Nothing to open in \(entry.tool.name).")
            return
        }
        ProcessLauncher().run(args) { error in
            DispatchQueue.main.async {
                if let error {
                    self.fail("Could not open \(entry.tool.name): \(error.localizedDescription)")
                } else {
                    NSApp.terminate(nil)
                }
            }
        }
    }

    // MARK: - Option-click menu

    private func showMenu(entries: [Entry], targets: [URL]) {
        NSApp.activate(ignoringOtherApps: true)
        let menu = NSMenu(title: "Open in")
        menu.delegate = self
        for (index, entry) in entries.enumerated() {
            let item = NSMenuItem(title: "Open in \(entry.tool.name)", action: nil, keyEquivalent: "")
            item.tag = index
            item.image = AppLocator.menuIcon(for: entry.tool, appURL: entry.appURL)
            menu.addItem(item)
        }
        // popUp blocks until the menu closes. We read the last highlighted
        // item from the delegate instead of relying on target/action timing.
        let picked = menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        if picked, let item = highlighted, entries.indices.contains(item.tag) {
            launch(entries[item.tag], targets: targets)
        } else {
            NSApp.terminate(nil)
        }
    }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        highlighted = item
    }

    // MARK: - Errors

    private func fail(_ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Open in Agent"
        alert.informativeText = message
        alert.runModal()
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let controller = ToolbarController()
app.delegate = controller
app.setActivationPolicy(.accessory)
app.run()
