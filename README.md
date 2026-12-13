# OpenInAgent

Open the current Finder folder in your coding tools: AI editors (Cursor, Windsurf, Zed, Antigravity, Kiro), AI agents in the terminal (Claude Code, Codex CLI, Gemini CLI, GitHub Copilot CLI, Cursor CLI, Amp and 9 more), editors and IDEs (VS Code, Xcode, JetBrains), terminals and Git clients.

Three ways to use it:

- **Right-click** a folder, a file or the window background: "Open in <tool>".
- **Toolbar dropdown** from the Finder extension (two clicks).
- **One-click toolbar button** "Open in Agent" (cdto style): click opens your default tool, ⌥-click shows a menu. Works even without the extension.

> Status: untested skeleton. It was written without a Mac, so the first build will likely need small fixes. See DESIGN.md, section 8.

## Requirements

- macOS 13 or later, Xcode 15 or later
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`
- An Apple Team ID for signing. A free personal team works for your own Mac. Find it in Xcode > Settings > Accounts, or at developer.apple.com > Membership.

## Build

1. Open `project.yml` and set `DEVELOPMENT_TEAM` to your Team ID. Change `BUNDLE_ID_PREFIX` from `io.github.openinagent` to your own if you plan to share builds.
2. Generate the project and build:

   ```
   xcodegen generate
   open OpenInAgent.xcodeproj
   ```

   In Xcode pick the **OpenInAgent** scheme and press ⌘R.

   Or from the command line:

   ```
   DEVELOPMENT_TEAM=ABCDE12345 ./scripts/build.sh --install
   ```

   This builds a Release copy, puts it in `/Applications/OpenInAgent.app` and launches it.

## Install and turn on

1. **Put the app in /Applications** and open it once. On launch it installs its helper script into `~/Library/Application Scripts/<prefix>.FinderExtension/` and scans for installed tools.
2. **Turn on the Finder extension.** Click "Turn On…" in the app, or:
   - macOS 15.2 and later (including macOS 26): System Settings > General > Login Items & Extensions, find OpenInAgent under Extensions and switch on its Finder extension.
   - macOS 15.0–15.1, where that setting is missing:

     ```
     pluginkit -m -p com.apple.FinderSync -v | grep -i openinagent
     pluginkit -e use -i io.github.openinagent.FinderExtension
     ```

     (use your own bundle prefix).
   - macOS 13–14: System Settings > Privacy & Security > Extensions > Added Extensions, tick OpenInAgent.
3. **Restart Finder** if the menu does not show: the app's "Restart Finder" button, or `killall Finder`.
4. **Pick your tools** in the app: switch tools on, reorder them with the arrows, choose the toolbar button's default tool and whether AI agents run in Terminal or iTerm2.
5. **Optional toolbar buttons**:
   - Extension dropdown: Finder > View > Customize Toolbar…, drag "OpenInAgent" into the toolbar.
   - One-click button: in the app click "Get the One-Click Toolbar Button". It copies "Open in Agent.app" to `~/Applications` and shows it; hold ⌘ and drag it into the Finder toolbar.
6. **Approve the macOS prompts** the first time: "Open in Agent" wants to control Finder (toolbar button), and OpenInAgent wants to control Terminal or iTerm2 (AI agents). You can change these later in System Settings > Privacy & Security > Automation.

## Adding tools

- In the app: "Add App…" for any .app, "Add Terminal Command…" for things like `claude --continue`.
- In the source: add an entry to `Shared/Resources/tools.json`. Format is in DESIGN.md, section 5.

## Troubleshooting

- **Menu items missing**: check the extension is on (step 2), then restart Finder. `pluginkit -m -p com.apple.FinderSync -v` should list `+` next to OpenInAgent.
- **Clicking does nothing**: open the app once so it reinstalls the helper script, then check Console.app for messages starting with "OpenInAgent:".
- **An app is not listed**: it may be installed somewhere unusual, or under a different bundle id. Add it with "Add App…".
- **An agent is missing from the Finder menu**: terminal agents (Claude Code, Codex CLI and others) are hidden when their command isn't installed. OpenInAgent looks for the program in your login shell's PATH and in common install folders. If you just installed it, open OpenInAgent and press **Check for Agents Again**. If it still shows "Not installed", run `command -v claude` (or `codex`) in a new terminal window: an alias or shell function isn't found, so add the agent with "Add Terminal Command…" using the program's full path.
- **"damaged" or blocked app** when sharing a build: sign with Developer ID and notarize, or the recipient runs `xattr -dr com.apple.quarantine /Applications/OpenInAgent.app`.

## Credits

Built on ideas from [OpenInTerminal](https://github.com/Ji4n1ng/OpenInTerminal) and [cdto](https://github.com/jbtule/cdto), both MIT. See THIRD_PARTY.md.
