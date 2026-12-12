//
//  SharedSettings.swift
//  OpenInAgent
//
//  Settings shared by the host app (writes), the Finder extension and the
//  toolbar app (read). Stored in an App Group so the sandboxed extension can
//  read them. The group id comes from the `OpenInAgentAppGroup` key in each
//  target's Info.plist, which project.yml fills from OPENINAGENT_APP_GROUP
//  (`<TeamID>.<bundle prefix>`; team-prefixed groups avoid the macOS 15
//  "would like to access data from other apps" prompt).
//

import Foundation

public final class SharedSettings {

    public static let shared = SharedSettings()

    public let defaults: UserDefaults
    public let appGroupID: String?

    private enum Key {
        static let enabledToolIDs = "enabledToolIDs"       // [String], menu order
        static let defaultToolID = "defaultToolID"         // String, toolbar app's one-click tool
        static let terminalHost = "terminalHost"           // TerminalHost.rawValue
        static let useSubmenu = "useSubmenu"               // Bool
        static let customTools = "customTools"             // Data, JSON [Tool]
        static let resolvedAppPaths = "resolvedAppPaths"   // [toolID: app path], written by host scan
        static let commandScan = "commandScan"             // [toolID: program path or ""], written by host scan
    }

    public init(bundle: Bundle = .main) {
        let group = bundle.object(forInfoDictionaryKey: "OpenInAgentAppGroup") as? String
        if let group, !group.isEmpty, !group.hasPrefix("$("), !group.hasPrefix("."), let suite = UserDefaults(suiteName: group) {
            defaults = suite
            appGroupID = group
        } else {
            NSLog("OpenInAgent: App Group not configured; settings are not shared with the Finder extension.")
            defaults = .standard
            appGroupID = nil
        }
    }

    /// nil means "never configured": callers fall back to each tool's `defaultEnabled`.
    public var enabledToolIDs: [String]? {
        get { defaults.stringArray(forKey: Key.enabledToolIDs) }
        set { defaults.set(newValue, forKey: Key.enabledToolIDs) }
    }

    public var defaultToolID: String? {
        get { defaults.string(forKey: Key.defaultToolID) }
        set { defaults.set(newValue, forKey: Key.defaultToolID) }
    }

    public var terminalHost: TerminalHost {
        get { defaults.string(forKey: Key.terminalHost).flatMap(TerminalHost.init(rawValue:)) ?? .terminal }
        set { defaults.set(newValue.rawValue, forKey: Key.terminalHost) }
    }

    public var useSubmenu: Bool {
        get { defaults.bool(forKey: Key.useSubmenu) }
        set { defaults.set(newValue, forKey: Key.useSubmenu) }
    }

    public var customTools: [Tool] {
        get {
            guard let data = defaults.data(forKey: Key.customTools) else { return [] }
            return (try? JSONDecoder().decode([Tool].self, from: data)) ?? []
        }
        set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.customTools)
        }
    }

    public var resolvedAppPaths: [String: String] {
        get { defaults.dictionary(forKey: Key.resolvedAppPaths) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: Key.resolvedAppPaths) }
    }

    /// Result of the host app's last check for terminal agents' commands
    /// (see CommandLocator.scan): tool id to the program's path, "" when it
    /// was not found. nil until the host app has finished a check, in which
    /// case menus show every enabled agent.
    public var commandScan: [String: String]? {
        get { defaults.dictionary(forKey: Key.commandScan) as? [String: String] }
        set { defaults.set(newValue, forKey: Key.commandScan) }
    }
}
