#!/usr/bin/env bash
# Build a Developer ID-signed Yappatron archive without installing or notarizing it.

set -euo pipefail

usage() {
    cat <<'EOF'
Usage:
  YAPPATRON_DEVELOPER_IDENTITY='Developer ID Application: …' \
  YAPPATRON_BUILD_NUMBER=1 \
  ./scripts/build-distribution.sh

Optional environment:
  YAPPATRON_MARKETING_VERSION=1.0.0  (default: Info.plist value)
  YAPPATRON_ARCH=arm64               (arm64 or x86_64; default: arm64)
  YAPPATRON_ENABLE_FLUIDAUDIO=1      (requires macOS 14)

This command builds and signs a clean source commit. It does not install the app,
submit it to Apple, notarize it, staple a ticket, or alter the running Yappatron.
EOF
}

if [ "${1:-}" = "--help" ] || [ "${1:-}" = "-h" ]; then
    usage
    exit 0
fi
if [ "$#" -ne 0 ]; then
    usage >&2
    exit 64
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
PACKAGE_DIR="$PROJECT_ROOT/packages/app/Yappatron"
SOURCE_PLIST="$PACKAGE_DIR/Sources/Resources/Info.plist"
IDENTITY="${YAPPATRON_DEVELOPER_IDENTITY:-}"
BUILD_NUMBER="${YAPPATRON_BUILD_NUMBER:-}"
MARKETING_VERSION="${YAPPATRON_MARKETING_VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$SOURCE_PLIST")}"
ARCH="${YAPPATRON_ARCH:-arm64}"
LOCAL_STT="${YAPPATRON_ENABLE_FLUIDAUDIO:-0}"
MINIMUM_MACOS_VERSION=12.0

if [ -z "$IDENTITY" ]; then
    echo "Error: YAPPATRON_DEVELOPER_IDENTITY is required; ad-hoc signing is forbidden for distribution." >&2
    exit 64
fi
if [[ ! "$IDENTITY" =~ ^Developer\ ID\ Application: ]]; then
    echo "Error: the distribution identity must be an exact Developer ID Application identity." >&2
    exit 64
fi
if ! security find-identity -v -p codesigning 2>/dev/null | grep -Fq "\"$IDENTITY\""; then
    echo "Error: the requested Developer ID Application identity is not available in this Keychain." >&2
    exit 69
fi
if [[ ! "$BUILD_NUMBER" =~ ^[1-9][0-9]*$ ]]; then
    echo "Error: YAPPATRON_BUILD_NUMBER must be a positive integer." >&2
    exit 64
fi
if [[ ! "$MARKETING_VERSION" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]]; then
    echo "Error: YAPPATRON_MARKETING_VERSION must contain two or three numeric components." >&2
    exit 64
fi
if [ "$ARCH" != "arm64" ] && [ "$ARCH" != "x86_64" ]; then
    echo "Error: YAPPATRON_ARCH must be arm64 or x86_64." >&2
    exit 64
fi
if [ "$LOCAL_STT" != "0" ] && [ "$LOCAL_STT" != "1" ]; then
    echo "Error: YAPPATRON_ENABLE_FLUIDAUDIO must be 0 or 1." >&2
    exit 64
fi
if [ "$LOCAL_STT" = "1" ]; then
    MINIMUM_MACOS_VERSION=14.0
fi
if [ -n "$(git -C "$PROJECT_ROOT" status --porcelain)" ]; then
    echo "Error: distribution builds require a clean Git worktree." >&2
    exit 65
fi

SOURCE_COMMIT="$(git -C "$PROJECT_ROOT" rev-parse HEAD)"
SOURCE_TREE="$(git -C "$PROJECT_ROOT" rev-parse HEAD^{tree})"
RELEASE_LABEL="Yappatron-${MARKETING_VERSION}-${BUILD_NUMBER}-macos-${ARCH}"
RELEASE_DIR="$PROJECT_ROOT/build/distribution/$RELEASE_LABEL"
APP_BUNDLE="$RELEASE_DIR/Yappatron.app"
PRE_NOTARY_ZIP="$RELEASE_DIR/${RELEASE_LABEL}-pre-notarization.zip"
METADATA="$RELEASE_DIR/release-metadata.json"

if [ -e "$RELEASE_DIR" ]; then
    echo "Error: refusing to overwrite existing release directory: $RELEASE_DIR" >&2
    exit 73
fi
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

printf 'Building Yappatron %s (%s) for %s…\n' "$MARKETING_VERSION" "$BUILD_NUMBER" "$ARCH"
SWIFT_ARGS=(--package-path "$PACKAGE_DIR" -c release --arch "$ARCH")
YAPPATRON_ENABLE_FLUIDAUDIO="$LOCAL_STT" swift build "${SWIFT_ARGS[@]}"
BIN_DIR="$(YAPPATRON_ENABLE_FLUIDAUDIO="$LOCAL_STT" swift build "${SWIFT_ARGS[@]}" --show-bin-path)"
BINARY="$BIN_DIR/Yappatron"
if [ ! -x "$BINARY" ]; then
    echo "Error: release executable was not produced at the reported SwiftPM path." >&2
    exit 66
fi

install -m 0755 "$BINARY" "$APP_BUNDLE/Contents/MacOS/Yappatron"
install -m 0644 "$SOURCE_PLIST" "$APP_BUNDLE/Contents/Info.plist"
install -m 0644 "$PACKAGE_DIR/Sources/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $MARKETING_VERSION" "$APP_BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP_BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :LSMinimumSystemVersion $MINIMUM_MACOS_VERSION" "$APP_BUNDLE/Contents/Info.plist"
plutil -lint "$APP_BUNDLE/Contents/Info.plist" >/dev/null
lipo "$APP_BUNDLE/Contents/MacOS/Yappatron" -verify_arch "$ARCH"
xattr -cr "$APP_BUNDLE"

# No App Sandbox or debug/JIT exceptions are needed for the direct-distribution
# cloud-STT build. Microphone, Accessibility, and Screen Recording remain TCC
# permissions controlled by the usage strings and the user.
codesign \
    --force \
    --sign "$IDENTITY" \
    --options runtime \
    --timestamp \
    --identifier com.yappatron.app \
    "$APP_BUNDLE"

SIGNATURE_DETAILS="$(codesign -dv --verbose=4 "$APP_BUNDLE" 2>&1)"
if ! grep -q '^Authority=Developer ID Application:' <<<"$SIGNATURE_DETAILS"; then
    echo "Error: the resulting bundle is not signed by Developer ID Application." >&2
    exit 67
fi
if ! grep -q 'flags=.*runtime' <<<"$SIGNATURE_DETAILS"; then
    echo "Error: the hardened runtime flag is absent." >&2
    exit 67
fi
if grep -q '^Signature=adhoc$' <<<"$SIGNATURE_DETAILS"; then
    echo "Error: ad-hoc signature detected in a distribution build." >&2
    exit 67
fi
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

ENTITLEMENTS="$(codesign -d --entitlements :- "$APP_BUNDLE" 2>/dev/null || true)"
if grep -q 'com.apple.security.get-task-allow' <<<"$ENTITLEMENTS"; then
    echo "Error: debug get-task-allow entitlement is forbidden." >&2
    exit 67
fi

ditto -c -k --keepParent "$APP_BUNDLE" "$PRE_NOTARY_ZIP"
PRE_NOTARY_SHA256="$(shasum -a 256 "$PRE_NOTARY_ZIP" | awk '{print $1}')"
BINARY_SHA256="$(shasum -a 256 "$APP_BUNDLE/Contents/MacOS/Yappatron" | awk '{print $1}')"
CREATED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

cat >"$METADATA" <<EOF
{
  "schemaVersion": 1,
  "createdAt": "$CREATED_AT",
  "sourceCommit": "$SOURCE_COMMIT",
  "sourceTree": "$SOURCE_TREE",
  "bundleIdentifier": "com.yappatron.app",
  "marketingVersion": "$MARKETING_VERSION",
  "buildNumber": "$BUILD_NUMBER",
  "architecture": "$ARCH",
  "minimumMacOSVersion": "$MINIMUM_MACOS_VERSION",
  "localSTTEnabled": $([ "$LOCAL_STT" = "1" ] && printf true || printf false),
  "hardenedRuntime": true,
  "signatureKind": "Developer ID Application",
  "notarized": false,
  "binarySha256": "$BINARY_SHA256",
  "preNotarizationZipSha256": "$PRE_NOTARY_SHA256"
}
EOF
python3 -m json.tool "$METADATA" >/dev/null
chmod 0600 "$METADATA"

printf '\nDeveloper ID-signed archive prepared without installation or Apple submission:\n  %s\n' "$PRE_NOTARY_ZIP"
printf 'Next authorized step: YAPPATRON_NOTARY_KEYCHAIN_PROFILE=… %s/submit-notarization.sh %q\n' "$SCRIPT_DIR" "$RELEASE_DIR"
