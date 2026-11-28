#!/bin/sh
# Ad-hoc sign the built app so it launches on Apple silicon. codesign refuses files
# carrying Finder metadata, which ~/Documents (iCloud) keeps adding, so the app is
# signed in a temporary folder and copied back to release/mac-arm64/Docboard.app.
set -e
cd "$(dirname "$0")/.."
APP="release/mac-arm64/Docboard.app"
[ -d "$APP" ] || { echo "No $APP — run electron-builder first" >&2; exit 1; }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
ditto --noextattr --norsrc "$APP" "$TMP/Docboard.app"
xattr -cr "$TMP/Docboard.app"
codesign --force --deep -s - "$TMP/Docboard.app"
codesign --verify --deep --strict "$TMP/Docboard.app"
rm -rf "$APP"
ditto "$TMP/Docboard.app" "$APP"
echo "Signed (ad-hoc): $APP"
