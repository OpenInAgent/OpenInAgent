//
//  SharedSettingsTests.swift
//  OpenInAgentTests — the host writes a snapshot file that readers (the
//  Finder extension, the toolbar app) use when there is no App Group.
//

import XCTest

final class SharedSettingsTests: XCTestCase {

    private var dir: URL!
    private var suiteName: String!
    private var hostDefaults: UserDefaults!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("openinagent-settings-\(UUID().uuidString)", isDirectory: true)
        suiteName = "openinagent.tests.\(UUID().uuidString)"
        hostDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDownWithError() throws {
        hostDefaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: dir)
    }

    private var snapshot: URL { dir.appendingPathComponent("io.example.FinderExtension/settings.plist") }

    private func writer(group: String? = nil) -> SharedSettings {
        SharedSettings(role: .writer, appGroup: group, snapshotURL: snapshot, defaults: hostDefaults)
    }

    private func reader(group: String? = nil) -> SharedSettings {
        // A reader's own defaults must not be where the values come from.
        SharedSettings(role: .reader, appGroup: group, snapshotURL: snapshot,
                       defaults: UserDefaults(suiteName: "openinagent.tests.empty.\(UUID().uuidString)")!)
    }

    func testReaderSeesWhatTheHostChose() throws {
        let host = writer()
        host.enabledToolIDs = ["zed", "claude-code", "ghostty"]
        host.defaultToolID = "zed"
        host.terminalHost = .iterm
        host.useSubmenu = true
        host.customTools = [Tool(id: "custom.app.x", name: "X", kind: .app, category: .custom, appNames: ["X"])]
        host.resolvedAppPaths = ["zed": "/Applications/Zed.app"]
        host.commandScan = ["claude-code": "/opt/homebrew/bin/claude", "codex-cli": ""]

        let finder = reader()
        XCTAssertNil(finder.appGroupID)
        XCTAssertEqual(finder.enabledToolIDs, ["zed", "claude-code", "ghostty"])
        XCTAssertEqual(finder.defaultToolID, "zed")
        XCTAssertEqual(finder.terminalHost, .iterm)
        XCTAssertTrue(finder.useSubmenu)
        XCTAssertEqual(finder.customTools.map(\.id), ["custom.app.x"])
        XCTAssertEqual(finder.resolvedAppPaths, ["zed": "/Applications/Zed.app"])
        XCTAssertEqual(finder.commandScan, ["claude-code": "/opt/homebrew/bin/claude", "codex-cli": ""])
    }

    func testReaderPicksUpLaterChanges() throws {
        let host = writer()
        let finder = reader()
        XCTAssertNil(finder.enabledToolIDs, "no snapshot yet means built-in defaults")
        host.enabledToolIDs = ["vscode"]
        XCTAssertEqual(finder.enabledToolIDs, ["vscode"])
        host.enabledToolIDs = ["vscode", "terminal", "xcode"]
        XCTAssertEqual(finder.enabledToolIDs, ["vscode", "terminal", "xcode"])
        host.useSubmenu = true
        XCTAssertTrue(finder.useSubmenu)
        host.useSubmenu = false
        XCTAssertFalse(finder.useSubmenu)
    }

    func testChoicesSavedBeforeTheSnapshotExistedAreCopied() throws {
        // An older version kept choices only in the host's own defaults.
        hostDefaults.set(["cursor", "iterm"], forKey: "enabledToolIDs")
        hostDefaults.set("iterm", forKey: "terminalHost")
        let finder = reader()
        XCTAssertNil(finder.enabledToolIDs)
        XCTAssertTrue(writer().writeSnapshot())
        XCTAssertEqual(finder.enabledToolIDs, ["cursor", "iterm"])
        XCTAssertEqual(finder.terminalHost, .iterm)
    }

    func testReaderCannotChangeSettings() throws {
        writer().enabledToolIDs = ["zed"]
        let finder = reader()
        finder.enabledToolIDs = ["other"]
        XCTAssertEqual(finder.enabledToolIDs, ["zed"])
    }

    func testGroupFromABuildWithoutTeamIDIsIgnored() throws {
        for group in [".io.example", "$(DEVELOPMENT_TEAM).io.example", ""] {
            XCTAssertNil(writer(group: group).appGroupID, group)
        }
        writer(group: ".io.example").enabledToolIDs = ["zed"]
        XCTAssertEqual(reader(group: ".io.example").enabledToolIDs, ["zed"])
    }

    func testSnapshotPathIsTheExtensionsApplicationScriptsFolder() throws {
        let url = try XCTUnwrap(SharedSettings.snapshotURL(forExtensionID: "io.github.openinagent.FinderExtension"))
        XCTAssertTrue(url.path.hasSuffix("/Library/Application Scripts/io.github.openinagent.FinderExtension/settings.plist"), url.path)
        XCTAssertNil(SharedSettings.snapshotURL(forExtensionID: "$(BUNDLE_ID_PREFIX).FinderExtension"))
        XCTAssertNil(SharedSettings.snapshotURL(forExtensionID: "a/b"))
    }
}
