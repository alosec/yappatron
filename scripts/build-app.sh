#!/bin/bash
# Build Yappatron.app bundle from Swift Package Manager build

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SWIFT_PKG="$PROJECT_ROOT/packages/app/Yappatron"
BUILD_DIR="$PROJECT_ROOT/build"
APP_BUNDLE="$BUILD_DIR/Yappatron.app"
SIGNING_IDENTITY="${YAPPATRON_SIGNING_IDENTITY:-}"

sign_for_local_use() {
    echo "Using the standard local ad-hoc signature."
    echo "Warning: Accessibility permission may need approval again after a binary rebuild."
    codesign --force --deep --sign - "$APP_BUNDLE"
}

echo "Building Yappatron Swift package..."
cd "$SWIFT_PKG"
swift build -c release

echo "Creating .app bundle structure..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

echo "Copying binary..."
cp "$SWIFT_PKG/.build/release/Yappatron" "$APP_BUNDLE/Contents/MacOS/Yappatron"

echo "Copying Info.plist..."
cp "$SWIFT_PKG/Sources/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

echo "Copying icon..."
if [ -f "$SWIFT_PKG/Sources/Resources/AppIcon.icns" ]; then
    cp "$SWIFT_PKG/Sources/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

# This is a locally compiled bundle. Do not carry stale execution-policy
# metadata forward from a previously rejected development signature.
xattr -dr com.apple.quarantine "$APP_BUNDLE" 2>/dev/null || true
xattr -dr com.apple.provenance "$APP_BUNDLE" 2>/dev/null || true

try_keychain_identity() {
    local candidate="$1"
    local gatekeeper_result

    echo "Trying code-signing identity: $candidate"
    if ! codesign --force --sign "$candidate" "$APP_BUNDLE"; then
        echo "Warning: code signing failed for that identity; trying the next available identity."
        return 1
    fi

    if gatekeeper_result="$(spctl --assess --type execute --verbose=2 "$APP_BUNDLE" 2>&1)"; then
        return 0
    fi

    echo "Warning: Gatekeeper rejected that identity:"
    echo "         $gatekeeper_result"
    return 1
}

SIGNED_WITH_KEYCHAIN=0
if [ -n "$SIGNING_IDENTITY" ]; then
    if try_keychain_identity "$SIGNING_IDENTITY"; then
        SIGNED_WITH_KEYCHAIN=1
    fi
elif command -v security >/dev/null 2>&1; then
    while IFS= read -r candidate; do
        if try_keychain_identity "$candidate"; then
            SIGNED_WITH_KEYCHAIN=1
            break
        fi
    done < <(
        security find-identity -v -p codesigning 2>/dev/null |
            awk '$1 ~ /^[0-9]+\)$/ && $2 ~ /^[0-9A-Fa-f]{40}$/ { print $2 }'
    )
fi

if [ "$SIGNED_WITH_KEYCHAIN" != "1" ]; then
    echo "Warning: no Gatekeeper-accepted code-signing identity is available."
    echo "         Falling back before launch so macOS does not block the app."
    sign_for_local_use
fi

echo "Verifying the signed bundle..."
codesign --verify --deep --strict "$APP_BUNDLE"

echo "Designated requirement:"
codesign -dr - "$APP_BUNDLE" 2>&1

echo ""
echo "✓ Yappatron.app built successfully at: $APP_BUNDLE"
echo ""
echo "To install: cp -r '$APP_BUNDLE' /Applications/"
echo "To install and launch safely: '$SCRIPT_DIR/run-dev.sh'"
