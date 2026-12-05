#!/usr/bin/env bash
# Archive DeliveryStat and export a signed .ipa. Must run on macOS with Xcode.
#
#   TEAM_ID=ABCDE12345 METHOD=ad-hoc ./scripts/archive-ios.sh
#
# Environment:
#   TEAM_ID      Apple Developer team ID (required)
#   METHOD       ad-hoc | development | app-store   (default: app-store)
#   BUNDLE_ID    overrides the project's bundle id (default: from project)
#   BUILD_NUMBER optional CFBundleVersion (default: timestamp)
#   ASC_KEY_PATH App Store Connect API key .p8 (optional, lets Xcode create
#                certificates/profiles unattended; needs ASC_KEY_ID and
#                ASC_ISSUER_ID too)
set -euo pipefail
cd "$(dirname "$0")/.."

PROJECT="${PROJECT:-DeliveryStat.xcodeproj}"
SCHEME="${SCHEME:-DeliveryStat}"
TEAM_ID="${TEAM_ID:-}"
METHOD="${METHOD:-app-store}"
BUILD_DIR="${BUILD_DIR:-build}"
ARCHIVE_PATH="$BUILD_DIR/$SCHEME.xcarchive"
EXPORT_PATH="$BUILD_DIR/export"

if [[ -z "$TEAM_ID" ]]; then
  echo "error: set TEAM_ID to your 10-character Apple Developer team id" >&2
  exit 1
fi
if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "error: xcodebuild not found. This script must run on macOS with Xcode 15+." >&2
  exit 1
fi

case "$METHOD" in
  app-store|testflight) EXPORT_METHOD="app-store-connect" ;;
  ad-hoc)               EXPORT_METHOD="ad-hoc" ;;
  development)          EXPORT_METHOD="development" ;;
  *) echo "error: unsupported METHOD '$METHOD' (ad-hoc|development|app-store)" >&2; exit 1 ;;
esac

# Bash 3.2 (the macOS default) errors on empty arrays under `set -u`, so the
# auth flags are expanded with the ${arr[@]+...} idiom.
AUTH_ARGS=()
if [[ -n "${ASC_KEY_PATH:-}" ]]; then
  : "${ASC_KEY_ID:?ASC_KEY_ID is required when ASC_KEY_PATH is set}"
  : "${ASC_ISSUER_ID:?ASC_ISSUER_ID is required when ASC_KEY_PATH is set}"
  AUTH_ARGS+=(-authenticationKeyPath "$ASC_KEY_PATH"
              -authenticationKeyID "$ASC_KEY_ID"
              -authenticationKeyIssuerID "$ASC_ISSUER_ID")
fi

BUNDLE_ID="${BUNDLE_ID:-}"
BUILD_NUMBER="${BUILD_NUMBER:-$(date +%Y%m%d%H%M)}"

rm -rf "$ARCHIVE_PATH" "$EXPORT_PATH"
mkdir -p "$BUILD_DIR"

echo "==> Archiving $SCHEME (team $TEAM_ID, method $METHOD)"
xcodebuild archive \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE_PATH" \
  -allowProvisioningUpdates \
  "${AUTH_ARGS[@]+"${AUTH_ARGS[@]}"}" \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  ${BUNDLE_ID:+PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID"} \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER"

cat > "$BUILD_DIR/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>$EXPORT_METHOD</string>
    <key>teamID</key>
    <string>$TEAM_ID</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>stripSwiftSymbols</key>
    <true/>
    <key>uploadSymbols</key>
    <true/>
    <key>thinning</key>
    <string>&lt;none&gt;</string>
    <key>destination</key>
    <string>export</string>
</dict>
</plist>
PLIST

echo "==> Exporting ($EXPORT_METHOD)"
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportPath "$EXPORT_PATH" \
  -exportOptionsPlist "$BUILD_DIR/ExportOptions.plist" \
  -allowProvisioningUpdates \
  "${AUTH_ARGS[@]+"${AUTH_ARGS[@]}"}"

echo
echo "==> Done. Artifacts:"
find "$EXPORT_PATH" -maxdepth 1 -name '*.ipa' -print
