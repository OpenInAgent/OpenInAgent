//
//  CommandLocator.swift
//  OpenInAgent
//
//  Works out whether a terminal agent's command (claude, codex, gemini…) is
//  installed, so the Finder menu and the toolbar app can hide the ones that
//  are not.
//
//  Only the host app runs the check. A GUI app does not get the user's shell
//  PATH (it gets launchd's /usr/bin:/bin:/usr/sbin:/sbin), so the host asks the
//  user's login shell for its PATH once per launch, adds a list of common
//  install folders, and looks for each command's program in those folders. The
//  host app is not sandboxed, so it can start the shell; the sandboxed Finder
//  extension could not, which is why the result is saved to the App Group
//  (SharedSettings.commandScan) for the extension and the toolbar app to read.
//
//  No tool's command is ever passed to the shell: the shell only prints $PATH,
//  and the lookup itself is a plain file check. That keeps a custom command
//  such as `claude; rm -rf ~` from running during the check.
//
//  Foundation only, so the unit tests can cover it.
//

import Foundation

public enum CommandLocator {

    // MARK: - Showing tools in menus

    /// Whether a tool belongs in the Finder menu or the toolbar app's menu.
    ///
    /// - Apps are decided elsewhere (AppLocator), so this returns true for them.
    /// - `scan == nil` means the host app has never finished a scan (first
    ///   launch, or settings not shared): show the agent rather than leave the
    ///   menu empty.
    /// - A tool missing from the scan was added after the last scan: show it
    ///   until the next scan decides.
    /// - An empty path means "checked, not found": hide it.
    public static func shouldShow(_ tool: Tool, scan: [String: String]?) -> Bool {
        guard tool.kind == .cli else { return true }
        guard let scan, let path = scan[tool.id] else { return true }
        return !path.isEmpty
    }

    /// Checks every `.cli` tool. The result maps tool id to the program's full
    /// path, or to "" when it was not found. Store it as SharedSettings.commandScan.
    public static func scan(_ tools: [Tool],
                            searchPath: [String],
                            isExecutable: (String) -> Bool = FileManager.default.isExecutableFile(atPath:)) -> [String: String] {
        var result: [String: String] = [:]
        for tool in tools where tool.kind == .cli {
            let found = tool.commandExecutable.flatMap {
                resolve($0, in: searchPath, isExecutable: isExecutable)
            }
            result[tool.id] = found ?? ""
        }
        return result
    }

    // MARK: - Finding a program

    /// Full path of `name` in the first folder of `searchPath` that has it as
    /// an executable file. A name with a slash is taken as a path (`~/` is
    /// expanded); relative paths are not resolved, since there is no folder to
    /// resolve them against yet.
    public static func resolve(_ name: String,
                               in searchPath: [String],
                               home: String = realHomeDirectory,
                               isExecutable: (String) -> Bool = FileManager.default.isExecutableFile(atPath:)) -> String? {
        guard !name.isEmpty else { return nil }
        if name.contains("/") {
            let path = name.hasPrefix("~/") ? home + String(name.dropFirst(1)) : name
            guard path.hasPrefix("/") else { return nil }
            return isExecutable(path) ? path : nil
        }
        for dir in searchPath {
            let path = (dir.hasSuffix("/") ? dir : dir + "/") + name
            if isExecutable(path) { return path }
        }
        return nil
    }

    /// The folders to search: the login shell's PATH first (if it was read),
    /// then common install folders. Duplicates and anything that is not an
    /// absolute path (empty entries, ".", "bin") are dropped, because a
    /// relative entry would depend on whatever folder the check runs in.
    public static func searchPath(shellPATH: [String]?, home: String = realHomeDirectory) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for dir in (shellPATH ?? []) + commonDirectories(home: home) {
            let trimmed = dir.count > 1 && dir.hasSuffix("/") ? String(dir.dropLast()) : dir
            guard trimmed.hasPrefix("/"), seen.insert(trimmed).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    /// Where agent CLIs usually end up when the shell's PATH could not be read.
    /// Version managers (nvm, fnm, asdf, mise) put programs in per-version
    /// folders that only the shell PATH reveals; their shim folders are listed.
    public static func commonDirectories(home: String = realHomeDirectory) -> [String] {
        [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "\(home)/.local/bin",
            "\(home)/.claude/local",
            "\(home)/.opencode/bin",
            "\(home)/.npm-global/bin",
            "\(home)/.bun/bin",
            "\(home)/.volta/bin",
            "\(home)/.deno/bin",
            "\(home)/.cargo/bin",
            "\(home)/go/bin",
            "\(home)/Library/pnpm",
            "\(home)/.yarn/bin",
            "\(home)/.local/share/mise/shims",
            "\(home)/.asdf/shims",
            "\(home)/.nix-profile/bin",
            "/run/current-system/sw/bin",
            "\(home)/bin",
        ]
    }

    // MARK: - Reading the login shell's PATH

    static let startMarker = "__OPENINAGENT_PATH_START__"
    static let endMarker = "__OPENINAGENT_PATH_END__"

    /// Starts the user's login shell, asks it to print $PATH and returns the
    /// folders, or nil if that failed. Blocks for up to `timeout` seconds per
    /// try, so call it off the main thread.
    ///
    /// It first tries an interactive login shell (`-i -l`), because many people
    /// set PATH in ~/.zshrc or ~/.bashrc (nvm, fnm, mise), which only
    /// interactive shells read. Prompt themes and greetings may print extra
    /// text, so the PATH is wrapped in markers. If that try fails or hangs, it
    /// tries a plain login shell (`-l`).
    public static func loginShellPATH(shell: String = userShell, timeout: TimeInterval = 4) -> [String]? {
        guard shell.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: shell) else { return nil }
        // printf works the same in sh, bash, zsh and fish; fish joins a quoted
        // "$PATH" with colons too.
        let script = "printf '\\n\(startMarker)%s\(endMarker)\\n' \"$PATH\""
        for flags in [["-i", "-l"], ["-l"]] {
            if let output = run(shell, arguments: flags + ["-c", script], timeout: timeout),
               let path = parsePATH(from: output) {
                return path
            }
        }
        return nil
    }

    /// Pulls the PATH out of the shell's output, ignoring anything printed
    /// around it. Returns nil when the markers are missing or PATH is empty.
    public static func parsePATH(from output: String) -> [String]? {
        guard let start = output.range(of: startMarker),
              let end = output.range(of: endMarker, range: start.upperBound..<output.endIndex) else {
            return nil
        }
        let dirs = output[start.upperBound..<end.lowerBound]
            .split(separator: ":", omittingEmptySubsequences: true)
            .map(String.init)
        return dirs.isEmpty ? nil : dirs
    }

    /// The user's login shell from the user database (a GUI app's $SHELL is
    /// not always set), falling back to $SHELL, then zsh.
    public static var userShell: String {
        if let pw = getpwuid(getuid()), let shell = pw.pointee.pw_shell {
            let value = String(cString: shell)
            if value.hasPrefix("/") { return value }
        }
        if let env = ProcessInfo.processInfo.environment["SHELL"], env.hasPrefix("/") { return env }
        return "/bin/zsh"
    }

    /// The user's real home folder (same as AppLocator.realHomeDirectory, kept
    /// here so this file stays Foundation-only).
    public static var realHomeDirectory: String {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
            return String(cString: dir)
        }
        return NSHomeDirectory()
    }

    /// Runs a program with no input and returns what it printed, or nil if it
    /// could not start or did not finish in time (it is then stopped).
    static func run(_ executable: String, arguments: [String], timeout: TimeInterval) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: realHomeDirectory, isDirectory: true)
        var environment = ProcessInfo.processInfo.environment
        environment["TERM"] = "dumb"   // keeps prompt themes from drawing
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe

        // Read as output arrives, so a chatty shell cannot fill the pipe and stall.
        let output = OutputBuffer()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            output.append(handle.availableData)
        }

        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do {
            try process.run()
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            return nil
        }
        if finished.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            _ = finished.wait(timeout: .now() + 1)
            pipe.fileHandleForReading.readabilityHandler = nil
            return nil
        }
        // Don't read to end of file: something started from the user's rc
        // files (an ssh-agent, a daemon) may still hold the pipe open. The shell
        // printed the marker before it exited, so wait briefly for it instead.
        let endBytes = Data(endMarker.utf8)
        for _ in 0..<20 {
            if output.contains(endBytes) { break }
            Thread.sleep(forTimeInterval: 0.025)
        }
        pipe.fileHandleForReading.readabilityHandler = nil
        return String(decoding: output.snapshot(), as: UTF8.self)
    }
}

/// Output collected from a pipe's readability handler, which runs on another
/// thread, so every access takes the lock.
private final class OutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock(); defer { lock.unlock() }
        data.append(chunk)
    }

    func contains(_ bytes: Data) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return data.range(of: bytes) != nil
    }

    func snapshot() -> Data {
        lock.lock(); defer { lock.unlock() }
        return data
    }
}
