//
//  AppModel.swift
//  OpenInAgent
//
//  State behind the settings window: which tools are installed, which are in
//  the Finder menu (and in what order), the default tool for the toolbar app,
//  and whether the extension and its helper script are set up.
//

import AppKit
import UniformTypeIdentifiers
import FinderSync
import SwiftUI

struct ToolRow: Identifiable, Hashable {
    var tool: Tool
    var location: URL?      // .app bundle, or the CLI program if found
    var id: String { tool.id }

    /// For an agent, whether its command was found (see CommandLocator).
    /// Agents that are not installed are hidden from the Finder menu.
    var isInstalled: Bool { location != nil }
    var isCustom: Bool { tool.category == .custom }
}

@MainActor
final class AppModel: ObservableObject {

    private let settings = SharedSettings.shared

    @Published private(set) var rows: [ToolRow] = []
    @Published var enabledIDs: [String] = [] { didSet { settings.enabledToolIDs = enabledIDs } }
    @Published var defaultToolID: String = "" { didSet { settings.defaultToolID = defaultToolID } }
    @Published var terminalHost: TerminalHost = .terminal { didSet { settings.terminalHost = terminalHost } }
    @Published var useSubmenu: Bool = false { didSet { settings.useSubmenu = useSubmenu } }

    @Published private(set) var extensionEnabled = false
    @Published private(set) var scriptStatus: String = ""
    @Published private(set) var scriptOK = false
    @Published var lastError: String?

    /// False only when the settings could not be saved where Finder reads them.
    var settingsShared: Bool { settings.isShared }

    /// Folders from the user's login shell PATH, read in the background
    /// (starting a shell can take a second or two). nil until read, or if
    /// reading failed; common install folders are searched either way.
    private var shellPATH: [String]?
    private var shellPATHReadAt: Date?
    private var shellPATHReading = false
    /// Re-read the shell PATH when the window comes back after this long, so a
    /// newly added PATH folder is picked up without relaunching the app.
    private static let shellPATHMaxAge: TimeInterval = 60

    /// True on the very first launch until the command check is complete, so
    /// default-on agents that only the shell PATH finds still start enabled.
    private var firstRunDefaultsPending: Bool

    init() {
        firstRunDefaultsPending = settings.enabledToolIDs == nil
        terminalHost = settings.terminalHost
        useSubmenu = settings.useSubmenu
        refresh()
        installScript()
    }

    // MARK: - Scanning

    func refresh() {
        let tools = ToolCatalog.all(settings: settings)

        // Terminal agents: look for each command's program in the shell PATH
        // plus common folders. The result is shared with the Finder extension
        // and the toolbar app only once the shell PATH has been read (or failed
        // to read), so an agent that only the shell PATH finds (nvm, mise…) is
        // never hidden by an early, partial check.
        let shellPATHDone = shellPATHReadAt != nil
        let commandScan = CommandLocator.scan(tools, searchPath: CommandLocator.searchPath(shellPATH: shellPATH))
        if shellPATHDone {
            settings.commandScan = commandScan
        }
        readShellPATHIfNeeded()

        var resolved: [String: String] = [:]
        rows = tools.map { tool in
            let location: URL?
            switch tool.kind {
            case .app:
                location = AppLocator.locate(tool)
                if let location { resolved[tool.id] = location.path }
            case .cli:
                location = commandScan[tool.id].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            }
            return ToolRow(tool: tool, location: location)
        }
        settings.resolvedAppPaths = resolved

        // First run: start from each tool's defaultEnabled, if installed.
        if firstRunDefaultsPending {
            enabledIDs = rows.filter { $0.tool.defaultEnabled && $0.isInstalled }.map(\.id)
            if shellPATHDone { firstRunDefaultsPending = false }
        } else {
            let known = Set(tools.map(\.id))
            enabledIDs = (settings.enabledToolIDs ?? []).filter(known.contains)
        }
        if let saved = settings.defaultToolID, enabledIDs.contains(saved) {
            defaultToolID = saved
        } else {
            defaultToolID = enabledIDs.first ?? ""
        }

        extensionEnabled = FIFinderSyncController.isExtensionEnabled
    }

    /// Reads the login shell's PATH in the background if it was never read or
    /// is older than a minute, then checks the agents again.
    private func readShellPATHIfNeeded(force: Bool = false) {
        guard !shellPATHReading else { return }
        if !force, let readAt = shellPATHReadAt, Date().timeIntervalSince(readAt) < Self.shellPATHMaxAge { return }
        shellPATHReading = true
        Task.detached(priority: .userInitiated) {
            let path = CommandLocator.loginShellPATH()
            await MainActor.run {
                // Keep the last good PATH if this read failed.
                if let path { self.shellPATH = path }
                self.shellPATHReadAt = Date()
                self.shellPATHReading = false
                self.refresh()
            }
        }
    }

    /// "Check Again" in the settings window: reread the shell PATH now.
    func recheckAgents() {
        readShellPATHIfNeeded(force: true)
    }

    // MARK: - Lists for the UI

    var enabledRows: [ToolRow] {
        let byID = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return enabledIDs.compactMap { byID[$0] }
    }

    func availableRows(in category: Tool.Category) -> [ToolRow] {
        rows.filter { $0.tool.category == category && !enabledIDs.contains($0.id) }
    }

    // MARK: - Editing

    func setEnabled(_ enabled: Bool, for id: String) {
        firstRunDefaultsPending = false
        if enabled {
            if !enabledIDs.contains(id) { enabledIDs.append(id) }
        } else {
            enabledIDs.removeAll { $0 == id }
            if defaultToolID == id { defaultToolID = enabledIDs.first ?? "" }
        }
        if defaultToolID.isEmpty, let first = enabledIDs.first { defaultToolID = first }
    }

    func moveEnabled(from source: IndexSet, to destination: Int) {
        firstRunDefaultsPending = false
        enabledIDs.move(fromOffsets: source, toOffset: destination)
    }

    /// Adds any .app as a custom tool (opened with `open -a`).
    func addCustomApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let bundle = Bundle(url: url)
        let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        let tool = Tool(id: "custom.app." + (bundle?.bundleIdentifier ?? name),
                        name: name,
                        kind: .app,
                        category: .custom,
                        bundleIDs: bundle?.bundleIdentifier.map { [$0] } ?? [],
                        appNames: [url.deletingPathExtension().lastPathComponent],
                        acceptsFiles: true)
        addCustom(tool)
    }

    /// Adds a terminal command (e.g. `claude --resume`) as a custom tool.
    func addCustomCommand(name: String, command: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        let command = command.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !command.isEmpty else { return }
        let tool = Tool(id: "custom.cli." + UUID().uuidString,
                        name: name,
                        kind: .cli,
                        category: .custom,
                        command: command,
                        acceptsFiles: false)
        addCustom(tool)
    }

    func removeCustom(_ id: String) {
        settings.customTools.removeAll { $0.id == id }
        setEnabled(false, for: id)
        refresh()
    }

    private func addCustom(_ tool: Tool) {
        var custom = settings.customTools
        custom.removeAll { $0.id == tool.id }
        custom.append(tool)
        settings.customTools = custom
        refresh()
        setEnabled(true, for: tool.id)
    }

    // MARK: - Extension and helper script

    func installScript() {
        do {
            try ScriptInstaller.install()
            // Also copies choices saved by an older version (kept only in this
            // app's own defaults) to where the Finder extension and toolbar app read them.
            settings.writeSnapshot()
            scriptOK = true
            scriptStatus = settings.isShared ? "Helper script installed." : "Helper script installed, but settings could not be shared."
        } catch {
            scriptOK = false
            scriptStatus = "Helper script not installed: \(error.localizedDescription)"
        }
    }

    func openExtensionSettings() {
        FIFinderSyncController.showExtensionManagementInterface()
    }

    func relaunchFinder() {
        // Finder sometimes needs a restart to pick up a new or rebuilt extension.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["Finder"]
        try? process.run()
    }

    /// Copies the bundled toolbar app to ~/Applications and shows it in Finder,
    /// ready to ⌘-drag into the toolbar.
    func revealToolbarApp() {
        let helpers = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Open in Agent.app", isDirectory: true)
        guard FileManager.default.fileExists(atPath: helpers.path) else {
            lastError = "The toolbar app is not inside this build. Build the OpenInAgentToolbar target and copy “Open in Agent.app” to Applications yourself."
            return
        }
        let destDir = AppLocator.realHomeDirectory.appendingPathComponent("Applications", isDirectory: true)
        let dest = destDir.appendingPathComponent("Open in Agent.app", isDirectory: true)
        do {
            let fm = FileManager.default
            try fm.createDirectory(at: destDir, withIntermediateDirectories: true)
            if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
            try fm.copyItem(at: helpers, to: dest)
            NSWorkspace.shared.activateFileViewerSelecting([dest])
        } catch {
            lastError = "Could not copy the toolbar app: \(error.localizedDescription)"
        }
    }
}
