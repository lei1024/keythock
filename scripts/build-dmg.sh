#!/bin/bash
# Packages build/KeyThock.app into a drag-and-drop installer DMG.
# Uses the vendored pure-Python `dmgbuild` in scripts/vendor so it never triggers
# Finder automation permission prompts and builds in seconds (locally and in CI).
#
# Usage:
#   ./scripts/build-dmg.sh [output.dmg]
set -euo pipefail
cd "$(dirname "$0")/.."

APP_PATH="${APP_PATH:-build/KeyThock.app}"
if [[ ! -d "$APP_PATH" ]]; then
    echo "App bundle not found at $APP_PATH. Run ./build.sh first." >&2
    exit 1
fi

if [[ -z "${VERSION:-}" ]]; then
    VERSION=$(plutil -extract CFBundleShortVersionString raw "$APP_PATH/Contents/Info.plist")
fi

OUT_DMG="${1:-build/KeyThock-${VERSION}.dmg}"
mkdir -p "$(dirname "$OUT_DMG")"
rm -f "$OUT_DMG"

PYTHONPATH="$(pwd)/scripts/vendor${PYTHONPATH:+:$PYTHONPATH}" \
APP_BUNDLE="$(python3 -c "import os,sys; print(os.path.abspath(sys.argv[1]))" "$APP_PATH")" \
BG_IMAGE="$(pwd)/assets/dmg/background.png" \
VOL_ICON="$(pwd)/$APP_PATH/Contents/Resources/AppIcon.icns" \
python3 -m dmgbuild -s "$(pwd)/scripts/dmg_settings.py" "KeyThock" "$OUT_DMG"

echo "Created $OUT_DMG"
