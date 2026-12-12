#!/bin/bash
#
# openinagent-runner.sh
#
# Runs outside the Finder extension's sandbox. The OpenInAgent host app copies it
# to ~/Library/Application Scripts/<extension bundle id>/ and the extension
# starts it with NSUserUnixTask. The toolbar app runs its own bundled copy.
#
# Every argument arrives as its own argv entry. Never eval them, and never
# paste a path into shell or AppleScript source: paths reach AppleScript only
# as run-handler arguments and are quoted there with `quoted form of`.
#
# Usage:
#   openinagent-runner.sh open <args for /usr/bin/open...>
#   openinagent-runner.sh run-in-terminal <terminal|iterm> <folder> <command>
#
# <command> comes from the tool catalog or the user's own settings
# (e.g. "claude", "codex"), never from a file name.

set -euo pipefail

mode="${1:-}"
if [[ $# -gt 0 ]]; then shift; fi

case "$mode" in
  open)
    exec /usr/bin/open "$@"
    ;;

  run-in-terminal)
    if [[ $# -ne 3 ]]; then
      echo "usage: $0 run-in-terminal <terminal|iterm> <folder> <command>" >&2
      exit 64
    fi
    host="$1"; folder="$2"; command="$3"
    # A selected file means its folder (the sandboxed caller may not be able to tell).
    if [[ -f "$folder" ]]; then folder="$(dirname -- "$folder")"; fi
    # Absolute paths only, so neither value can be read as an osascript option.
    if [[ "$folder" != /* || ! -d "$folder" ]]; then
      echo "not an absolute folder path: $folder" >&2
      exit 66
    fi
    if [[ -z "$command" || "$command" == -* ]]; then
      echo "bad command" >&2
      exit 64
    fi

    case "$host" in
      terminal)
        exec /usr/bin/osascript \
          -e 'on run argv' \
          -e '  set theFolder to item 1 of argv' \
          -e '  set theCommand to item 2 of argv' \
          -e '  set theScript to "cd " & quoted form of theFolder & " && " & theCommand' \
          -e '  set wasRunning to application "Terminal" is running' \
          -e '  tell application "Terminal"' \
          -e '    activate' \
          -e '    if wasRunning then' \
          -e '      do script theScript' \
          -e '    else' \
          -e '      -- Launching Terminal opens a default window; reuse it instead of adding a second one.' \
          -e '      try' \
          -e '        do script theScript in window 1' \
          -e '      on error' \
          -e '        do script theScript' \
          -e '      end try' \
          -e '    end if' \
          -e '  end tell' \
          -e 'end run' \
          "$folder" "$command"
        ;;
      iterm)
        exec /usr/bin/osascript \
          -e 'on run argv' \
          -e '  set theFolder to item 1 of argv' \
          -e '  set theCommand to item 2 of argv' \
          -e '  tell application "iTerm"' \
          -e '    activate' \
          -e '    set newWindow to (create window with default profile)' \
          -e '    tell current session of newWindow' \
          -e '      write text "cd " & quoted form of theFolder & " && " & theCommand' \
          -e '    end tell' \
          -e '  end tell' \
          -e 'end run' \
          "$folder" "$command"
        ;;
      *)
        echo "unknown terminal: $host" >&2
        exit 64
        ;;
    esac
    ;;

  *)
    echo "usage: $0 open <args...> | run-in-terminal <terminal|iterm> <folder> <command>" >&2
    exit 64
    ;;
esac
