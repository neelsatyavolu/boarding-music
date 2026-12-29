#!/bin/bash
# Publishes the version in VERSION: signs, notarizes, adds BoardingMusic-Mac.dmg to the GitHub release v<version>
# (creating it if needed) and pushes appcast.xml, the feed that installed copies check.
#   ./release.sh            put the changes in NOTES.md and commit first
#   ./release.sh --build    stop once the signed, notarized disk image is in dist/
# Needs maintainer.local (not in git), which sets APPLE_SIGNING_IDENTITY, APPLE_API_KEY, APPLE_API_ISSUER,
# APPLE_API_KEY_PATH and SPARKLE_KEY_REF (a 1Password reference to the update key).
set -euo pipefail
cd "$(dirname "$0")"
REPO=neelsatyavolu/boarding-music; VERSION="$(tr -d '[:space:]' < VERSION)"; TAG="v$VERSION"; DMG=BoardingMusic-Mac.dmg
APP="dist/Boarding Music.app"; ONLY_BUILD="${1:-}"
if [ -z "$ONLY_BUILD" ]; then
  [ -z "$(git status --porcelain)" ] && [ "$(git branch --show-current)" = main ] || { echo "error: commit everything on main first" >&2; exit 1; }
  ! grep -qF "<sparkle:version>$VERSION<" appcast.xml 2>/dev/null || { echo "error: $VERSION is already published; raise VERSION" >&2; exit 1; }
fi
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK" "${AGMUX_APPLE_CREDS_DIR:-$WORK}"' EXIT
source ./maintainer.local
: "${APPLE_SIGNING_IDENTITY:?}" "${APPLE_API_KEY:?}" "${APPLE_API_ISSUER:?}" "${APPLE_API_KEY_PATH:?}" "${SPARKLE_KEY_REF:?}"
notarize() { xcrun notarytool submit "$1" --key "$APPLE_API_KEY_PATH" --key-id "$APPLE_API_KEY" --issuer "$APPLE_API_ISSUER" --wait | grep -E "status:" | tail -1 | tee /dev/stderr | grep -q Accepted; }

./bundle.sh
ditto -c -k --keepParent "$APP" "$WORK/app.zip"
notarize "$WORK/app.zip"; xcrun stapler staple -q "$APP"
mkdir "$WORK/disk"; ditto "$APP" "$WORK/disk/Boarding Music.app"; ln -s /Applications "$WORK/disk/Applications"
rm -rf dist/update; mkdir -p dist/update
hdiutil create -quiet -volname "Boarding Music" -srcfolder "$WORK/disk" -fs HFS+ -format UDZO "dist/update/$DMG"
codesign --timestamp --sign "$APPLE_SIGNING_IDENTITY" "dist/update/$DMG"
notarize "dist/update/$DMG"; xcrun stapler staple -q "dist/update/$DMG"
spctl --assess --type execute -v "$APP"; spctl --assess --type open --context context:primary-signature -v "dist/update/$DMG"

cp NOTES.md "dist/update/${DMG%.dmg}.md"
op read "$SPARKLE_KEY_REF" | .build/artifacts/sparkle/Sparkle/bin/generate_appcast --ed-key-file - --embed-release-notes \
  --download-url-prefix "https://github.com/$REPO/releases/download/$TAG/" --link "https://github.com/$REPO" dist/update
grep -q sparkle:edSignature dist/update/appcast.xml
[ -z "$ONLY_BUILD" ] || { echo "Built dist/update/$DMG"; exit 0; }

git push origin main
gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1 || gh release create "$TAG" --repo "$REPO" --title "Boarding Music $VERSION" --notes-file NOTES.md
gh release upload "$TAG" --repo "$REPO" "dist/update/$DMG"
cp dist/update/appcast.xml appcast.xml
git add appcast.xml; git commit -qm "chore: publish Mac $VERSION to the update feed"; git push origin main
echo "Released https://github.com/$REPO/releases/tag/$TAG"
