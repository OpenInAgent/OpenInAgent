#!/bin/bash
# Builds OpenInAgent.app (with the Finder extension and the toolbar app inside).
#
#   DEVELOPMENT_TEAM=ABCDE12345 ./scripts/build.sh            # Release build
#   DEVELOPMENT_TEAM=ABCDE12345 ./scripts/build.sh --install  # and copy to /Applications
#
set -euo pipefail
cd "$(dirname "$0")/.."

: "${DEVELOPMENT_TEAM:?Set DEVELOPMENT_TEAM to your Apple Team ID (Xcode > Settings > Accounts)}"
command -v xcodegen >/dev/null || { echo "XcodeGen is missing: brew install xcodegen" >&2; exit 1; }

xcodegen generate

xcodebuild \
  -project OpenInAgent.xcodeproj \
  -scheme OpenInAgent \
  -configuration Release \
  -derivedDataPath build \
  -allowProvisioningUpdates \
  DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" \
  build

APP="build/Build/Products/Release/OpenInAgent.app"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf /Applications/OpenInAgent.app
  cp -R "$APP" /Applications/
  echo "Copied to /Applications/OpenInAgent.app"
  open /Applications/OpenInAgent.app
  # Show the extension so you can check it registered:
  pluginkit -m -p com.apple.FinderSync -v | grep -i openinagent || true
fi
