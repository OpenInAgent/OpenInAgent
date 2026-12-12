//
//  AppLocator.swift
//  OpenInAgent
//
//  Finds where a tool is installed. Apps: Launch Services by bundle id first
//  (works inside the sandbox), then well-known folders by name (catches
//  JetBrains Toolbox installs and apps whose bundle id we got wrong).
//  CLI tools are checked by CommandLocator (host app only).
//
//  The host app runs the full scan and caches the result in SharedSettings;
//  the sandboxed extension only does the cheap bundle-id lookup as a fallback.
//

import AppKit

public enum AppLocator {

    /// The user's real home folder, even inside the sandbox
    /// (NSHomeDirectory() returns the container there).
    public static var realHomeDirectory: URL {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: dir), isDirectory: true)
        }
        return URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    }

    /// Full lookup (host app / toolbar app).
    public static func locate(_ tool: Tool) -> URL? {
        guard tool.kind == .app else { return nil }
        if let url = locateByBundleID(tool) { return url }
        let fm = FileManager.default
        for dir in appSearchDirectories {
            for name in tool.appNames {
                let url = dir.appendingPathComponent(name + ".app", isDirectory: true)
                if fm.fileExists(atPath: url.path) { return url }
            }
        }
        return nil
    }

    /// Cheap lookup that is safe in the sandboxed extension.
    public static func locateByBundleID(_ tool: Tool) -> URL? {
        for id in tool.bundleIDs {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                return url
            }
        }
        return nil
    }

    /// Path from the host's last scan, else a bundle-id lookup.
    /// The cached path is not re-checked with fileExists: inside the sandbox
    /// that check fails for ~/Applications (JetBrains Toolbox, user installs)
    /// even when the app is there. The host rescans every time it is opened.
    public static func resolved(_ tool: Tool, settings: SharedSettings = .shared) -> URL? {
        if let path = settings.resolvedAppPaths[tool.id] {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return locateByBundleID(tool)
    }

    static var appSearchDirectories: [URL] {
        let home = realHomeDirectory
        return [
            "/Applications",
            "/Applications/Utilities",
            "/System/Applications",
            "/System/Applications/Utilities",
            "/Applications/JetBrains Toolbox",
        ].map { URL(fileURLWithPath: $0, isDirectory: true) } + [
            home.appendingPathComponent("Applications", isDirectory: true),
            home.appendingPathComponent("Applications/JetBrains Toolbox", isDirectory: true),
        ]
    }

    /// Icon for a menu item, 16x16.
    public static func menuIcon(for tool: Tool, appURL: URL?) -> NSImage? {
        let image: NSImage?
        if let appURL {
            image = NSWorkspace.shared.icon(forFile: appURL.path)
        } else if tool.kind == .cli {
            image = NSImage(systemSymbolName: "terminal", accessibilityDescription: tool.name)
        } else {
            image = nil
        }
        image?.size = NSSize(width: 16, height: 16)
        return image
    }
}
