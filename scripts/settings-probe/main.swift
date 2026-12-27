//
//  Settings probe for scripts/test-shared-settings.sh (CI only, not shipped).
//  Built from the app's own SharedSettings.swift.
//
//    probe read <extension id>        print what a reader sees, as JSON
//    probe sandbox-check              exit 0 only if this process is sandboxed
//

import Foundation

let args = CommandLine.arguments
func fail(_ s: String) -> Never { FileHandle.standardError.write((s + "\n").data(using: .utf8)!); exit(2) }

switch args.dropFirst().first {
case "read":
    guard args.count == 3 else { fail("usage: probe read <extension id>") }
    let s = SharedSettings(role: .reader, appGroup: nil,
                           snapshotURL: SharedSettings.snapshotURL(forExtensionID: args[2]))
    let out: [String: Any] = [
        "enabledToolIDs": s.enabledToolIDs as Any? ?? NSNull(),
        "terminalHost": s.terminalHost.rawValue,
        "commandScanKeys": (s.commandScan ?? [:]).keys.sorted(),
        "resolvedAppPathKeys": s.resolvedAppPaths.keys.sorted(),
        // What the old code did here: read the host's own preferences domain.
        "hostDomainEnabledToolIDs": UserDefaults(suiteName: "io.github.openinagent")?.stringArray(forKey: "enabledToolIDs") as Any? ?? NSNull(),
        "home": NSHomeDirectory(),
    ]
    let data = try! JSONSerialization.data(withJSONObject: out, options: [.sortedKeys, .prettyPrinted])
    print(String(data: data, encoding: .utf8)!)
case "sandbox-check":
    // A sandboxed process can't create files directly in the real home folder.
    let real = String(cString: getpwuid(getuid())!.pointee.pw_dir!)
    let probe = real + "/openinagent-sandbox-probe-\(getpid())"
    if FileManager.default.createFile(atPath: probe, contents: Data()) {
        try? FileManager.default.removeItem(atPath: probe)
        print("not sandboxed"); exit(1)
    }
    print("sandboxed (container home: \(NSHomeDirectory()))")
default:
    fail("usage: probe read <id> | sandbox-check")
}
