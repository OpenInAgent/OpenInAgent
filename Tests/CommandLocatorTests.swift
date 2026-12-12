//
//  CommandLocatorTests.swift
//  OpenInAgentTests — hiding terminal agents whose command isn't installed.
//

import XCTest

final class CommandLocatorTests: XCTestCase {

    private var tmp: URL!

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("openinagent-cmd-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmp)
    }

    private func makeFolder(_ name: String) throws -> String {
        let url = tmp.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url.path
    }

    private func makeProgram(_ name: String, in folder: String, executable: Bool = true) throws {
        let path = folder + "/" + name
        try Data("#!/bin/sh\n".utf8).write(to: URL(fileURLWithPath: path))
        try FileManager.default.setAttributes([.posixPermissions: executable ? 0o755 : 0o644], ofItemAtPath: path)
    }

    private func agent(_ id: String, _ command: String) -> Tool {
        Tool(id: id, name: id, kind: .cli, category: .agentCLI, command: command, acceptsFiles: false)
    }

    // MARK: Showing in menus

    func testAgentsShowUntilTheAppHasChecked() {
        XCTAssertTrue(CommandLocator.shouldShow(agent("claude-code", "claude"), scan: nil))
    }

    func testMissingAgentIsHiddenAndFoundAgentIsShown() {
        let scan = ["claude-code": "/opt/homebrew/bin/claude", "codex-cli": ""]
        XCTAssertTrue(CommandLocator.shouldShow(agent("claude-code", "claude"), scan: scan))
        XCTAssertFalse(CommandLocator.shouldShow(agent("codex-cli", "codex"), scan: scan))
    }

    func testAgentAddedAfterTheLastCheckIsShown() {
        XCTAssertTrue(CommandLocator.shouldShow(agent("custom.cli.new", "aider"), scan: ["codex-cli": ""]))
    }

    func testAppsAreNotAffected() {
        let app = Tool(id: "cursor", name: "Cursor", kind: .app, category: .agentIDE)
        XCTAssertTrue(CommandLocator.shouldShow(app, scan: ["cursor": ""]))
    }

    // MARK: Finding programs

    func testScanRecordsFoundAndMissingAgentsAndSkipsApps() throws {
        let bin = try makeFolder("bin")
        try makeProgram("claude", in: bin)
        let tools = [
            agent("claude-code", "claude --resume"),
            agent("codex-cli", "codex"),
            Tool(id: "zed", name: "Zed", kind: .app, category: .editor),
        ]
        let scan = CommandLocator.scan(tools, searchPath: [bin])
        XCTAssertEqual(scan, ["claude-code": bin + "/claude", "codex-cli": ""])
    }

    func testEarlierFolderWinsAndNonExecutableFilesAreSkipped() throws {
        let first = try makeFolder("first")
        let second = try makeFolder("second")
        try makeProgram("gemini", in: first, executable: false)
        try makeProgram("gemini", in: second)
        XCTAssertEqual(CommandLocator.resolve("gemini", in: [first, second]), second + "/gemini")
        try makeProgram("gemini", in: first)
        XCTAssertEqual(CommandLocator.resolve("gemini", in: [first, second]), first + "/gemini")
    }

    func testCommandGivenAsAPath() throws {
        let bin = try makeFolder("bin")
        try makeProgram("agent", in: bin)
        XCTAssertEqual(CommandLocator.resolve(bin + "/agent", in: []), bin + "/agent")
        XCTAssertEqual(CommandLocator.resolve("~/agent", in: [], home: bin), bin + "/agent")
        XCTAssertNil(CommandLocator.resolve("./agent", in: [bin]))
        XCTAssertNil(CommandLocator.resolve("", in: [bin]))
    }

    func testSearchPathDropsRelativeEntriesAndDuplicates() {
        let dirs = CommandLocator.searchPath(shellPATH: ["/custom/bin", "", ".", "bin", "/opt/homebrew/bin/", "/custom/bin"],
                                             home: "/Users/test")
        XCTAssertEqual(dirs.first, "/custom/bin")
        XCTAssertEqual(dirs.filter { $0 == "/custom/bin" }.count, 1)
        XCTAssertEqual(dirs.filter { $0 == "/opt/homebrew/bin" }.count, 1)
        XCTAssertTrue(dirs.allSatisfy { $0.hasPrefix("/") })
        XCTAssertTrue(dirs.contains("/Users/test/.local/bin"))
    }

    func testCommandExecutableSkipsSettingsAndEnv() {
        XCTAssertEqual(agent("a", "DEBUG=1 claude --resume").commandExecutable, "claude")
        XCTAssertEqual(agent("a", "env A_B=x  codex").commandExecutable, "codex")
        XCTAssertEqual(agent("a", "npx -y @openai/codex").commandExecutable, "npx")
        XCTAssertEqual(agent("a", "=x gemini").commandExecutable, "=x")
    }

    // MARK: Reading the shell PATH

    func testPATHIsTakenFromBetweenMarkersOnly() {
        let output = "Welcome back!\n\n\(CommandLocator.startMarker)/a/bin:/b/bin::/c\(CommandLocator.endMarker)\nbye"
        XCTAssertEqual(CommandLocator.parsePATH(from: output), ["/a/bin", "/b/bin", "/c"])
        XCTAssertNil(CommandLocator.parsePATH(from: "no markers here"))
        XCTAssertNil(CommandLocator.parsePATH(from: CommandLocator.startMarker + CommandLocator.endMarker))
    }

    func testLoginShellPATHFromARealShell() throws {
        let path = try XCTUnwrap(CommandLocator.loginShellPATH(shell: "/bin/sh", timeout: 10))
        XCTAssertTrue(path.contains("/usr/bin") || path.contains("/bin"))
    }

    func testMissingShellGivesNil() {
        XCTAssertNil(CommandLocator.loginShellPATH(shell: tmp.path + "/no-such-shell", timeout: 1))
        XCTAssertNil(CommandLocator.loginShellPATH(shell: "sh", timeout: 1))
    }
}
