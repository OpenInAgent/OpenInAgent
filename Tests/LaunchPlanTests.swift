//
//  LaunchPlanTests.swift
//  OpenInAgentTests — covers the Foundation-only core: argument building,
//  placeholder expansion, folder rules and lenient catalog decoding.
//

import XCTest

final class LaunchPlanTests: XCTestCase {

    private var tmp: URL!

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("openinagent-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tmp)
    }

    private func makeFolder(_ name: String) throws -> URL {
        let url = tmp.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeFile(_ name: String, in folder: URL) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data().write(to: url)
        return url
    }

    func testEditorGetsEverySelectedItem() throws {
        let folder = try makeFolder("proj")
        let a = try makeFile("a.swift", in: folder)
        let b = try makeFile("b.swift", in: folder)
        let tool = Tool(id: "vscode", name: "VS Code", kind: .app, category: .editor)
        let args = LaunchPlan.runnerArguments(tool: tool,
                                              appURL: URL(fileURLWithPath: "/Applications/Visual Studio Code.app"),
                                              targets: [a, b],
                                              terminalHost: .terminal)
        XCTAssertEqual(args, ["open", "-a", "/Applications/Visual Studio Code.app", a.path, b.path])
    }

    func testFolderOnlyToolGetsParentOfFile() throws {
        let folder = try makeFolder("proj")
        let file = try makeFile("README.md", in: folder)
        let tool = Tool(id: "terminal", name: "Terminal", kind: .app, category: .terminal, acceptsFiles: false)
        let args = LaunchPlan.runnerArguments(tool: tool,
                                              appURL: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"),
                                              targets: [file],
                                              terminalHost: .terminal)
        XCTAssertEqual(args?.last, folder.path)
    }

    func testCLIRunsInTerminalAtFolder() throws {
        let folder = try makeFolder("proj")
        let tool = Tool(id: "claude-code", name: "Claude Code", kind: .cli, category: .agentCLI, command: "claude")
        let args = LaunchPlan.runnerArguments(tool: tool, appURL: nil, targets: [folder], terminalHost: .iterm)
        XCTAssertEqual(args, ["run-in-terminal", "iterm", folder.path, "claude"])
    }

    func testTemplateWithInlinePlaceholder() {
        let out = LaunchPlan.expand(["-na", "{app}", "--args", "--working-directory={dir}"],
                                    app: "/A.app", dir: "/d", paths: ["/d/x"])
        XCTAssertEqual(out, ["-na", "/A.app", "--args", "--working-directory=/d"])
    }

    func testPlaceholderTextInsidePathIsNotExpandedTwice() {
        let out = LaunchPlan.expand(["{dir}"], app: "/A.app", dir: "/tmp/{app} $(x)", paths: [])
        XCTAssertEqual(out, ["/tmp/{app} $(x)"])
    }

    func testNoTargetsMeansNothingToDo() {
        let tool = Tool(id: "x", name: "X", kind: .app, category: .editor)
        XCTAssertNil(LaunchPlan.runnerArguments(tool: tool, appURL: URL(fileURLWithPath: "/X.app"),
                                                targets: [], terminalHost: .terminal))
    }

    func testLenientDecoding() throws {
        let json = #"{"id":"t","name":"T","kind":"cli","command":"codex"}"#.data(using: .utf8)!
        let tool = try JSONDecoder().decode(Tool.self, from: json)
        XCTAssertEqual(tool.category, .custom)
        XCTAssertFalse(tool.acceptsFiles)
        XCTAssertEqual(tool.commandExecutable, "codex")
    }

    func testDirQueryIsPercentEncodedForURLSchemes() throws {
        let folder = try makeFolder("my proj&a#b?c=d+e")
        let tool = Tool(id: "warp", name: "Warp", kind: .app, category: .terminal,
                        openArgs: ["-a", "{app}", "warp://action/new_window?path={dirQuery}"],
                        acceptsFiles: false)
        let args = LaunchPlan.runnerArguments(tool: tool,
                                              appURL: URL(fileURLWithPath: "/Applications/Warp.app"),
                                              targets: [folder],
                                              terminalHost: .terminal)
        let url = try XCTUnwrap(args?.last)
        XCTAssertTrue(url.hasPrefix("warp://action/new_window?path=/"))
        XCTAssertTrue(url.hasSuffix("/my%20proj%26a%23b%3Fc%3Dd%2Be"), url)
        let comps = try XCTUnwrap(URLComponents(string: url))
        XCTAssertEqual(comps.queryItems?.first?.value.map { URL(fileURLWithPath: $0).standardizedFileURL.path },
                       folder.standardizedFileURL.path)
    }

    func testHelperToolRunsInsideTheBundleInTheFolder() throws {
        let folder = try makeFolder("repo one")
        let file = try makeFile("a.txt", in: folder)
        let tool = Tool(id: "sublime-merge", name: "Sublime Merge", kind: .app, category: .git,
                        helper: "Contents/SharedSupport/bin/smerge", acceptsFiles: false)
        let app = URL(fileURLWithPath: "/Applications/Sublime Merge.app")
        let args = LaunchPlan.runnerArguments(tool: tool, appURL: app, targets: [file], terminalHost: .terminal)
        XCTAssertEqual(args, ["run-helper", app.path, "Contents/SharedSupport/bin/smerge", folder.path, folder.path])
    }

    func testHelperArgsAreExpanded() throws {
        let folder = try makeFolder("proj")
        let tool = Tool(id: "delta", name: "Delta", kind: .app, category: .agentIDE,
                        helper: "Contents/MacOS/delta", helperArgs: ["open", "."], acceptsFiles: false)
        let app = URL(fileURLWithPath: "/Applications/Delta.app")
        let args = LaunchPlan.runnerArguments(tool: tool, appURL: app, targets: [folder], terminalHost: .terminal)
        XCTAssertEqual(args, ["run-helper", app.path, "Contents/MacOS/delta", folder.path, "open", "."])
    }

    func testUnsafeHelperPathsAreRefused() throws {
        let folder = try makeFolder("proj")
        let app = URL(fileURLWithPath: "/Applications/X.app")
        for bad in ["/bin/sh", "../x", "Contents/../../x", "Contents//bin", "Contents/./x", ""] {
            let tool = Tool(id: "x", name: "X", kind: .app, category: .custom, helper: bad)
            XCTAssertNil(LaunchPlan.runnerArguments(tool: tool, appURL: app, targets: [folder], terminalHost: .terminal), bad)
        }
    }

    func testHelperDecodesFromJSON() throws {
        let json = #"{"id":"t","name":"T","kind":"app","helper":"Contents/MacOS/t","helperArgs":["--open","{dir}"]}"#.data(using: .utf8)!
        let tool = try JSONDecoder().decode(Tool.self, from: json)
        XCTAssertEqual(tool.helper, "Contents/MacOS/t")
        XCTAssertEqual(tool.helperArgs, ["--open", "{dir}"])
    }
}
