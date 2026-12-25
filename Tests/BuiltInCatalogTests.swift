//
//  BuiltInCatalogTests.swift
//  OpenInAgentTests — checks the bundled tools.json: it decodes, ids are
//  unique, apps can be found and terminal agents have a command.
//

import XCTest

final class BuiltInCatalogTests: XCTestCase {

    private struct CatalogFile: Decodable { let tools: [Tool] }

    private func loadTools() throws -> [Tool] {
        let bundle = Bundle(for: BuiltInCatalogTests.self)
        let url = try XCTUnwrap(bundle.url(forResource: "tools", withExtension: "json"),
                                "tools.json is missing from the test bundle")
        return try JSONDecoder().decode(CatalogFile.self, from: Data(contentsOf: url)).tools
    }

    func testCatalogDecodesWithUniqueIDs() throws {
        let tools = try loadTools()
        XCTAssertGreaterThan(tools.count, 50)
        let ids = tools.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "duplicate tool ids")
        XCTAssertFalse(tools.contains { $0.category == .custom }, "a built-in entry has an unknown category")
    }

    func testEveryAppCanBeFoundAndEveryAgentHasACommand() throws {
        for tool in try loadTools() {
            switch tool.kind {
            case .app:
                XCTAssertFalse(tool.bundleIDs.isEmpty && tool.appNames.isEmpty, "\(tool.id) has no bundle id or app name")
                XCTAssertNil(tool.command, "\(tool.id) is an app with a command")
                if tool.helper != nil {
                    XCTAssertNotNil(tool.safeHelperPath, "\(tool.id) helper must be a plain path inside the bundle")
                    XCTAssertNil(tool.openArgs, "\(tool.id) has both a helper and open arguments")
                } else {
                    XCTAssertTrue(tool.effectiveOpenArgs.contains { $0.contains("{app}") }, "\(tool.id) never opens {app}")
                }
            case .cli:
                let exe = try XCTUnwrap(tool.commandExecutable, "\(tool.id) has no command")
                XCTAssertFalse(exe.contains("/"), "\(tool.id) command should be a bare program name")
            }
        }
    }

    func testTerminalsAndAgentAppsGetTheFolderOnly() throws {
        for tool in try loadTools() where [.terminal, .agentApp, .git].contains(tool.category) || tool.helper != nil {
            XCTAssertFalse(tool.acceptsFiles, "\(tool.id) should get the folder, not files")
        }
    }

    func testOnlyClaudeAndCodexAgentsAreOnByDefault() throws {
        let onAgents = try loadTools().filter { $0.category == .agentCLI && $0.defaultEnabled }.map(\.id)
        XCTAssertEqual(Set(onAgents), ["claude-code", "codex-cli"])
    }
}
