# OpenInAgent design

OpenInAgent adds "Open in <tool>" to Finder so the folder you are looking at opens in a coding tool: an AI editor (Cursor, Windsurf, Zed, Antigravity IDE, Kiro and others), an AI agent in the terminal (Claude Code, Codex CLI, Gemini CLI, Copilot CLI, Cursor CLI, Grok Build CLI and others), a classic editor or IDE (VS Code, Xcode, JetBrains), a terminal, or a Git client.

Status: skeleton written on Linux on 2026-12-12 and reviewed the same day (section 8). **It has not been compiled or run.** Expect a round of small fixes in Xcode on first build.

## 1. What "ADE" covers here

"ADE" was read two ways, and both are covered:

- **Development environments**: editors and IDEs, including AI editors.
- **Agentic development environments**: AI coding agents. GUI ones open like any editor; terminal ones (`claude`, `codex`, `gemini`, `opencode`, `aider`) open a new Terminal or iTerm2 window in the folder and start the agent there.

If you meant only one of these, it is a one-line change per tool in `Shared/Resources/tools.json` (`defaultEnabled`), or remove the entries.

## 2. What the two reference projects teach

### OpenInTerminal (github.com/Ji4n1ng/OpenInTerminal, MIT)

- **Finder Sync extension** (`FIFinderSync`) provides the right-click menu on items and on the window background, plus a toolbar button with a dropdown (`toolbarItemName/Image`, `menu(for: .toolbarItemMenu)`).
- The extension **must be sandboxed**, so it cannot run `open` itself. It calls `NSUserAppleScriptTask` on a script in `~/Library/Application Scripts/<extension bundle id>/`. Scripts there run outside the sandbox, and only the user or a non-sandboxed app can put them there. The **host app is not sandboxed** and writes that script on launch.
- Settings are shared through an **App Group** (`UserDefaults(suiteName:)`) when the build has a Team ID, and always through a **snapshot file**, `settings.plist`, that the host writes next to the runner script in `~/Library/Application Scripts/<extension bundle id>/`. A sandboxed app "may read from, but not write to, this folder" (Apple's NSUserAppleScriptTask docs), so the extension can read it without a Team ID; ad-hoc builds rely on it. Extension entitlements: `app-sandbox`, `application-groups`, `automation.apple-events`, `files.user-selected.read-only`.
- Apps are launched with `open -a <App> <paths>`, with per-app argument templates for terminals that need them (WezTerm, kitty, Alacritty, GitKraken).
- Installed apps are found by scanning `/Applications`, `~/Applications` and the JetBrains Toolbox folder.
- Menu items are matched back by title, because Finder copies menu items and drops `representedObject`.
- **Security lesson**: version 2.3.9 fixed command/AppleScript injection through crafted folder names. Paths must never be pasted into shell or AppleScript source.
- **macOS 15+**: enabling Finder Sync extensions moved. 15.0 removed the UI (use `pluginkit`), later versions show it under Login Items & Extensions.
- "Lite" apps are tiny one-click apps for the Finder toolbar.

### cdto (github.com/jbtule/cdto, MIT)

- A ~100-line Objective-C app, **not sandboxed**, `LSUIElement` (no Dock icon). You ⌘-drag it into the Finder toolbar.
- Each click launches it. It asks Finder through **Scripting Bridge** for the selection, else the front window's folder; a selected file or package means its parent folder. It opens Terminal there and quits.
- Only entitlement: `com.apple.security.automation.apple-events`, plus `NSAppleEventsUsageDescription`. The user approves "control Finder" once.
- No extension to enable, so it keeps working when Finder extensions misbehave.

## 3. Architecture

```
OpenInAgent.app  (host, SwiftUI, not sandboxed)
├─ Settings window: pick tools, order, default tool, terminal for agents, custom tools
├─ On launch: scans installed tools → App Group and settings.plist; installs openinagent-runner.sh
├─ Contents/PlugIns/OpenInAgentFinderExtension.appex   (sandboxed Finder Sync)
│     right-click menu + toolbar dropdown → LaunchPlan → NSUserUnixTask(runner)
└─ Contents/Helpers/Open in Agent.app                  (cdto-style toolbar app)
      click → ask Finder for folder → LaunchPlan → bash runner (bundled copy)

~/Library/Application Scripts/<prefix>.FinderExtension/openinagent-runner.sh
      open <args…>                                   → /usr/bin/open
      run-in-terminal <terminal|iterm> <dir> <cmd>    → osascript (quoted form of)
```

Shared code (`Shared/Sources`) is compiled into all three targets:

| File | Role |
| --- | --- |
| `Tool.swift` | Catalog entry model (Foundation only) |
| `LaunchPlan.swift` | Selection + tool → runner arguments; placeholder expansion (Foundation only) |
| `ToolCatalog.swift` | Loads `tools.json`, merges custom tools, applies the user's order |
| `SharedSettings.swift` | Shared settings: App Group when there is one, plus the settings.plist snapshot |
| `AppLocator.swift` | Finds apps (bundle id, then name in known folders) and CLI programs |
| `Launcher.swift` | `UnixTaskLauncher` (extension) and `ProcessLauncher` (host/toolbar) |

### Why a shell runner instead of AppleScript

OpenInTerminal sends an Apple Event to an AppleScript handler that builds a shell command. OpenInAgent uses `NSUserUnixTask` with a bash script instead:

- Arguments arrive as a real argv array, so `open` gets each path untouched. No quoting layer at all for the common case.
- No "OpenInAgent wants to control Finder" prompt for plain app launches.
- Only the terminal-agent path uses AppleScript, and the folder reaches it as a run-handler argument quoted with `quoted form of`.

The runner was tested on Linux with stubbed `open`/`osascript`: a folder named `we ird $(touch pwned) 'q"` passed through as one argument and nothing ran.

### Launch flow (right-click)

1. Finder calls `menu(for:)`. The extension reads enabled tool ids from the App Group, or from settings.plist when the build has none, resolves each app (cached path from the host's scan, else Launch Services by bundle id), hides missing apps, and adds items tagged by index.
2. On click it takes `selectedItemURLs()` or `targetedURL()`.
3. `LaunchPlan` builds arguments. Apps that take files get every selected item; folder-only tools (terminals, Git clients, agents) get the folder, or the parent of a selected file or package (cdto's rule).
4. `UnixTaskLauncher` runs the runner. If the runner is missing, plain apps fall back to `NSWorkspace.open(_:withApplicationAt:)`.

## 4. Supported tools (built-in catalog)

On by default when installed: Cursor, Windsurf, Zed, Antigravity IDE, Kiro, Claude Code, Codex CLI, VS Code, Xcode, Terminal, iTerm2, Ghostty. Everything else can be switched on in Settings.

| Group | Tools | How it opens |
| --- | --- | --- |
| AI editors | Cursor `com.todesktop.230313mzl4w4u92` (now Grok Build.app), Windsurf `com.exafunction.windsurf` (now Devin.app), Zed `dev.zed.Zed`, Antigravity IDE `com.google.antigravity-ide`, Kiro `dev.kiro.desktop`, Void `com.voideditor.Void` | `open -a <app> <paths>` |
| | Delta `com.zed-industries.delta` | its bundled `Contents/MacOS/delta open .`, run in the folder (Delta CLI docs) |
| AI agents (terminal) | Claude Code `claude`, Codex CLI `codex`, Gemini CLI `gemini`, opencode `opencode`, Aider `aider`, GitHub Copilot CLI `copilot`, Cursor CLI `cursor-agent`, Amp `amp`, Kiro CLI `kiro-cli`, Droid `droid`, Goose `goose session`, Crush `crush`, Cline CLI `cline`, Mistral Vibe `vibe`, Grok Build CLI `grok`, Antigravity CLI `agy`, Junie `junie`, Devin CLI `devin`, Warp Agent CLI `warp`, Continue CLI `cn`, Auggie `auggie`, Kilo CLI `kilo` (commands checked against each project's own docs or Homebrew cask, 2026-12-13 and 2026-12-16) | new Terminal/iTerm2 window: `cd <dir> && <cmd>` |
| AI desktop apps (off) | Codex `com.openai.codex` (now ChatGPT.app) | `open -a <app> codex://new?path=<dir>` (documented link for a new chat in a folder) |
| | Claude `com.anthropic.claudefordesktop` | `open -a <app> claude://code/new?folder=<dir>` (documented; Claude asks to confirm the folder) |
| | OpenCode Desktop `ai.opencode.desktop` | `open -a <app> opencode://open-project?directory=<dir>` (from its source; asks to confirm) |
| | Goose `com.electron.goose`, Nimbalyst `com.nimbalyst.electron` | `open -a <app> <dir>` (both declare folders as documents and handle them in their source; Goose may drop the folder if it wasn't running) |
| Editors | VS Code, VS Code Insiders, VSCodium, Sublime Text, Nova, BBEdit, MacVim, Emacs, TextMate, CotEditor, VimR, CodeEdit `app.codeedit.CodeEdit`, Pulsar `dev.pulsar-edit.pulsar` | `open -a <app> <paths>` |
| | Lapce `io.lapce` | its bundled `Contents/MacOS/lapce <dir>` (Lapce ignores folders handed to it by `open`) |
| IDEs | Xcode `com.apple.dt.Xcode`, IntelliJ IDEA, PyCharm, WebStorm, GoLand, CLion, Rider, RustRover, PhpStorm, RubyMine, DataGrip, Android Studio, Positron | `open -a <app> <paths>` |
| | Eclipse (`org.eclipse.platform.ide`, `org.eclipse.sdk.ide`, `epp.package.*`) | `open -a <app> <dir>`, which imports the folder as a project (Eclipse 4.12 notes) |
| Terminals | Terminal, iTerm2, Ghostty, cmux, Kaku | `open -a <app> <dir>` |
| | Warp | `open -a <app> warp://action/new_window?path=<dir>` (Warp's documented URI) |
| | WezTerm, kitty, Alacritty, Tabby (`open`), Rio (`--working-dir`), Neovide (`--chdir`, listed under editors) | `open -na <app> --args …` (templates from OpenInTerminal and each app's own CLI docs or source) |
| Git | GitHub Desktop, Fork, Tower, Sourcetree, GitKraken | `open -a <app> <dir>` (GitKraken: `--path`) |
| | GitButler `com.gitbutler.app` | `open -a <app> but://open?path=<dir>` (from its source; adds the folder if new) |
| | Sublime Merge `com.sublimemerge`, SmartGit `com.syntevo.smartgit` | bundled `Contents/SharedSupport/bin/smerge <dir>` and `Contents/MacOS/SmartGit --open <dir>` (each app's command-line docs) |

Bundle ids for Windsurf, Antigravity, Kiro, Codex and Claude were checked against Fleet's software catalog on 2026-12-12; the tools added on 2026-12-16 were checked against their Homebrew casks.

Reviewed 2026-12-16: every bundle id was matched against the app's Homebrew cask, its own source or an Apple crash report (Xcode); every command against its npm, PyPI or Homebrew package or its source (Goose); and every folder-opening method against the app's own docs, its source or OpenInTerminal. `<dir>` in a URL is percent-encoded (`{dirQuery}`).

Checked again 2026-12-21: all 76 entries were compared with the current Homebrew cask and formula data, and the tools installed on the test Mac (Cursor, Codex, Xcode, Terminal, Claude Code, Codex CLI, opencode, Cursor CLI, Grok Build CLI, Antigravity CLI) were opened through the runner script on a folder with a space and `&` in its name. One entry was wrong: Antigravity 2 (`Antigravity.app`, `com.google.antigravity`) only comes to the front when handed a folder, so the Antigravity entry now matches the IDE (`Antigravity IDE.app`) alone. Added: the IntelliJ IDEA OSS and PyCharm OSS app names, and `~/.opencode/bin` in the agent search folders.

Removed 2026-12-21 at the owner's request: the tools from China-based companies (Trae, Trae CN, Qoder, CodeBuddy, Qwen Code, Kimi Code CLI), leaving 70 built-in tools. They can still be added as custom tools.

Added 2026-12-25 ("full support for apps"): every left-out app was checked again for a way to open a given folder from outside the app: declared document types and URL schemes, source code, documented links and bundled command-line tools. Added: Claude, OpenCode Desktop, Goose and Nimbalyst (AI desktop apps), Delta, CodeEdit, Lapce, Pulsar, Eclipse, GitButler, Sublime Merge and SmartGit. Apps that only open a folder through a tool inside their bundle use the new `helper` route (below).

Left out on purpose: discontinued tools (Fleet, DataSpell, Writerside, Hyper, Contour); OpenHands CLI (no longer maintained); apps with no way to open a given folder from outside the app, so OpenInAgent could only bring them to the front: the Amp, Cline, Factory and Mistral Vibe desktop apps, Antigravity 2 (its `antigravity://open` link takes only a prompt), JetBrains Air, RStudio (only `.Rproj` files open a project), Wave, the GitHub Copilot app (its links take only `OWNER/REPO`), Sculptor, T3 Code, Emdash and Augment Intent; Conductor (its link only selects a repo already added in the app); Gitfox (its bundled tool works only after it is turned on in Gitfox's settings, not confirmed). Any of them can still be added as a custom tool in Settings.

## 5. Making the list configurable

- **Catalog**: `Shared/Resources/tools.json`. Each entry has `id`, `name`, `kind` (`app` or `cli`), `category`, `bundleIDs`, `appNames`, optional `openArgs` template (`{app}`, `{dir}`, `{dirQuery}` for a percent-encoded folder in a URL, `{paths}`), optional `helper` (a command-line tool inside the app bundle, as a relative path) with `helperArgs` (default `{dir}`), `command` for CLI tools, `acceptsFiles`, `defaultEnabled`, `note`. Adding a tool is a JSON edit.
- **Helper route**: for a tool with `helper`, `LaunchPlan` returns `run-helper <app> <helper> <folder> <args…>`. The runner checks that the app is an absolute `.app` folder, that the helper path is relative with no `.`, `..` or empty parts, and that it resolves inside the bundle to an executable file, then starts it detached with the folder as its working directory.
- **User settings** (App Group and settings.plist): enabled tools in menu order, default tool for the toolbar button, terminal for agents (Terminal or iTerm2), submenu on/off.
- **Custom tools**: "Add App…" (any .app) and "Add Terminal Command…" (e.g. `claude --continue`). A custom tool with a built-in id overrides it, so a user can fix a bundle id without rebuilding.

### Which tools show in the menus

The Finder menu, the extension's toolbar menu and the toolbar app's ⌥-click menu only list enabled tools that are installed.

- **Apps**: the host app's scan finds each app by bundle id, then by name in the usual folders, and saves the paths (`resolvedAppPaths`). The extension falls back to a bundle-id lookup.
- **Terminal agents** (added 2026-12-12): the host app checks each `.cli` tool's program and saves the result as `commandScan` (tool id → full path, or `""` when not found). Both menus hide an agent whose entry is `""`. Code: `Shared/Sources/CommandLocator.swift`.
  - Where it looks: the user's login shell PATH first, then common folders (Homebrew, `~/.local/bin`, `~/.claude/local`, `~/.opencode/bin`, npm-global, bun, volta, deno, cargo, go, pnpm, yarn, mise and asdf shims, nix). A GUI app only gets launchd's short PATH, so the shell is the only reliable source for nvm, fnm and similar.
  - How it reads the PATH: it starts the shell from the user database (`pw_shell`) as `-i -l -c` (interactive too, because nvm and mise usually live in `.zshrc`) with no input and `TERM=dumb`, and asks it to print `$PATH` between markers so greetings and prompt themes don't confuse it. After 4 seconds it gives up and tries `-l -c`. If both fail it uses the common folders alone.
  - The program is taken from the command's first word, skipping `NAME=value` settings and `env` (`DEBUG=1 claude` → `claude`). A path such as `~/bin/agent` is checked as is.
  - When: on launch and every time the settings window comes forward. The file checks are cheap and run every time; the shell PATH is reread when it is more than a minute old, or right away with **Check for Agents Again**. The result is saved only after the shell PATH read has finished, so an agent that only the shell PATH finds is never hidden by an early, partial check. On the first launch, the default-on agents are picked after that read, too.
  - Fallbacks: `commandScan` missing (the host app has never run) shows every enabled agent, and so does a tool added since the last check, so the menu is never empty by mistake.
  - Why the host app does it: the extension is sandboxed and can neither start a shell nor see most of the user's folders. The host app is not sandboxed (section 6), so no temporary exception is needed. The toolbar app could check for itself, but starting a login shell on every click would be slow, so it reads the same saved result.
  - Limits: shell aliases and functions are not found (only programs on disk). An agent installed while OpenInAgent has not been opened since stays hidden until the app is opened again. The settings window shows such an agent as "Not installed" with the program it looked for.

## 6. Sandbox, entitlements and permissions

| Target | Sandbox | Entitlements | Prompts the user sees |
| --- | --- | --- | --- |
| Host `OpenInAgent.app` | No | App Group | none |
| Extension | Yes (required) | sandbox, App Group, apple-events, user-selected read-only | Automation for Terminal/iTerm2 the first time an agent runs |
| Toolbar `Open in Agent.app` | No | App Group, apple-events | Automation for Finder on first click; Terminal/iTerm2 for agents |

- App Group id is `<TeamID>.<bundle prefix>`, built from `DEVELOPMENT_TEAM`. Team-prefixed groups need no provisioning profile on macOS and avoid the macOS 15 container-access prompt.
- Hardened runtime is on for all targets, which is why the apple-events entitlement is needed for Automation.
- The extension must be turned on by the user (see README). The host shows its state with `FIFinderSyncController.isExtensionEnabled` and opens the settings pane with `showExtensionManagementInterface()`.
- Because the host is not sandboxed, distribute it with **Developer ID + notarization**, not the Mac App Store. An App Store version would need a different launch path (for example the user granting the scripts folder via an open panel).

## 7. Security notes

- Paths are never interpolated into shell or AppleScript source; see section 3.
- `command` strings for CLI tools come only from the bundled catalog or the user's own settings. Anything that can write the App Group or the extension's Application Scripts folder could change them. Only the user's own processes can write that folder, and they could already replace the runner script there, so settings.plist adds no new way in.
- The runner rejects relative folders and commands that start with `-`.
- The agent check never passes a tool's command to a shell: the shell only prints `$PATH`, and each program is a plain file check. Relative PATH entries (`.`, `bin`) are ignored so the result can't depend on the current folder.

## 8. Review on 2026-12-12 (still not compiled)

Fixed in place:

- **Toolbar app location**: it was copied into `Contents/Resources`. Code there is sealed as data, which breaks notarization of nested apps, so it now goes to `Contents/Helpers` (XcodeGen `copy: destination: wrapper`, `subpath: Contents/Helpers`), and the host looks for it there.
- **Missing JetBrains Toolbox apps in the menu**: the extension re-checked the host's cached app paths with `fileExists`, which the sandbox denies for `~/Applications`. It now trusts the host's scan (refreshed every time the host is opened).
- **Helper lookup in the sandbox**: `url(for: .applicationScriptsDirectory, create: true)` asks to create a folder that is read-only from inside the sandbox; now `create: false`.
- **File vs folder detection**: `LaunchPlan.folder(for:)` also uses `fileExists(isDirectory:)` like OpenInTerminal, and the runner turns a file into its folder for terminal agents as a second line of defence.
- **Two Terminal windows**: when Terminal was not running, `do script` opened a second window next to the default one. The runner now reuses window 1 in that case.
- **Reordering**: replaced a `List` with `.onMove` nested inside a grouped `Form` (scrolls on its own, drag unreliable on macOS) with up/down buttons.
- **Tool decoding**: no longer reads `self.kind` before every stored property is set.
- **Toolbar menu modifier**: ⇧-click now works as well as ⌥-click, in case Finder swallows one of them.
- **Tests**: added `OpenInAgentTests` for argument building, placeholder expansion, folder rules and decoding.

Risks to check on the first real run:

- Automation prompts: when the extension starts an agent, macOS decides which process asks to control Terminal/iTerm2. If no prompt appears and nothing opens, check Privacy & Security > Automation.
- Settings sharing: the extension reads the App Group when the build has a Team ID, otherwise `~/Library/Application Scripts/<extension id>/settings.plist`. If Finder shows the built-in defaults, check that file exists and open the app once to rewrite it.
- Finder Sync extensions are slow to pick up rebuilds; `killall Finder` after each install.

### First compile (2026-12-13)

The first build ran on GitHub Actions (`macos-15`, Xcode 16.4): no compile errors or Swift warnings, and all 19 unit tests passed. `scripts/package.sh` builds the installer package; Release builds turn off `CODE_SIGN_INJECT_BASE_ENTITLEMENTS` so the debug-only `get-task-allow` entitlement, which notarization rejects, stays out. Ad-hoc builds have no Team ID, so their App Group id starts with "." and SharedSettings ignores it: the extension then runs on built-in defaults. Not yet run on a real Mac.

## 9. Known gaps and next steps

- Ghostty, Warp, WezTerm and the other terminals open a window in the folder, but agents only run in Terminal or iTerm2.
- The host app has an icon (`App/Assets.xcassets`, drawn in `scripts/AppIcon.svg`); menus use SF Symbols and each tool's own app icon. The toolbar app has no icon yet and shows a generic one in the Finder toolbar until it gets one.
- No localization, keyboard shortcuts or login item.
- Decide the license for this project; THIRD_PARTY.md carries the MIT notices for the two references.
