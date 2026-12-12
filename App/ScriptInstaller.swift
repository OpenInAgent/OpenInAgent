//
//  ScriptInstaller.swift
//  OpenInAgent
//
//  Copies openinagent-runner.sh into the Finder extension's Application Scripts
//  folder, the only place NSUserUnixTask will run a script from. A sandboxed
//  extension cannot write there itself; the user or a non-sandboxed app must.
//  Same approach as OpenInTerminal's ScriptGenerator (MIT, see THIRD_PARTY.md).
//

import Foundation

enum ScriptInstaller {

    /// Must match the extension's PRODUCT_BUNDLE_IDENTIFIER in project.yml.
    static var extensionBundleID: String {
        (Bundle.main.bundleIdentifier ?? "com.example.openinagent") + ".FinderExtension"
    }

    static var scriptsDirectory: URL {
        AppLocator.realHomeDirectory
            .appendingPathComponent("Library/Application Scripts", isDirectory: true)
            .appendingPathComponent(extensionBundleID, isDirectory: true)
    }

    static var installedScriptURL: URL {
        scriptsDirectory.appendingPathComponent(Runner.fileName)
    }

    static var bundledScriptURL: URL? {
        Bundle.main.url(forResource: Runner.scriptName, withExtension: Runner.scriptExtension)
    }

    /// True when the installed copy exists and matches the bundled one.
    static var isUpToDate: Bool {
        guard let bundled = bundledScriptURL,
              let a = try? Data(contentsOf: bundled),
              let b = try? Data(contentsOf: installedScriptURL) else { return false }
        return a == b
    }

    /// Installs or updates the script. Safe to call on every launch.
    static func install() throws {
        guard let bundled = bundledScriptURL else {
            throw LauncherError.runnerMissing("OpenInAgent.app Resources")
        }
        let fm = FileManager.default
        try fm.createDirectory(at: scriptsDirectory, withIntermediateDirectories: true)
        if !isUpToDate {
            let data = try Data(contentsOf: bundled)
            try data.write(to: installedScriptURL, options: .atomic)
        }
        // NSUserUnixTask needs the execute bit.
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: installedScriptURL.path)
    }
}
