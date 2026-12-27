# OpenInAgent

Open the current Finder folder in your coding tools: AI editors (Cursor, Windsurf, Zed, Antigravity IDE, Kiro, Void, Delta), AI agents in the terminal (Claude Code, Codex CLI, Gemini CLI, GitHub Copilot CLI, Cursor CLI, Grok Build CLI and 16 more), AI desktop apps (Claude, Codex, OpenCode, Goose, Nimbalyst), editors and IDEs (VS Code, Xcode, JetBrains, Eclipse, Vim, Emacs and more), 11 terminals and 8 Git clients. The full list is in [DESIGN.md](DESIGN.md#4-supported-tools-built-in-catalog).

Three ways to use it:

- **Right-click** a folder, a file or the window background: "Open in <tool>".
- **Toolbar dropdown** from the Finder extension (two clicks).
- **One-click toolbar button** "Open in Agent" (cdto style): click opens your default tool, ⌥-click shows a menu. Works even without the extension.

> Status: early. Version 0.1.0, a pre-release test build, came out on 2026-12-27. It builds and its unit tests pass on GitHub's macOS runners (Xcode 16.4, macOS 15). A few of its tools have been tried on a real Mac (DESIGN.md, section 4), most not yet.

## Install the package

Download [`OpenInAgent-0.1.0.pkg`](https://github.com/OpenInAgent/OpenInAgent/releases/download/v0.1.0/OpenInAgent-0.1.0.pkg) from the [0.1.0 release](https://github.com/OpenInAgent/OpenInAgent/releases/tag/v0.1.0) (its `.sha256` file holds the checksum), open it and follow the installer. It puts `OpenInAgent.app` in /Applications. Then open the app once and follow "Install and turn on" below.

0.1.0 is ad-hoc signed, like every build so far, so it is a test build:

- **macOS blocks the installer** because it isn't from an identified developer. On macOS 15 and later, open it, click Done, then go to System Settings > Privacy & Security and click **Open Anyway** next to the package. On macOS 13 and 14, Control-click the package and choose Open. Only do this for a package you downloaded from this repository.
- **Your choices in the app don't reach the Finder menu.** Sharing settings with the Finder extension needs an Apple Team ID (the App Group), which an ad-hoc build doesn't have. The Finder menu then shows the built-in defaults: the default apps you have installed, plus Claude Code and Codex CLI even if they aren't installed. The one-click toolbar button and the app itself work normally.

A package signed with a Developer ID and notarized has neither problem. See "Release builds on GitHub" below.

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

### Build an installer package

```
./scripts/package.sh
```

This makes `dist/OpenInAgent-<version>.pkg`, ad-hoc signed. To sign it, set `DEVELOPMENT_TEAM`, `APP_SIGN_IDENTITY` ("Developer ID Application: …") and `INSTALLER_SIGN_IDENTITY` ("Developer ID Installer: …"); add `NOTARY_KEY_PATH`, `NOTARY_KEY_ID` and `NOTARY_ISSUER_ID` (an App Store Connect API key) to notarize it too. The variables are listed at the top of the script.

### Release builds on GitHub

`.github/workflows/build.yml` runs on every push and pull request: it runs the unit tests and builds the package on a macOS runner, and keeps the package as a download on the run's page (Actions > Build > the run > Artifacts). To release, run it by hand: Actions > Build > Run workflow, tick **Publish release**. It builds the package and publishes release v<version> with it (marked as a pre-release while builds are unsigned). Tick "Make a draft release" instead to look it over first, or push a tag such as `v0.1.0` for a draft. The release text is in `.github/release-notes.md`.

Without signing secrets the package is ad-hoc signed. To ship signed and notarized packages, add these repository secrets (Settings > Secrets and variables > Actions). They need a paid Apple Developer Program membership:

| Secret | What it is |
| --- | --- |
| `APPLE_TEAM_ID` | Your 10-character Team ID |
| `MACOS_DEVELOPER_ID_APP_P12` | A "Developer ID Application" certificate with its private key, exported as .p12, then base64 (`base64 -i cert.p12 \| pbcopy`) |
| `MACOS_DEVELOPER_ID_INSTALLER_P12` | The same for a "Developer ID Installer" certificate |
| `MACOS_P12_PASSWORD` | The password you gave the .p12 files |
| `NOTARY_API_KEY_P8` | An App Store Connect API key (.p8), base64 |
| `NOTARY_API_KEY_ID`, `NOTARY_API_ISSUER_ID` | That key's Key ID and Issuer ID |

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
