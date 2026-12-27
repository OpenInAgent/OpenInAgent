//
//  SharedSettings.swift
//  OpenInAgent
//
//  Settings shared by the host app (writes), the Finder extension and the
//  toolbar app (read).
//
//  Two ways to share them, both kept up to date by the host app:
//
//  1. An App Group, when the build has a Team ID. The group id comes from the
//     `OpenInAgentAppGroup` key in each target's Info.plist, which project.yml
//     fills from OPENINAGENT_APP_GROUP (`<TeamID>.<bundle prefix>`;
//     team-prefixed groups avoid the macOS 15 "would like to access data from
//     other apps" prompt).
//
//  2. A snapshot file, settings.plist, in the extension's
//     ~/Library/Application Scripts/<extension bundle id>/ folder: the folder
//     the host app already writes the runner script to. A sandboxed app "may
//     read from, but not write to, this folder" (NSUserAppleScriptTask docs),
//     and no Team ID or App Group is needed, so this works for ad-hoc signed
//     builds too. The toolbar app (not sandboxed) reads the same file.
//
//  Readers use the App Group when the build has one, and the snapshot file
//  otherwise. Without either they see nothing, which means the built-in defaults.
//

import Foundation

public final class SharedSettings {

    public static let shared = SharedSettings()

    public enum Role: String {
        case writer   // host app
        case reader   // Finder extension, toolbar app
    }

    public let role: Role
    public let appGroupID: String?
    /// Where the snapshot lives: written by the host, read by the others.
    public let snapshotURL: URL?
    /// Error from the host's last snapshot write, if it failed.
    public private(set) var lastSnapshotError: Error?

    /// Writable store: the App Group, else this process's own defaults.
    let defaults: UserDefaults
    /// Read-only snapshot, used by readers when there is no App Group.
    private let snapshot: SnapshotFile?

    public static let snapshotFileName = "settings.plist"

    enum Key {
        static let enabledToolIDs = "enabledToolIDs"       // [String], menu order
        static let defaultToolID = "defaultToolID"         // String, toolbar app's one-click tool
        static let terminalHost = "terminalHost"           // TerminalHost.rawValue
        static let useSubmenu = "useSubmenu"               // Bool
        static let customTools = "customTools"             // Data, JSON [Tool]
        static let resolvedAppPaths = "resolvedAppPaths"   // [toolID: app path], written by host scan
        static let commandScan = "commandScan"             // [toolID: program path or ""], written by host scan
        static let all = [enabledToolIDs, defaultToolID, terminalHost, useSubmenu,
                          customTools, resolvedAppPaths, commandScan]
    }

    public convenience init(bundle: Bundle = .main) {
        let info = { (key: String) in bundle.object(forInfoDictionaryKey: key) as? String }
        let role = info("OpenInAgentSettingsRole").flatMap(Role.init(rawValue:)) ?? .reader
        let extensionID = info("OpenInAgentExtensionID") ?? Self.defaultExtensionID(for: bundle)
        self.init(role: role,
                  appGroup: info("OpenInAgentAppGroup"),
                  snapshotURL: extensionID.flatMap(Self.snapshotURL(forExtensionID:)))
    }

    /// - Parameters:
    ///   - appGroup: the group id from Info.plist; ignored when unset or when
    ///     the build had no Team ID (it then starts with "." or "$(").
    ///   - snapshotURL: the snapshot file (see `snapshotURL(forExtensionID:)`).
    ///   - defaults: the writer's store when there is no App Group (tests pass their own).
    public init(role: Role, appGroup: String?, snapshotURL: URL?, defaults: UserDefaults = .standard) {
        self.role = role
        self.snapshotURL = snapshotURL
        if let group = appGroup, Self.isUsableGroup(group), let suite = UserDefaults(suiteName: group) {
            self.defaults = suite
            self.appGroupID = group
            self.snapshot = nil
        } else {
            self.defaults = defaults
            self.appGroupID = nil
            self.snapshot = (role == .reader) ? snapshotURL.map(SnapshotFile.init(url:)) : nil
        }
    }

    static func isUsableGroup(_ group: String) -> Bool {
        !group.isEmpty && !group.hasPrefix("$(") && !group.hasPrefix(".")
    }

    /// ~/Library/Application Scripts/<extension id>/settings.plist in the
    /// user's real home (the same path inside the sandbox).
    public static func snapshotURL(forExtensionID id: String) -> URL? {
        guard !id.isEmpty, !id.contains("/"), !id.hasPrefix("$("), !id.hasPrefix(".") else { return nil }
        return realHomeDirectory
            .appendingPathComponent("Library/Application Scripts", isDirectory: true)
            .appendingPathComponent(id, isDirectory: true)
            .appendingPathComponent(snapshotFileName)
    }

    /// The user's real home folder, even inside the sandbox
    /// (NSHomeDirectory() returns the container there).
    static var realHomeDirectory: URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
        }
        return URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    }

    /// Fallback when Info.plist has no OpenInAgentExtensionID: the extension
    /// itself, or "<host id>.FinderExtension" for the host and toolbar app.
    static func defaultExtensionID(for bundle: Bundle) -> String? {
        guard let id = bundle.bundleIdentifier else { return nil }
        if id.hasSuffix(".FinderExtension") { return id }
        if id.hasSuffix(".Toolbar") { return String(id.dropLast(".Toolbar".count)) + ".FinderExtension" }
        return id + ".FinderExtension"
    }

    /// True when the Finder extension and the toolbar app can see the host's choices.
    public var isShared: Bool {
        appGroupID != nil || (snapshotURL != nil && lastSnapshotError == nil)
    }

    // MARK: - Storage

    private func object(forKey key: String) -> Any? {
        if let snapshot { return snapshot.values()[key] }
        return defaults.object(forKey: key)
    }

    private func set(_ value: Any?, forKey key: String) {
        guard snapshot == nil else {
            NSLog("OpenInAgent: settings are read-only here; ignored a change to \(key).")
            return
        }
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
        if role == .writer { writeSnapshot() }
    }

    /// Writes every setting to the snapshot file. The host calls this after
    /// each change and on launch, so choices saved by an older version (which
    /// kept them only in the host's own defaults) reach Finder after updating.
    @discardableResult
    public func writeSnapshot() -> Bool {
        guard role == .writer, let snapshotURL else { return false }
        var values: [String: Any] = [:]
        for key in Key.all {
            if let value = defaults.object(forKey: key) { values[key] = value }
        }
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
            try FileManager.default.createDirectory(at: snapshotURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try data.write(to: snapshotURL, options: .atomic)
            lastSnapshotError = nil
            return true
        } catch {
            lastSnapshotError = error
            NSLog("OpenInAgent: could not write \(snapshotURL.path): \(error.localizedDescription)")
            return false
        }
    }

    // MARK: - Settings

    /// nil means "never configured": callers fall back to each tool's `defaultEnabled`.
    public var enabledToolIDs: [String]? {
        get { object(forKey: Key.enabledToolIDs) as? [String] }
        set { set(newValue, forKey: Key.enabledToolIDs) }
    }

    public var defaultToolID: String? {
        get { object(forKey: Key.defaultToolID) as? String }
        set { set(newValue, forKey: Key.defaultToolID) }
    }

    public var terminalHost: TerminalHost {
        get { (object(forKey: Key.terminalHost) as? String).flatMap(TerminalHost.init(rawValue:)) ?? .terminal }
        set { set(newValue.rawValue, forKey: Key.terminalHost) }
    }

    public var useSubmenu: Bool {
        get { object(forKey: Key.useSubmenu) as? Bool ?? false }
        set { set(newValue, forKey: Key.useSubmenu) }
    }

    public var customTools: [Tool] {
        get {
            guard let data = object(forKey: Key.customTools) as? Data else { return [] }
            return (try? JSONDecoder().decode([Tool].self, from: data)) ?? []
        }
        set {
            set(try? JSONEncoder().encode(newValue), forKey: Key.customTools)
        }
    }

    public var resolvedAppPaths: [String: String] {
        get { object(forKey: Key.resolvedAppPaths) as? [String: String] ?? [:] }
        set { set(newValue, forKey: Key.resolvedAppPaths) }
    }

    /// Result of the host app's last check for terminal agents' commands
    /// (see CommandLocator.scan): tool id to the program's path, "" when it
    /// was not found. nil until the host app has finished a check, in which
    /// case menus show every enabled agent.
    public var commandScan: [String: String]? {
        get { object(forKey: Key.commandScan) as? [String: String] }
        set { set(newValue, forKey: Key.commandScan) }
    }
}

/// The snapshot file, re-read whenever it changes on disk.
final class SnapshotFile {
    let url: URL
    private var cached: [String: Any] = [:]
    private var cachedDate: Date?
    private var cachedSize: Int?
    private let lock = NSLock()

    init(url: URL) { self.url = url }

    func values() -> [String: Any] {
        lock.lock(); defer { lock.unlock() }
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        guard let date = attrs?[.modificationDate] as? Date else {
            cached = [:]; cachedDate = nil; cachedSize = nil
            return cached
        }
        let size = (attrs?[.size] as? NSNumber)?.intValue
        if date != cachedDate || size != cachedSize {
            if let data = try? Data(contentsOf: url),
               let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
                cached = dict
            } else {
                cached = [:]
            }
            cachedDate = date
            cachedSize = size
        }
        return cached
    }
}
