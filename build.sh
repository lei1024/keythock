#!/bin/bash
# Builds KeyCream into build/KeyCream.app and signs it so Input Monitoring stays valid across rebuilds.
#
# Optional environment:
#   UNIVERSAL=1        build for both Apple Silicon and Intel
#   VERSION=1.2.3      CFBundleShortVersionString of the built app
#   BUILD_NUMBER=7     CFBundleVersion of the built app
#   SIGN_IDENTITY      codesign identity name or SHA-1. Default: auto-managed local self-signed certificate
#                      "KeyCream Local Signing" in a dedicated keychain (~/.keycream-dev/signing.keychain-db).
#                      Using "-" forces an ad-hoc signature (re-grant Input Monitoring on every rebuild).
#   LOCAL_SIGNING_KEYCHAIN  override keychain path (default: ~/.keycream-dev/signing.keychain-db)
# Flags:
#   --install          after building, stop running KeyCream, install to /Applications/KeyCream.app and relaunch
#   --no-relaunch      with --install, do not relaunch the app
set -euo pipefail
cd "$(dirname "$0")"

INSTALL=0
RELAUNCH=1
for arg in "$@"; do
    case "$arg" in
        --install) INSTALL=1 ;;
        --no-relaunch) RELAUNCH=0 ;;
        *) echo "Unknown argument: $arg" >&2; exit 1 ;;
    esac
done

ARCH_FLAGS=()
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
    ARCH_FLAGS=(--arch arm64 --arch x86_64)
fi
swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)/KeyCream"

APP=build/KeyThock.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/KeyCream"
cp Info.plist "$APP/Contents/Info.plist"
cp -R Resources/SoundPacks "$APP/Contents/Resources/"
cp -R Resources/KeycapSets "$APP/Contents/Resources/"
cp -R Resources/Effects "$APP/Contents/Resources/"
cp -R Resources/Localization/*.lproj "$APP/Contents/Resources/"
cp Resources/Icons/MenuBarIconTemplate.png Resources/Icons/MenuBarIconTemplate@2x.png "$APP/Contents/Resources/"

if [[ -n "${VERSION:-}" ]]; then
    plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
fi
if [[ -n "${BUILD_NUMBER:-}" ]]; then
    plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$APP/Contents/Info.plist"
fi

ICONSET=build/AppIcon.iconset
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
    sips -z $size $size Resources/Icons/AppIcon-1024.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    sips -z $((size * 2)) $((size * 2)) Resources/Icons/AppIcon-1024.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

# A dedicated local keychain keeps a self-signed certificate available without touching the user's login
# keychain or prompting for admin trust (no `security add-trusted-cert`). Its stable certificate fingerprint
# makes macOS keep the Input Monitoring grant across rebuilds.
ensure_local_keychain() {
    LOCAL_KC="${LOCAL_SIGNING_KEYCHAIN:-$HOME/.keycream-dev/signing.keychain-db}"
    KC_PASS="keycream-local"
    CERT_CN="KeyCream Local Signing"
    mkdir -p "$(dirname "$LOCAL_KC")"

    if [[ ! -f "$LOCAL_KC" ]]; then
        security create-keychain -p "$KC_PASS" "$LOCAL_KC"
    fi
    security unlock-keychain -p "$KC_PASS" "$LOCAL_KC" >/dev/null
    security set-keychain-settings -lut 86400 "$LOCAL_KC" >/dev/null

    local FP
    FP=$(security find-identity -p codesigning "$LOCAL_KC" 2>/dev/null | awk -F'"' -v cn="$CERT_CN" '$0 ~ cn {print $2; exit}')
    if [[ -z "$FP" ]]; then
        TMP_DIR=$(mktemp -d)
        cat > "$TMP_DIR/openssl.cnf" <<'CNF'
[ req ]
default_bits = 2048
distinguished_name = dn
x509_extensions = ext
prompt = no
[ dn ]
CN = KeyCream Local Signing
O = KeyCream Local
[ ext ]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CNF
        openssl req -x509 -newkey rsa:2048 -nodes -keyout "$TMP_DIR/key.pem" -out "$TMP_DIR/cert.pem" \
            -days 3650 -config "$TMP_DIR/openssl.cnf" >/dev/null 2>&1
        openssl pkcs12 -export -out "$TMP_DIR/cert.p12" -inkey "$TMP_DIR/key.pem" -in "$TMP_DIR/cert.pem" \
            -passout pass:1234 -name "$CERT_CN" >/dev/null 2>&1
        security import "$TMP_DIR/cert.p12" -P 1234 -A -t agg -f pkcs12 -k "$LOCAL_KC" >/dev/null 2>&1
        rm -rf "$TMP_DIR"
    fi
    # Allow codesign to use the private key non-interactively.
    security set-key-partition-list -S apple-tool:,apple: -k "$KC_PASS" "$LOCAL_KC" >/dev/null 2>&1
    security unlock-keychain -p "$KC_PASS" "$LOCAL_KC" >/dev/null
    FP=$(security find-identity -p codesigning "$LOCAL_KC" 2>/dev/null | awk -F'"' -v cn="$CERT_CN" '$0 ~ cn {print $2; exit}')
    echo "$FP|$LOCAL_KC"
}

SIGN_MODE="auto"
if [[ -z "${SIGN_IDENTITY:-}" ]]; then
    if [[ "${GITHUB_ACTIONS:-}" == "true" ]] || [[ "${LOCAL_SIGNING_KEYCHAIN+x}" == "x" ]]; then
        SIGN_MODE="local"
    else
        SIGN_MODE="local"
    fi
fi

if [[ "${SIGN_IDENTITY:-}" == "-" ]]; then
    codesign --force --sign - "$APP"
    echo "Built $APP (ad-hoc signed — Input Monitoring resets on each rebuild)"
elif [[ -n "${SIGN_IDENTITY:-}" ]]; then
    codesign --force --options runtime --sign "$SIGN_IDENTITY" "$APP"
    echo "Built $APP (signed by $SIGN_IDENTITY)"
else
    # Prefer Developer ID if present; otherwise use local self-signed keychain.
    DEV_ID=$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application/ { print $2; exit }')
    if [[ -n "$DEV_ID" ]]; then
        codesign --force --options runtime --timestamp --sign "$DEV_ID" "$APP"
        echo "Built $APP (signed by Developer ID)"
    else
        RESULT=$(ensure_local_keychain)
        FP="${RESULT%%|*}"
        KC_PATH="${RESULT##*|}"
        codesign --keychain "$KC_PATH" --force --sign "$FP" "$APP"
        echo "Built $APP (signed by local self-signed 'KeyCream Local Signing', permission persists)"
    fi
fi
codesign --verify --strict "$APP"

if [[ "$INSTALL" == "1" ]]; then
    TARGET="/Applications/KeyThock.app"
    # Quit a running KeyCream instance so replacing the bundle is clean.
    pkill -x KeyCream 2>/dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        pgrep -x KeyCream >/dev/null || break
        sleep 0.2
    done
    rm -rf "$TARGET"
    # ditto preserves code signature metadata cleanly.
    ditto "$APP" "$TARGET"
    xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null || true
    # Remove legacy KeyCream.app bundle if present so only KeyThock appears in Applications.
    if [ -d "/Applications/KeyCream.app" ] && [ "$TARGET" != "/Applications/KeyCream.app" ]; then
        rm -rf "/Applications/KeyCream.app"
    fi
    echo "Installed $TARGET"
    if [[ "$RELAUNCH" == "1" ]]; then
        open "$TARGET"
    fi
fi
