# Building Yappatron

## Quick Start

```bash
# Build and install
./scripts/run-dev.sh
```

This will:
1. Build the Swift package in release mode
2. Create a proper .app bundle at `build/Yappatron.app`
3. Install it to `/Applications/Yappatron.app`
4. Launch the app

## Safe Local Signing and Restart

### The Problem
Running a bare Swift executable from `.build/debug/` meant:
- Permissions didn't stick across rebuilds (binary hash changed)
- macOS couldn't track the app properly
- No stable bundle identifier for the permission system

### The Solution
Create a proper .app bundle with:
- Stable bundle identifier: `com.yappatron.app`
- Proper Info.plist with all permission descriptions
- A Gatekeeper-accepted signing identity when one is available in Keychain
- A standard local ad-hoc signature when the Keychain identity is unusable
- Install to `/Applications/` for stable location

### What You Get
✓ Double-clickable .app in Applications folder
✓ Permissions persist across rebuilds
✓ Proper macOS integration (Dock, Spotlight, etc.)
✓ Rebuilds use the certificate identity when Gatekeeper accepts it
✗ Can't distribute to others (they'll get security warnings)

## Manual Build

```bash
# Just build (doesn't install)
./scripts/build-app.sh

# Output: build/Yappatron.app
```

## Permissions Setup

When you first launch Yappatron.app, you'll need to:

1. **Microphone**: App will prompt automatically - click "Allow"
2. **Accessibility**:
   - Open System Settings > Privacy & Security > Accessibility
   - Find "Yappatron" in the list
   - Toggle it ON
   - Yappatron detects the approval and relaunches itself

With a Gatekeeper-accepted certificate, the first install may require one fresh
approval and later rebuilds can preserve it. The standard ad-hoc fallback uses
a changing `cdhash`, so macOS may request Accessibility again after a binary
rebuild.

## Rebuilding

```bash
# After making code changes
./scripts/run-dev.sh
```

This builds first, removes any legacy keepalive launch job, stops the running
app, keeps a recoverable backup, replaces the bundle at its stable install
path, verifies its signature and architecture, registers the exact bundle with
Launch Services, launches it as a normal one-shot app process, and checks that
exactly one expected process is running with no launchd keepalive custody.

## Icon

The app includes a simple lowercase "y" icon on white background. To regenerate it:

```bash
cd packages/app/Yappatron/Sources/Resources
./generate-icon.sh
```

## Technical Details

**Bundle Structure:**
```
Yappatron.app/
├── Contents/
│   ├── Info.plist          # Bundle metadata & permissions
│   ├── MacOS/
│   │   └── Yappatron       # The executable
│   ├── Resources/
│   │   └── AppIcon.icns    # App icon
│   └── _CodeSignature/     # Stable local development signature
```

**Key Info.plist Settings:**
- `CFBundleIdentifier`: `com.yappatron.app` (stable identity)
- `LSUIElement`: `true` (menu bar app, no Dock icon)
- `NSMicrophoneUsageDescription`: Permission prompt text
- `NSAppleEventsUsageDescription`: Accessibility permission note

**Code Signing:**
- `scripts/build-app.sh` uses `YAPPATRON_SIGNING_IDENTITY` when set.
- Otherwise it tries each available code-signing identity until one passes
  Gatekeeper, so a stale revoked certificate cannot hide a newer valid identity.
- It checks every certificate-signed bundle with Gatekeeper before installation.
  A revoked or otherwise rejected identity is never launched.
- If the identity is missing or rejected, the script strips stale rejection
  metadata from the locally compiled bundle and applies a standard ad-hoc
  signature. This matches Yappatron's previously working local launch flow,
  though Accessibility may need approval after future binary rebuilds.
- The fallback is intended only for this Mac. A current Developer ID identity
  is required for normal distribution to other Macs.

## Direct distribution

The production path is documented in [RELEASE.md](RELEASE.md). It uses separate
fail-closed scripts for a clean Developer ID/hardened-runtime build, one exact
notarization submission, and a later one-shot status reconciliation plus ticket
stapling. The distribution path never falls back to ad-hoc signing and never
installs over the running app automatically.
