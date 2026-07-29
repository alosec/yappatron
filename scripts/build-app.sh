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

if [ -z "$SIGNING_IDENTITY" ] && command -v security >/dev/null 2>&1; then
    SIGNING_IDENTITY="$(
        security find-identity -v -p codesigning 2>/dev/null |
            awk '$1 ~ /\)$/ { print $2; exit }'
    )"
fi

if [ -z "$SIGNING_IDENTITY" ]; then
    echo "Warning: no code-signing identity found in Keychain."
    sign_for_local_use
else
    echo "Trying code-signing identity: $SIGNING_IDENTITY"
    codesign --force --deep --sign "$SIGNING_IDENTITY" "$APP_BUNDLE"

    if ! GATEKEEPER_RESULT="$(spctl --assess --type execute --verbose=2 "$APP_BUNDLE" 2>&1)"; then
        echo "Warning: Gatekeeper rejected that identity:"
        echo "         $GATEKEEPER_RESULT"
        echo "         Falling back before launch so macOS does not block the app."
        sign_for_local_use
    fi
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
