#!/bin/sh
# Run on a Mac: tools/make_dmg.sh path/to/PocketIsles-macOS.zip
# Makes PocketIsles.dmg in the current folder using Apple's own tools.
set -eu
[ $# -eq 1 ] || { echo "usage: $0 PocketIsles-macOS.zip" >&2; exit 1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
ditto -x -k "$1" "$tmp"
ln -s /Applications "$tmp/Applications"
hdiutil create -volname "Pocket Isles" -srcfolder "$tmp" -ov -format UDZO PocketIsles.dmg
