//
//  FinderSync.swift
//  OpenInAgentFinderExtension
//
//  Adds "Open in <tool>" to Finder's right-click menu (on items and on the
//  window background) and to the extension's own toolbar button menu.
//
//  The extension is sandboxed (Finder Sync extensions must be), so it does not
//  launch anything itself: it builds runner arguments with LaunchPlan and hands
//  them to openinagent-runner.sh through NSUserUnixTask, which runs outside the
//  sandbox. Architecture adapted from OpenInTerminal (MIT, see THIRD_PARTY.md).
//

import Cocoa
import FinderSync

final class FinderSync: FIFinderSync {

    private let settings = SharedSettings.shared

    /// Snapshot of the tools shown in the last menu. Finder copies our menu
    /// items and keeps only title, image, tag and action (not
    /// representedObject), so the item's tag is an index into this array.
    private var menuEntries: [(tool: Tool, appURL: URL?)] = []

    private static let copyPathTag = -1

    override init() {
        super.init()
        let controller = FIFinderSyncController.default()

        // Watch every mounted volume so the menu shows everywhere.
        var urls: Set<URL> = [URL(fileURLWithPath: "/")]
        if let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil,
                                                               options: [.skipHiddenVolumes]) {
            urls.formUnion(volumes)
        }
        controller.directoryURLs = urls

        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didMountNotification,
                                                          object: nil,
                                                          queue: .main) { note in
            if let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL {
                FIFinderSyncController.default().directoryURLs.insert(url)
            }
        }
    }

    // MARK: - Toolbar button (Finder > View > Customize Toolbar…)

    override var toolbarItemName: String { "OpenInAgent" }

    override var toolbarItemToolTip: String { "Open this folder in a coding tool" }

    override var toolbarItemImage: NSImage {
        NSImage(systemSymbolName: "chevron.left.forwardslash.chevron.right",
                accessibilityDescription: "OpenInAgent") ?? NSImage()
    }

    // MARK: - Menus

    override func menu(for menuKind: FIMenuKind) -> NSMenu {
        let menu = NSMenu(title: "")
        switch menuKind {
        case .contextualMenuForItems, .contextualMenuForContainer, .toolbarItemMenu:
            break
        default:
            return menu
        }

        // The extension is sandboxed and cannot look for programs itself, so
        // terminal agents are shown or hidden by the host app's last check.
        let commandScan = settings.commandScan
        let tools = ToolCatalog.enabled(settings: settings) { tool in
            tool.kind == .cli
                ? CommandLocator.shouldShow(tool, scan: commandScan)
                : AppLocator.resolved(tool, settings: self.settings) != nil
        }
        menuEntries = tools.compactMap { (tool: Tool) -> (tool: Tool, appURL: URL?)? in
            switch tool.kind {
            case .cli:
                // Hide agents whose command was not found on the last check.
                guard CommandLocator.shouldShow(tool, scan: commandScan) else { return nil }
                return (tool: tool, appURL: nil)
            case .app:
                // Hide apps that are not installed (or were removed since the last scan).
                guard let appURL = AppLocator.resolved(tool, settings: settings) else { return nil }
                return (tool: tool, appURL: appURL)
            }
        }

        let useSubmenu = settings.useSubmenu && menuKind != .toolbarItemMenu
        let itemsMenu = useSubmenu ? NSMenu(title: "Open In") : menu

        for (index, entry) in menuEntries.enumerated() {
            let item = NSMenuItem(title: "Open in \(entry.tool.name)",
                                  action: #selector(openTool(_:)),
                                  keyEquivalent: "")
            item.tag = index
            item.image = AppLocator.menuIcon(for: entry.tool, appURL: entry.appURL)
            itemsMenu.addItem(item)
        }

        if menuEntries.isEmpty {
            let item = NSMenuItem(title: "OpenInAgent: no installed tools enabled", action: nil, keyEquivalent: "")
            item.isEnabled = false
            itemsMenu.addItem(item)
        }

        let copy = NSMenuItem(title: "Copy Path", action: #selector(copyPath(_:)), keyEquivalent: "")
        copy.tag = Self.copyPathTag
        copy.image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: nil)
        itemsMenu.addItem(copy)

        if useSubmenu {
            let parent = NSMenuItem(title: "Open In", action: nil, keyEquivalent: "")
            parent.submenu = itemsMenu
            menu.addItem(parent)
        }
        return menu
    }

    // MARK: - Actions

    /// Selected items, or the folder that was right-clicked / is shown in the window.
    private func targets() -> [URL] {
        let controller = FIFinderSyncController.default()
        if let selected = controller.selectedItemURLs(), !selected.isEmpty {
            return selected
        }
        if let target = controller.targetedURL() {
            return [target]
        }
        return []
    }

    @objc func openTool(_ sender: NSMenuItem) {
        guard menuEntries.indices.contains(sender.tag) else { return }
        let entry = menuEntries[sender.tag]
        let urls = targets()

        guard let args = LaunchPlan.runnerArguments(tool: entry.tool,
                                                    appURL: entry.appURL,
                                                    targets: urls,
                                                    terminalHost: settings.terminalHost) else {
            NSLog("OpenInAgent: nothing to open for \(entry.tool.id)")
            return
        }

        UnixTaskLauncher().run(args) { error in
            guard let error else { return }
            NSLog("OpenInAgent: runner failed for \(entry.tool.id): \(error.localizedDescription)")
            // Fallback for plain apps if the helper script is missing. This can
            // fail in the sandbox for some apps/paths, which is why it is only a fallback.
            if entry.tool.kind == .app, entry.tool.openArgs == nil, entry.tool.helper == nil,
               let appURL = entry.appURL {
                let files = entry.tool.acceptsFiles ? urls : urls.prefix(1).map(LaunchPlan.folder(for:))
                DispatchQueue.main.async {
                    NSWorkspace.shared.open(files,
                                            withApplicationAt: appURL,
                                            configuration: NSWorkspace.OpenConfiguration()) { _, error in
                        if let error { NSLog("OpenInAgent: fallback open failed: \(error)") }
                    }
                }
            }
        }
    }

    @objc func copyPath(_ sender: NSMenuItem) {
        let paths = targets().map(\.path).joined(separator: "\n")
        guard !paths.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(paths, forType: .string)
    }
}
