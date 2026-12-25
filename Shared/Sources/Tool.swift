//
//  Tool.swift
//  OpenInAgent — shared by the host app, the Finder extension and the toolbar app.
//
//  A Tool is one entry of the catalog: either a Mac app that is opened with
//  `/usr/bin/open`, or a command-line tool (e.g. `claude`, `codex`) that is run
//  inside a terminal window whose working directory is the Finder folder.
//
//  This file is Foundation-only on purpose, so it can be unit tested anywhere.
//

import Foundation

public struct Tool: Codable, Identifiable, Hashable {

    public enum Kind: String, Codable {
        /// A Mac app, launched with `/usr/bin/open` and `openArgs`.
        case app
        /// A command-line program run in a new terminal window at the folder.
        case cli
    }

    public enum Category: String, Codable, CaseIterable {
        case agentIDE, agentCLI, agentApp, editor, ide, terminal, git, custom

        public var title: String {
            switch self {
            case .agentIDE: return "AI editors"
            case .agentCLI: return "AI coding agents (terminal)"
            case .agentApp: return "AI desktop apps"
            case .editor:   return "Editors"
            case .ide:      return "IDEs"
            case .terminal: return "Terminals"
            case .git:      return "Git clients"
            case .custom:   return "Custom"
            }
        }
    }

    public var id: String
    public var name: String
    public var kind: Kind
    public var category: Category

    /// Bundle identifiers to try, in order (apps only).
    public var bundleIDs: [String]
    /// App file names without `.app`, used when no bundle id matches (apps only).
    public var appNames: [String]

    /// Arguments passed to `/usr/bin/open` (apps only). Placeholders:
    ///   `{app}`   path of the located .app bundle
    ///   `{dir}`   the folder (a selected file is replaced by its parent folder)
    ///   `{paths}` every selected item, one argument each (expands in place)
    /// A placeholder may sit inside a token, e.g. `--working-directory={dir}`.
    /// When nil, a default is used: `-a {app} {paths}` or `-a {app} {dir}`.
    public var openArgs: [String]?

    /// A command-line helper inside the located .app bundle, as a path relative
    /// to the bundle (e.g. `Contents/SharedSupport/bin/smerge`), for apps that
    /// only open a folder through their own command-line tool. When set, the
    /// runner starts the helper in the folder instead of calling `open`.
    /// Comes only from the catalog, never from a file name.
    public var helper: String?
    /// Arguments for `helper` (placeholders as in `openArgs`). Default `{dir}`.
    public var helperArgs: [String]?

    /// Shell command for `.cli` tools, e.g. `claude`. Runs after `cd <folder>`.
    /// Comes only from the catalog or the user's own settings, never from a path.
    public var command: String?

    /// Whether the tool should receive selected files. If false, it always gets the folder.
    public var acceptsFiles: Bool
    /// Shown in the menu on first run when the tool is installed.
    public var defaultEnabled: Bool
    /// Free text shown in Settings (e.g. "bundle id unverified").
    public var note: String?

    public init(id: String,
                name: String,
                kind: Kind,
                category: Category,
                bundleIDs: [String] = [],
                appNames: [String] = [],
                openArgs: [String]? = nil,
                helper: String? = nil,
                helperArgs: [String]? = nil,
                command: String? = nil,
                acceptsFiles: Bool = true,
                defaultEnabled: Bool = false,
                note: String? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.category = category
        self.bundleIDs = bundleIDs
        self.appNames = appNames
        self.openArgs = openArgs
        self.helper = helper
        self.helperArgs = helperArgs
        self.command = command
        self.acceptsFiles = acceptsFiles
        self.defaultEnabled = defaultEnabled
        self.note = note
    }

    // Lenient decoding so tools.json entries can leave optional keys out.
    private enum CodingKeys: String, CodingKey {
        case id, name, kind, category, bundleIDs, appNames, openArgs, helper, helperArgs, command,
             acceptsFiles, defaultEnabled, note
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        let decodedKind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .app
        kind = decodedKind
        category = try c.decodeIfPresent(Category.self, forKey: .category) ?? .custom
        bundleIDs = try c.decodeIfPresent([String].self, forKey: .bundleIDs) ?? []
        appNames = try c.decodeIfPresent([String].self, forKey: .appNames) ?? []
        openArgs = try c.decodeIfPresent([String].self, forKey: .openArgs)
        helper = try c.decodeIfPresent(String.self, forKey: .helper)
        helperArgs = try c.decodeIfPresent([String].self, forKey: .helperArgs)
        command = try c.decodeIfPresent(String.self, forKey: .command)
        acceptsFiles = try c.decodeIfPresent(Bool.self, forKey: .acceptsFiles) ?? (decodedKind == .app)
        defaultEnabled = try c.decodeIfPresent(Bool.self, forKey: .defaultEnabled) ?? false
        note = try c.decodeIfPresent(String.self, forKey: .note)
    }

    /// The `open` arguments actually used for this tool.
    public var effectiveOpenArgs: [String] {
        if let openArgs, !openArgs.isEmpty { return openArgs }
        return acceptsFiles ? ["-a", "{app}", "{paths}"] : ["-a", "{app}", "{dir}"]
    }

    /// `helper`, if it is a safe path inside a bundle: relative, no `..`,
    /// no empty or `.` parts. The runner checks this again.
    public var safeHelperPath: String? {
        guard let helper, !helper.isEmpty, !helper.hasPrefix("/") else { return nil }
        let parts = helper.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { return nil }
        return helper
    }

    /// The program `command` runs, used to look for it on disk: the first
    /// word, skipping leading `NAME=value` settings and a leading `env`
    /// (so `DEBUG=1 claude --resume` gives `claude`).
    public var commandExecutable: String? {
        guard let command else { return nil }
        var words = command.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)[...]
        while let first = words.first, first == "env" || Self.isAssignment(first) {
            words = words.dropFirst()
        }
        return words.first
    }

    private static func isAssignment(_ word: String) -> Bool {
        guard let eq = word.firstIndex(of: "="), eq != word.startIndex else { return false }
        let name = word[..<eq]
        guard let first = name.first, first == "_" || first.isLetter else { return false }
        return name.allSatisfy { $0 == "_" || $0.isLetter || $0.isNumber }
    }
}
