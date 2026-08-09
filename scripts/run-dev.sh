#!/bin/bash
# Build and run Yappatron as a proper .app bundle
# Uses a stable install path and refuses rejected signatures or wrong binaries.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_BUNDLE="$PROJECT_ROOT/build/Yappatron.app"
INSTALL_PATH="/Applications/Yappatron.app"
LOCAL_JOB_LABEL="com.yappatron.app.local"

wait_for_yappatron_to_stop() {
    for _ in {1..50}; do
        if ! pgrep -x Yappatron >/dev/null 2>&1; then
            return 0
        fi
        sleep 0.1
    done
    return 1
}

stop_running_yappatron() {
    # Older development installers launched Yappatron through a submitted
    # launchd job. launchctl inferred KeepAlive for that job, so quitting the
    # app immediately restarted it. Remove that custody first, even when no
    # process is currently visible.
    launchctl remove "$LOCAL_JOB_LABEL" 2>/dev/null || true

    if ! pgrep -x Yappatron >/dev/null 2>&1; then
        return 0
    fi

    pkill -TERM -x Yappatron || true
    wait_for_yappatron_to_stop
}

launch_yappatron_bundle() {
    local bundle_path="$1"

    # LaunchServices preserves the app bundle identity without creating a
    # keepalive service. -n also makes relaunches deterministic after an
    # installer has stopped the previous process.
    launchctl remove "$LOCAL_JOB_LABEL" 2>/dev/null || true
    open -na "$bundle_path"
}

BACKUP_DIR=""
BACKUP_PATH=""
FAILED_PATH=""
INSTALL_IN_PROGRESS=0

rollback_install() {
    local guard_code="${1:-1}"
    trap - ERR INT TERM
    stop_running_yappatron || true

    if [ -n "$FAILED_PATH" ] && [ -d "$INSTALL_PATH" ] && [ ! -e "$FAILED_PATH" ]; then
        mv "$INSTALL_PATH" "$FAILED_PATH"
    fi

    if [ -n "$BACKUP_PATH" ] && [ -d "$BACKUP_PATH" ] && [ ! -e "$INSTALL_PATH" ]; then
        mv "$BACKUP_PATH" "$INSTALL_PATH"
        launch_yappatron_bundle "$INSTALL_PATH" || true
        echo "The previous Yappatron bundle was restored." >&2
    fi

    exit "$guard_code"
}

handle_unexpected_install_failure() {
    local failure_code=$?
    if [ "$INSTALL_IN_PROGRESS" = "1" ]; then
        echo "Error: install interrupted; rolling back." >&2
        rollback_install "$failure_code"
    fi
    exit "$failure_code"
}

echo "Building Yappatron.app bundle..."
"$SCRIPT_DIR/build-app.sh"

echo ""
echo "Installing to /Applications..."
if pgrep -x Yappatron >/dev/null 2>&1; then
    echo "Stopping the running Yappatron..."
    if ! stop_running_yappatron; then
        echo "Error: Yappatron did not stop cleanly." >&2
        exit 1
    fi
fi

BACKUP_DIR="$(mktemp -d /tmp/yappatron-install.XXXXXX)"
BACKUP_PATH="$BACKUP_DIR/Yappatron.app.previous"
FAILED_PATH="$BACKUP_DIR/Yappatron.app.failed"
INSTALL_IN_PROGRESS=1
trap handle_unexpected_install_failure ERR INT TERM

if [ -d "$INSTALL_PATH" ]; then
    mv "$INSTALL_PATH" "$BACKUP_PATH"
fi

if ! ditto "$APP_BUNDLE" "$INSTALL_PATH"; then
    echo "Error: install failed." >&2
    rollback_install 1
fi

if ! codesign --verify --deep --strict "$INSTALL_PATH"; then
    echo "Error: installed signature verification failed." >&2
    rollback_install 1
fi

HOST_ARCHITECTURE="$(uname -m)"
INSTALLED_EXECUTABLE="$INSTALL_PATH/Contents/MacOS/Yappatron"
if ! lipo "$INSTALLED_EXECUTABLE" -verify_arch "$HOST_ARCHITECTURE"; then
    echo "Error: installed Yappatron does not support this Mac's $HOST_ARCHITECTURE architecture." >&2
    rollback_install 1
fi

LAUNCH_SERVICES_REGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [ -x "$LAUNCH_SERVICES_REGISTER" ]; then
    "$LAUNCH_SERVICES_REGISTER" -f "$INSTALL_PATH"
fi

echo "Launching Yappatron..."
launch_yappatron_bundle "$INSTALL_PATH"

for _ in {1..100}; do
    if pgrep -x Yappatron >/dev/null 2>&1; then
        break
    fi
    sleep 0.1
done

if ! pgrep -x Yappatron >/dev/null 2>&1; then
    echo "Error: the updated app did not launch." >&2
    rollback_install 1
fi

# Allow a first-launch permission relaunch to settle, then verify one healthy
# installed process remains.
sleep 2
RUNNING_PID="$(pgrep -x Yappatron | head -n 1)"
PROCESS_COUNT="$(pgrep -x Yappatron | wc -l | tr -d ' ')"
if [ -z "$RUNNING_PID" ] || [ "$PROCESS_COUNT" != "1" ]; then
    echo "Error: Yappatron did not settle to one running process." >&2
    rollback_install 1
fi

if launchctl print "gui/$(id -u)/$LOCAL_JOB_LABEL" >/dev/null 2>&1; then
    echo "Error: Yappatron is still owned by the legacy keepalive launchd job." >&2
    rollback_install 1
fi

RUNNING_EXECUTABLE="$(ps -p "$RUNNING_PID" -o command=)"
EXPECTED_EXECUTABLE="$INSTALLED_EXECUTABLE"
if [ "$RUNNING_EXECUTABLE" != "$EXPECTED_EXECUTABLE" ]; then
    echo "Error: Yappatron launched from an unexpected bundle: $RUNNING_EXECUTABLE" >&2
    rollback_install 1
fi

INSTALL_IN_PROGRESS=0
trap - ERR INT TERM

echo ""
echo "✓ Yappatron is now running from /Applications/Yappatron.app"
echo "✓ Running PID: $RUNNING_PID"
echo "✓ Previous bundle backup: $BACKUP_PATH"
echo ""
echo "On the first install, or after an ad-hoc binary changes:"
echo "1. Grant microphone permission when prompted."
echo "2. Enable Yappatron in System Settings > Privacy & Security > Accessibility."
echo "3. Yappatron will relaunch itself when Accessibility permission becomes active."
