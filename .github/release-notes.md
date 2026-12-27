OpenInAgent 0.1.1 fixes the Finder menu ignoring the choices you make in the app.

**What changed**
- The tools you turn on, their order, the terminal for agents and the submenu setting now reach the Finder menu and the one-click toolbar button, also in this unsigned build. Before, Finder always showed the built-in defaults.
- Choices you made in 0.1.0 carry over: open OpenInAgent once after updating.
- Terminal agents that aren't installed are now hidden in the Finder menu too, and apps installed in ~/Applications are found there, because Finder now sees the app's last check.

Everything from 0.1.0 is still here: 82 built-in tools, among them 22 terminal coding agents and AI desktop apps (Claude, Codex, OpenCode, Goose, Nimbalyst) that open the folder itself. The full list is in [DESIGN.md](https://github.com/OpenInAgent/OpenInAgent/blob/main/DESIGN.md#4-supported-tools-built-in-catalog).

**Install:** download the `.pkg` below, open it, then open OpenInAgent from /Applications once and turn on its Finder extension. The [README](https://github.com/OpenInAgent/OpenInAgent#readme) has the steps.

**If this is a pre-release, the package is an unsigned test build:** macOS blocks the installer at first. On macOS 15 and later, open it, click Done, then go to System Settings > Privacy & Security and click Open Anyway. On macOS 13 and 14, Control-click the package and choose Open.

It builds and passes its tests on GitHub's macOS runners, including a check that installs the package and reads the app's settings back as the sandboxed Finder extension would. Finder itself drawing the menu has only been tried on real Macs for a few tools. Please report problems in [Issues](https://github.com/OpenInAgent/OpenInAgent/issues).

The `.sha256` file next to the package holds its SHA-256 checksum.
