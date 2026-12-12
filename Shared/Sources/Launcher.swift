//
//  Launcher.swift
//  OpenInAgent
//
//  Two ways to run `openinagent-runner.sh` with a LaunchPlan's arguments:
//
//  - UnixTaskLauncher: for the sandboxed Finder extension. NSUserUnixTask runs
//    a script from ~/Library/Application Scripts/<extension bundle id>/ OUTSIDE
//    the sandbox. Only the user (or our non-sandboxed host app) can put a script
//    there, which is why the host installs it on launch.
//    (OpenInTerminal uses NSUserAppleScriptTask the same way; a shell script
//    lets us pass an argv array and skip a Finder Automation prompt.)
//
//  - ProcessLauncher: for the non-sandboxed host and toolbar apps, which run
//    the copy of the script bundled in their own Resources.
//

import Foundation

public protocol Launcher {
    func run(_ arguments: [String], completion: @escaping (Error?) -> Void)
}

public enum LauncherError: LocalizedError {
    case runnerMissing(String)
    case failed(Int32)

    public var errorDescription: String? {
        switch self {
        case .runnerMissing(let path): return "Helper script not found at \(path). Open the OpenInAgent app once to install it."
        case .failed(let status): return "Helper script exited with status \(status)."
        }
    }
}

public enum Runner {
    public static let scriptName = "openinagent-runner"
    public static let scriptExtension = "sh"
    public static var fileName: String { "\(scriptName).\(scriptExtension)" }
}

public struct UnixTaskLauncher: Launcher {

    public init() {}

    public func run(_ arguments: [String], completion: @escaping (Error?) -> Void) {
        do {
            // Inside the extension this resolves to
            // ~/Library/Application Scripts/<extension bundle id>/
            let dir = try FileManager.default.url(for: .applicationScriptsDirectory,
                                                  in: .userDomainMask,
                                                  appropriateFor: nil,
                                                  create: false)  // read-only from inside the sandbox
            let script = dir.appendingPathComponent(Runner.fileName)
            guard FileManager.default.fileExists(atPath: script.path) else {
                completion(LauncherError.runnerMissing(script.path))
                return
            }
            let task = try NSUserUnixTask(url: script)
            task.execute(withArguments: arguments) { error in
                completion(error)
            }
        } catch {
            completion(error)
        }
    }
}

public struct ProcessLauncher: Launcher {

    let scriptURL: URL?

    public init(bundle: Bundle = .main) {
        scriptURL = bundle.url(forResource: Runner.scriptName, withExtension: Runner.scriptExtension)
    }

    public func run(_ arguments: [String], completion: @escaping (Error?) -> Void) {
        guard let scriptURL else {
            completion(LauncherError.runnerMissing("app bundle Resources"))
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [scriptURL.path] + arguments
        process.terminationHandler = { p in
            completion(p.terminationStatus == 0 ? nil : LauncherError.failed(p.terminationStatus))
        }
        do {
            try process.run()
        } catch {
            completion(error)
        }
    }
}
