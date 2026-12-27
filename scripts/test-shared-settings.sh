#!/bin/bash
#
# test-shared-settings.sh — run on a Mac (CI runs it after packaging).
#
# Installs the built package, starts the real OpenInAgent app, and checks that
# what the app saved can be read by a sandboxed process that has the Finder
# extension's bundle id and the extension's own entitlements, copied from the
# packaged .appex. That reader is built from the same SharedSettings.swift.
#
# It also stands in for an existing 0.1.0 user: choices are put in the host
# app's own preferences first (where 0.1.0 kept them) and must reach the reader.
#
# What this can't show: Finder itself loading the extension and drawing the
# menu. That needs a real Mac with the extension turned on.
#
# Usage: scripts/test-shared-settings.sh <path to .pkg>

set -euo pipefail

PKG="${1:?usage: $0 <path to .pkg>}"
APP="/Applications/OpenInAgent.app"
work="$(mktemp -d)"
trap 'pkill -x OpenInAgent 2>/dev/null || true' EXIT

step() { printf '\n== %s\n' "$*"; }
fail() { echo "FAIL: $*" >&2; exit 1; }

step "Install the package"
sudo installer -pkg "$PKG" -target / >/dev/null
[[ -d "$APP" ]] || fail "$APP not installed"
EXT="$APP/Contents/PlugIns/OpenInAgentFinderExtension.appex"
HOST_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")"
EXT_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$EXT/Contents/Info.plist")"
GROUP="$(/usr/libexec/PlistBuddy -c 'Print :OpenInAgentAppGroup' "$EXT/Contents/Info.plist" 2>/dev/null || true)"
SNAP="$HOME/Library/Application Scripts/$EXT_ID/settings.plist"
echo "host $HOST_ID, extension $EXT_ID, App Group in this build: '${GROUP}'"
codesign -dv "$APP" 2>&1 | grep -E '^(Signature|TeamIdentifier)=' || true

step "Build a reader with the extension's identity and entitlements"
cat > "$work/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$EXT_ID</string>
<key>CFBundleName</key><string>settings-probe</string>
</dict></plist>
PLIST
xcrun swiftc -O -o "$work/probe" \
  scripts/settings-probe/main.swift \
  Shared/Sources/SharedSettings.swift Shared/Sources/Tool.swift Shared/Sources/LaunchPlan.swift \
  -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker "$work/Info.plist"
codesign -d --entitlements - --xml "$EXT" > "$work/extension.entitlements"
plutil -p "$work/extension.entitlements"
grep -q 'com.apple.security.app-sandbox' "$work/extension.entitlements" || fail "packaged extension isn't sandboxed"
codesign -f -s - -i "$EXT_ID" --entitlements "$work/extension.entitlements" "$work/probe"
"$work/probe" sandbox-check || fail "the reader isn't sandboxed, so this test would prove nothing"

step "Stand in for a 0.1.0 user: choices only in the host app's own preferences"
pkill -x OpenInAgent 2>/dev/null || true
rm -f "$SNAP"
defaults delete "$HOST_ID" 2>/dev/null || true
defaults write "$HOST_ID" enabledToolIDs -array terminal xcode
defaults write "$HOST_ID" terminalHost iterm
before="$("$work/probe" read "$EXT_ID")"
echo "$before"
echo "$before" | grep -q '"enabledToolIDs" : null' || fail "reader saw settings before the app ran"
echo "$before" | grep -q '"hostDomainEnabledToolIDs" : null' || fail "sandboxed reader could read the host's preferences directly"
echo "OK: as in 0.1.0, the sandboxed reader can't see the host app's own preferences."

step "Start the installed app once"
open -g "$APP"
for _ in $(seq 1 60); do [[ -f "$SNAP" ]] && break; sleep 1; done
[[ -f "$SNAP" ]] || fail "the app didn't write $SNAP"
sleep 5   # let the app's tool scan finish and rewrite the snapshot
ls -l "$HOME/Library/Application Scripts/$EXT_ID/"
plutil -p "$SNAP"

step "Read it back as the sandboxed extension"
after="$("$work/probe" read "$EXT_ID")"
echo "$after"
python3 - "$after" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
assert d["enabledToolIDs"] == ["terminal", "xcode"], d["enabledToolIDs"]
assert d["terminalHost"] == "iterm", d["terminalHost"]
assert d["commandScanKeys"], "no command scan"
assert d["resolvedAppPathKeys"], "no app scan"
assert "/Library/Containers/" in d["home"], "reader isn't in a sandbox container"
print("OK: the sandboxed reader sees the choices the app kept and its tool scan.")
PY

step "A later change reaches the reader on the next start of the app"
pkill -x OpenInAgent 2>/dev/null || true
sleep 1
defaults write "$HOST_ID" enabledToolIDs -array xcode terminal claude-code
open -g "$APP"
for _ in $(seq 1 30); do
  "$work/probe" read "$EXT_ID" | grep -q '"claude-code"' && break; sleep 1
done
"$work/probe" read "$EXT_ID" | tee "$work/last.json"
grep -q '"claude-code"' "$work/last.json" || fail "change didn't reach the reader"
echo "OK"

step "Extension registration (informational)"
pluginkit -m -v -i "$EXT_ID" || echo "pluginkit doesn't list it yet (normal until the app is opened in a user session)"
echo
echo "PASS"
