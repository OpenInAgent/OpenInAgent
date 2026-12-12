//
//  ToolCatalog.swift
//  OpenInAgent
//
//  Loads the built-in catalog (Shared/Resources/tools.json, bundled into every
//  target) and merges the user's custom tools. Adding a tool is a JSON edit,
//  not a code change.
//

import Foundation

public enum ToolCatalog {

    public static func builtIn(bundle: Bundle = .main) -> [Tool] {
        guard let url = bundle.url(forResource: "tools", withExtension: "json") else {
            NSLog("OpenInAgent: tools.json missing from \(bundle.bundlePath)")
            return []
        }
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(CatalogFile.self, from: data).tools
        } catch {
            NSLog("OpenInAgent: cannot read tools.json: \(error)")
            return []
        }
    }

    /// Built-in tools followed by custom ones. A custom tool with the same id
    /// as a built-in one replaces it, so users can override a bundle id or a
    /// command without rebuilding.
    public static func all(settings: SharedSettings = .shared, bundle: Bundle = .main) -> [Tool] {
        let custom = settings.customTools
        let customIDs = Set(custom.map(\.id))
        return builtIn(bundle: bundle).filter { !customIDs.contains($0.id) } + custom
    }

    /// Tools that should appear in menus, in the user's order.
    /// `isAvailable` decides whether a never-configured tool is shown by default.
    public static func enabled(settings: SharedSettings = .shared,
                               bundle: Bundle = .main,
                               isAvailable: (Tool) -> Bool) -> [Tool] {
        let tools = all(settings: settings, bundle: bundle)
        if let ids = settings.enabledToolIDs {
            let byID = Dictionary(tools.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            return ids.compactMap { byID[$0] }
        }
        return tools.filter { $0.defaultEnabled && isAvailable($0) }
    }

    private struct CatalogFile: Decodable {
        var version: Int
        var tools: [Tool]
    }
}
