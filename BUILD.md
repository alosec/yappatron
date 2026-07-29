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

## Stable Local Signing

### The Problem
Running a bare Swift executable from `.build/debug/` meant:
- Permissions didn't stick across rebuilds (binary hash changed)
- macOS couldn't track the app properly
- No stable bundle identifier for the permission system

### The Solution
Create a proper .app bundle with:
- Stable bundle identifier: `com.yappatron.app`
- Proper Info.plist with all permission descriptions
- A stable Apple Development signature when one is available in Keychain
- Install to `/Applications/` for stable location

### What You Get
✓ Double-clickable .app in Applications folder
✓ Permissions persist across rebuilds
✓ Proper macOS integration (Dock, Spotlight, etc.)
✓ Rebuilds keep the same designated code requirement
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

The first stable-signed install may require one fresh approval because it
replaces the old ad-hoc identity. After that, permissions persist across
rebuilds signed with the same identity.

## Rebuilding

```bash
# After making code changes
./scripts/run-dev.sh
```

This builds first, quits the running app, keeps a recoverable backup, replaces
the bundle at its stable install path, verifies its signature, relaunches it,
and checks that exactly one process is running.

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
- Otherwise it selects the first valid code-signing identity in Keychain.
- If no identity exists, it falls back to ad-hoc signing with a warning that
  Accessibility permission may not survive the next binary change.
- A free Apple Development identity from Xcode is sufficient for local use.
