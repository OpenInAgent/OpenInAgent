#!/bin/bash
# Builds OpenInAgent.app (Release) and wraps it in an installer package that
# puts the app in /Applications. Used by .github/workflows/build.yml and can be
# run on any Mac with Xcode and XcodeGen.
#
#   ./scripts/package.sh                      # ad-hoc signed, for testing
#
# Signed and notarized (all optional; without them the build is ad-hoc signed):
#   DEVELOPMENT_TEAM          10-character Apple Team ID
#   APP_SIGN_IDENTITY         "Developer ID Application: Name (TEAMID)"
#   INSTALLER_SIGN_IDENTITY   "Developer ID Installer: Name (TEAMID)"
#   KEYCHAIN                  keychain holding those identities
#   NOTARY_KEY_PATH, NOTARY_KEY_ID, NOTARY_ISSUER_ID
#                             App Store Connect API key used by notarytool
# Other settings:
#   VERSION        defaults to MARKETING_VERSION in project.yml
#   BUILD_NUMBER   defaults to 1
#   OUT            output folder, defaults to dist
#
set -euo pipefail
cd "$(dirname "$0")/.."

command -v xcodegen >/dev/null || { echo "XcodeGen is missing: brew install xcodegen" >&2; exit 1; }

VERSION="${VERSION:-$(awk -F'"' '/MARKETING_VERSION:/ { print $2; exit }' project.yml)}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
OUT="${OUT:-dist}"
PREFIX="$(awk '/BUNDLE_ID_PREFIX:/ { print $2; exit }' project.yml)"
APP_NAME="OpenInAgent.app"

xcodegen generate

args=(
  -project OpenInAgent.xcodeproj
  -scheme OpenInAgent
  -configuration Release
  -derivedDataPath build
  MARKETING_VERSION="$VERSION"
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER"
  CODE_SIGN_STYLE=Manual
  CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO
  PROVISIONING_PROFILE_SPECIFIER=
)

if [[ -n "${APP_SIGN_IDENTITY:-}" ]]; then
  : "${DEVELOPMENT_TEAM:?Set DEVELOPMENT_TEAM when signing with Developer ID}"
  sign_flags="--timestamp"
  [[ -n "${KEYCHAIN:-}" ]] && sign_flags+=" --keychain $KEYCHAIN"
  args+=(
    DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM"
    CODE_SIGN_IDENTITY="$APP_SIGN_IDENTITY"
    OTHER_CODE_SIGN_FLAGS="$sign_flags"
  )
  SIGNED=1
else
  # Ad-hoc ("Sign to Run Locally"). No team, so the App Group stays unset and
  # the Finder extension falls back to its built-in defaults (see README).
  args+=(DEVELOPMENT_TEAM= CODE_SIGN_IDENTITY=-)
  SIGNED=0
fi

xcodebuild "${args[@]}" build

APP="build/Build/Products/Release/$APP_NAME"
test -d "$APP/Contents/PlugIns/OpenInAgentFinderExtension.appex" || { echo "Finder extension missing from $APP" >&2; exit 1; }
test -d "$APP/Contents/Helpers/Open in Agent.app" || { echo "Toolbar app missing from $APP" >&2; exit 1; }
codesign --verify --deep --strict --verbose=2 "$APP"
codesign -d --entitlements - "$APP/Contents/PlugIns/OpenInAgentFinderExtension.appex" || true

# Payload: the app alone, installed into /Applications and never relocated to
# another copy the user may have elsewhere.
WORK="$(mktemp -d)"
mkdir -p "$WORK/root" "$OUT"
ditto "$APP" "$WORK/root/$APP_NAME"
pkgbuild --analyze --root "$WORK/root" "$WORK/components.plist"
plutil -replace 0.BundleIsRelocatable -bool NO "$WORK/components.plist"

pkgbuild \
  --root "$WORK/root" \
  --component-plist "$WORK/components.plist" \
  --identifier "$PREFIX.pkg" \
  --version "$VERSION" \
  --install-location /Applications \
  "$WORK/OpenInAgent-component.pkg"

PKG="$OUT/OpenInAgent-$VERSION.pkg"
pb_args=(--package "$WORK/OpenInAgent-component.pkg")
if [[ "$SIGNED" == 1 && -n "${INSTALLER_SIGN_IDENTITY:-}" ]]; then
  pb_args+=(--sign "$INSTALLER_SIGN_IDENTITY" --timestamp)
  [[ -n "${KEYCHAIN:-}" ]] && pb_args+=(--keychain "$KEYCHAIN")
fi
productbuild "${pb_args[@]}" "$PKG"

if [[ "$SIGNED" == 1 && -n "${INSTALLER_SIGN_IDENTITY:-}" && -n "${NOTARY_KEY_PATH:-}" ]]; then
  xcrun notarytool submit "$PKG" \
    --key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID" \
    --wait
  xcrun stapler staple "$PKG"
  NOTARIZED=1
else
  NOTARIZED=0
fi

pkgutil --check-signature "$PKG" || true
( cd "$OUT" && shasum -a 256 "$(basename "$PKG")" > "$(basename "$PKG").sha256" )

echo "Built $PKG (developer-id signed: $SIGNED, notarized: $NOTARIZED)"
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  {
    echo "pkg=$PKG"
    echo "signed=$SIGNED"
    echo "notarized=$NOTARIZED"
  } >> "$GITHUB_OUTPUT"
fi
