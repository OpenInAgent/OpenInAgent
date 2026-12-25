//
//  LaunchPlan.swift
//  OpenInAgent
//
//  Turns (tool, Finder selection) into the argument list for the runner script
//  `openinagent-runner.sh`. Every path stays a separate argument all the way to
//  `/usr/bin/open` or AppleScript's `quoted form of`, so a crafted file or
//  folder name can never be read as shell or AppleScript code.
//  (OpenInTerminal fixed exactly this class of bug in 2.3.9.)
//
//  Foundation-only, so it can be unit tested without AppKit.
//

import Foundation

public enum TerminalHost: String, CaseIterable, Codable, Identifiable {
    case terminal   // Apple Terminal
    case iterm      // iTerm2

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .terminal: return "Terminal"
        case .iterm:    return "iTerm2"
        }
    }
}

public enum LaunchPlan {

    /// Arguments for `openinagent-runner.sh`, or nil if there is nothing to do.
    ///
    /// - Parameters:
    ///   - tool: the catalog entry.
    ///   - appURL: the located .app bundle (required for `.app` tools).
    ///   - targets: Finder selection, or the window's folder when nothing is selected.
    ///   - terminalHost: where `.cli` tools run.
    public static func runnerArguments(tool: Tool,
                                       appURL: URL?,
                                       targets: [URL],
                                       terminalHost: TerminalHost) -> [String]? {
        guard let first = targets.first else { return nil }
        let dir = folder(for: first).path

        switch tool.kind {
        case .app:
            guard let appURL else { return nil }
            if tool.helper != nil {
                // Helper tools always get the folder; the runner starts them in it.
                guard let helper = tool.safeHelperPath else { return nil }
                let args = expand(tool.helperArgs ?? ["{dir}"], app: appURL.path, dir: dir, paths: [dir])
                return ["run-helper", appURL.path, helper, dir] + args
            }
            let paths = tool.acceptsFiles ? targets.map(\.path) : [dir]
            let expanded = expand(tool.effectiveOpenArgs, app: appURL.path, dir: dir, paths: paths)
            return ["open"] + expanded

        case .cli:
            guard let command = tool.command?.trimmingCharacters(in: .whitespaces),
                  !command.isEmpty else { return nil }
            return ["run-in-terminal", terminalHost.rawValue, dir, command]
        }
    }

    /// Replaces `{app}`, `{dir}`, `{dirQuery}` and `{paths}` in an argument template.
    /// `{dirQuery}` is the folder percent-encoded for a URL query value, for apps
    /// that open a folder through their own URL scheme (e.g. `warp://…?path=`).
    public static func expand(_ template: [String], app: String, dir: String, paths: [String]) -> [String] {
        var out: [String] = []
        for token in template {
            if token == "{paths}" {
                out.append(contentsOf: paths)
                continue
            }
            out.append(substitute(token, values: [
                "{app}": app,
                "{dir}": dir,
                "{dirQuery}": queryEncoded(dir),
                "{paths}": paths.first ?? dir,
            ]))
        }
        return out
    }

    /// Percent-encodes everything except letters, digits, `-._~` and `/`, so a
    /// path with spaces, `&`, `#`, `?`, `+` or `=` stays one query value.
    static func queryEncoded(_ value: String) -> String {
        var allowed = CharacterSet()
        allowed.insert(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~/")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    /// Single left-to-right pass, so text inside a substituted path is never
    /// substituted again (a folder literally named "{app}" stays as it is).
    static func substitute(_ token: String, values: [String: String]) -> String {
        var result = ""
        var rest = Substring(token)
        outer: while !rest.isEmpty {
            for (key, value) in values where rest.hasPrefix(key) {
                result += value
                rest = rest.dropFirst(key.count)
                continue outer
            }
            result.append(rest.removeFirst())
        }
        return result
    }

    /// The folder to use for a Finder item: the item itself if it is a plain
    /// folder, otherwise its parent (files, and packages such as `Foo.app`,
    /// like cdto does).
    public static func folder(for url: URL) -> URL {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        var isDir: ObjCBool = false
        let existsAsDirectory = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
        let isDirectory = values?.isDirectory ?? (existsAsDirectory || url.hasDirectoryPath)
        let isPackage = values?.isPackage ?? false
        if isDirectory && !isPackage {
            return url
        }
        return url.deletingLastPathComponent()
    }
}
