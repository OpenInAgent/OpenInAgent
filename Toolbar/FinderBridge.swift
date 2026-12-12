//
//  FinderBridge.swift
//  OpenInAgentToolbar
//
//  Asks Finder (via Apple Events) for the selected items, or the front
//  window's folder, or the Desktop. Same idea as cdto (MIT, see THIRD_PARTY.md),
//  which uses Scripting Bridge from Objective-C. The first call shows macOS's
//  "allow to control Finder" prompt.
//

import AppKit

enum FinderBridge {

    private static let source = """
    tell application "Finder"
        set out to {}
        try
            set sel to selection as alias list
            repeat with anItem in sel
                set end of out to POSIX path of (anItem as alias)
            end repeat
        end try
        if out is {} then
            try
                set end of out to POSIX path of (target of front Finder window as alias)
            on error
                set end of out to POSIX path of (path to desktop folder)
            end try
        end if
        return out
    end tell
    """

    /// Returns Finder's current targets, or the reason it could not.
    static func currentTargets() -> Result<[URL], Error> {
        var errorInfo: NSDictionary?
        guard let script = NSAppleScript(source: source) else {
            return .failure(BridgeError.message("Cannot build the Finder script."))
        }
        let result = script.executeAndReturnError(&errorInfo)
        if let errorInfo {
            let message = errorInfo[NSAppleScript.errorMessage] as? String ?? "Finder did not answer."
            return .failure(BridgeError.message(message))
        }
        var urls: [URL] = []
        let count = result.numberOfItems
        if count > 0 {
            for index in 1...count {
                if let path = result.atIndex(index)?.stringValue {
                    urls.append(URL(fileURLWithPath: path))
                }
            }
        } else if let path = result.stringValue {
            urls.append(URL(fileURLWithPath: path))
        }
        return urls.isEmpty ? .failure(BridgeError.message("Finder returned no folder.")) : .success(urls)
    }

    enum BridgeError: LocalizedError {
        case message(String)
        var errorDescription: String? {
            switch self { case .message(let text): return text }
        }
    }
}
