#!/bin/zsh
# Builds the app and packs it for a GitHub release:
#   dist/OneDisplay-<version>.zip          the app, ready to unzip into /Applications
#   dist/OneDisplay-<version>.zip.sha256   checksum to paste into the release notes
#
# With --publish it also creates the GitHub release with the GitHub CLI (gh), using the section of
# CHANGELOG.md for this version as the notes. Extra files (for example a demo film) can follow the flag:
#   ./scripts/release.sh --publish docs/media/onedisplay-demo.mp4
set -e
cd "$(dirname "$0")/.."
VERSION="$(tr -d ' \n' < VERSION)"
./scripts/build-app.sh
mkdir -p dist
ZIP="dist/OneDisplay-$VERSION.zip"
/bin/rm -f "$ZIP" "$ZIP.sha256"
# ditto keeps the signature and extended attributes intact, plain zip does not.
ditto -c -k --keepParent build/OneDisplay.app "$ZIP"
( cd dist && shasum -a 256 "OneDisplay-$VERSION.zip" > "OneDisplay-$VERSION.zip.sha256" )
codesign --verify --deep --strict build/OneDisplay.app
echo "Packed $ZIP"
cat "$ZIP.sha256"

if [ "$1" = "--publish" ]; then
  shift
  NOTES="$(mktemp)"
  # The part of CHANGELOG.md between this version's heading and the next one.
  awk -v v="$VERSION" '$0 ~ "^## " { on = ($2 == v) ; next } on' CHANGELOG.md > "$NOTES"
  printf '\n**SHA-256** `%s`\n' "$(cut -d' ' -f1 "$ZIP.sha256")" >> "$NOTES"
  gh release create "v$VERSION" "$ZIP" "$ZIP.sha256" "$@" --title "OneDisplay $VERSION" --notes-file "$NOTES"
fi
