OpenInAgent adds "Open in <tool>" to the Finder: 82 built-in tools, each opened on the folder you are looking at.

**What's in it**
- 22 AI coding agents that start in a new Terminal or iTerm2 window in the folder, among them Claude Code, Codex CLI, Gemini CLI, GitHub Copilot CLI, Cursor CLI and Grok Build CLI. Agents that aren't installed are hidden.
- AI desktop apps that open the folder itself: Claude (new Claude Code session, after you confirm the folder), Codex (new chat), OpenCode Desktop (after you confirm), Goose and Nimbalyst.
- AI editors (Cursor, Windsurf, Zed, Antigravity IDE, Kiro, Void, Delta), editors (VS Code, Sublime Text, Emacs, MacVim, Lapce, Pulsar, CodeEdit and more), IDEs (Xcode, the JetBrains family, Eclipse and more), 11 terminals and 8 Git clients.
- Every tool's app id, command and way of opening a folder was checked against the app's own docs, source or install package. The full list is in [DESIGN.md](https://github.com/OpenInAgent/OpenInAgent/blob/main/DESIGN.md#4-supported-tools-built-in-catalog).

**Install:** download the `.pkg` below, open it, then open OpenInAgent from /Applications once and turn on its Finder extension. The [README](https://github.com/OpenInAgent/OpenInAgent#readme) has the steps.

**If this is a pre-release, the package is an unsigned test build:**
- macOS blocks the installer at first. On macOS 15 and later, open it, click Done, then go to System Settings > Privacy & Security and click Open Anyway. On macOS 13 and 14, Control-click the package and choose Open.
- Choices made in the app don't reach the Finder menu yet. The Finder menu uses the built-in defaults.

It builds and passes its unit tests on GitHub's macOS runners. A handful of tools have been tried on a real Mac; most of the desktop apps added in this release haven't yet. Please report problems in [Issues](https://github.com/OpenInAgent/OpenInAgent/issues).

The `.sha256` file next to the package holds its SHA-256 checksum.
