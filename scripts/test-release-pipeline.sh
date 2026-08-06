#!/usr/bin/env bash
# Network-free contract tests for the Developer ID/notarization release scripts.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_SCRIPT="$SCRIPT_DIR/build-distribution.sh"
SUBMIT_SCRIPT="$SCRIPT_DIR/submit-notarization.sh"
FINISH_SCRIPT="$SCRIPT_DIR/finish-notarization.sh"
TMP="$(mktemp -d /tmp/yappatron-release-tests.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

expect_exit() {
    local expected="$1"
    shift
    set +e
    "$@" >"$TMP/command.out" 2>"$TMP/command.err"
    local actual=$?
    set -e
    if [ "$actual" -ne "$expected" ]; then
        echo "expected exit $expected, got $actual: $*" >&2
        cat "$TMP/command.err" >&2
        exit 1
    fi
}

for script in "$BUILD_SCRIPT" "$SUBMIT_SCRIPT" "$FINISH_SCRIPT"; do
    bash -n "$script"
    "$script" --help >/dev/null
done
expect_exit 64 "$BUILD_SCRIPT"
expect_exit 64 env \
    YAPPATRON_DEVELOPER_IDENTITY='Apple Development: wrong kind' \
    YAPPATRON_BUILD_NUMBER=1 \
    "$BUILD_SCRIPT"
expect_exit 66 env \
    YAPPATRON_NOTARY_KEYCHAIN_PROFILE=test-profile \
    "$SUBMIT_SCRIPT" "$TMP/missing"
expect_exit 66 env \
    YAPPATRON_NOTARY_KEYCHAIN_PROFILE=test-profile \
    "$FINISH_SCRIPT" "$TMP/missing"

# The normal development builder must skip a stale rejected identity and use a
# later Gatekeeper-accepted identity instead of falling back to ad-hoc signing.
DEV_ROOT="$TMP/dev-root"
DEV_FAKE_BIN="$TMP/dev-fake-bin"
DEV_CALL_LOG="$TMP/dev-tool-calls.log"
DEV_SPCTL_COUNT="$TMP/dev-spctl-count"
mkdir -p \
    "$DEV_ROOT/scripts" \
    "$DEV_ROOT/packages/app/Yappatron/.build/release" \
    "$DEV_ROOT/packages/app/Yappatron/Sources/Resources" \
    "$DEV_FAKE_BIN"
cp "$SCRIPT_DIR/build-app.sh" "$DEV_ROOT/scripts/build-app.sh"
printf 'fake executable\n' >"$DEV_ROOT/packages/app/Yappatron/.build/release/Yappatron"
chmod 0755 "$DEV_ROOT/packages/app/Yappatron/.build/release/Yappatron"
cp "$SCRIPT_DIR/../packages/app/Yappatron/Sources/Resources/Info.plist" \
    "$DEV_ROOT/packages/app/Yappatron/Sources/Resources/Info.plist"
cp "$SCRIPT_DIR/../packages/app/Yappatron/Sources/Resources/AppIcon.icns" \
    "$DEV_ROOT/packages/app/Yappatron/Sources/Resources/AppIcon.icns"
cat >"$DEV_FAKE_BIN/swift" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat >"$DEV_FAKE_BIN/security" <<'EOF'
#!/usr/bin/env bash
cat <<OUT
  1) AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA "Apple Development: stale"
  2) BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB "Developer ID Application: current"
     2 valid identities found
OUT
EOF
cat >"$DEV_FAKE_BIN/codesign" <<'EOF'
#!/usr/bin/env bash
printf 'codesign %s\n' "$*" >>"$DEV_CALL_LOG"
exit 0
EOF
cat >"$DEV_FAKE_BIN/spctl" <<'EOF'
#!/usr/bin/env bash
count=0
if [ -f "$DEV_SPCTL_COUNT" ]; then count="$(cat "$DEV_SPCTL_COUNT")"; fi
count=$((count + 1))
printf '%s\n' "$count" >"$DEV_SPCTL_COUNT"
printf 'spctl %s\n' "$*" >>"$DEV_CALL_LOG"
if [ "$count" = 1 ]; then
    echo 'rejected: stale identity' >&2
    exit 1
fi
exit 0
EOF
chmod 0755 "$DEV_FAKE_BIN"/*
env \
    PATH="$DEV_FAKE_BIN:$PATH" \
    DEV_CALL_LOG="$DEV_CALL_LOG" \
    DEV_SPCTL_COUNT="$DEV_SPCTL_COUNT" \
    "$DEV_ROOT/scripts/build-app.sh" >/dev/null
grep -Fq -- '--sign AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' "$DEV_CALL_LOG"
grep -Fq -- '--sign BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB' "$DEV_CALL_LOG"
if grep -Fq -- '--sign - ' "$DEV_CALL_LOG"; then
    echo "development builder incorrectly fell back to ad-hoc signing" >&2
    exit 1
fi
test "$(cat "$DEV_SPCTL_COUNT")" = 2

FAKE_BIN="$TMP/fake-bin"
CALL_LOG="$TMP/tool-calls.log"
mkdir -p "$FAKE_BIN"
cat >"$FAKE_BIN/codesign" <<'EOF'
#!/usr/bin/env bash
printf 'codesign %s\n' "$*" >>"$FAKE_CALL_LOG"
exit 0
EOF
cat >"$FAKE_BIN/spctl" <<'EOF'
#!/usr/bin/env bash
printf 'spctl %s\n' "$*" >>"$FAKE_CALL_LOG"
exit 0
EOF
cat >"$FAKE_BIN/xcrun" <<'EOF'
#!/usr/bin/env bash
printf 'xcrun %s\n' "$*" >>"$FAKE_CALL_LOG"
if [ "$1" = notarytool ] && [ "$2" = submit ]; then
    printf '{"id":"00000000-1111-2222-3333-444444444444","status":"In Progress"}\n'
    exit 0
fi
if [ "$1" = notarytool ] && [ "$2" = info ]; then
    printf '{"id":"00000000-1111-2222-3333-444444444444","status":"%s"}\n' "${FAKE_NOTARY_STATUS:-In Progress}"
    exit 0
fi
if [ "$1" = stapler ]; then
    exit 0
fi
echo "unexpected fake xcrun invocation: $*" >&2
exit 1
EOF
chmod 0755 "$FAKE_BIN"/*

RELEASE_DIR="$TMP/Yappatron-1.0.0-1-macos-arm64"
APP="$RELEASE_DIR/Yappatron.app"
ARCHIVE="$RELEASE_DIR/$(basename "$RELEASE_DIR")-pre-notarization.zip"
mkdir -p "$APP/Contents/MacOS"
printf '#!/bin/sh\nexit 0\n' >"$APP/Contents/MacOS/Yappatron"
chmod 0755 "$APP/Contents/MacOS/Yappatron"
/usr/bin/ditto -c -k --keepParent "$APP" "$ARCHIVE"
ARCHIVE_SHA="$(shasum -a 256 "$ARCHIVE" | awk '{print $1}')"
cat >"$RELEASE_DIR/release-metadata.json" <<EOF
{
  "schemaVersion": 1,
  "notarized": false,
  "preNotarizationZipSha256": "$ARCHIVE_SHA"
}
EOF

TEST_ENV=(
    env
    PATH="$FAKE_BIN:$PATH"
    FAKE_CALL_LOG="$CALL_LOG"
    YAPPATRON_NOTARY_KEYCHAIN_PROFILE=test-profile
)
"${TEST_ENV[@]}" "$SUBMIT_SCRIPT" "$RELEASE_DIR" >/dev/null
python3 - "$RELEASE_DIR" <<'PY'
import json, pathlib, sys
root = pathlib.Path(sys.argv[1])
state = json.loads((root / "notary-submit-state.json").read_text())
receipt = json.loads((root / "notary-submit.json").read_text())
assert state["state"] == "submitted"
assert state["submissionId"] == receipt["id"]
assert (root / "notary-submission-id.txt").read_text().strip() == receipt["id"]
PY

# A durable claim or receipt must prevent a second remote submission.
expect_exit 73 "${TEST_ENV[@]}" "$SUBMIT_SCRIPT" "$RELEASE_DIR"
test "$(grep -c '^xcrun notarytool submit ' "$CALL_LOG")" = 1

# One in-progress check must neither wait nor staple.
expect_exit 2 "${TEST_ENV[@]}" "$FINISH_SCRIPT" "$RELEASE_DIR"
test ! -e "$RELEASE_DIR/$(basename "$RELEASE_DIR").zip"
test "$(grep -c '^xcrun stapler ' "$CALL_LOG" || true)" = 0

# A rejected status must fail closed without a final archive.
expect_exit 69 env \
    PATH="$FAKE_BIN:$PATH" \
    FAKE_CALL_LOG="$CALL_LOG" \
    FAKE_NOTARY_STATUS=Invalid \
    YAPPATRON_NOTARY_KEYCHAIN_PROFILE=test-profile \
    "$FINISH_SCRIPT" "$RELEASE_DIR"
test ! -e "$RELEASE_DIR/$(basename "$RELEASE_DIR").zip"
test "$(grep -c '^xcrun stapler ' "$CALL_LOG" || true)" = 0

# Only Accepted may staple, Gatekeeper-check, and create the final archive.
env \
    PATH="$FAKE_BIN:$PATH" \
    FAKE_CALL_LOG="$CALL_LOG" \
    FAKE_NOTARY_STATUS=Accepted \
    YAPPATRON_NOTARY_KEYCHAIN_PROFILE=test-profile \
    "$FINISH_SCRIPT" "$RELEASE_DIR" >/dev/null
FINAL_ARCHIVE="$RELEASE_DIR/$(basename "$RELEASE_DIR").zip"
test -f "$FINAL_ARCHIVE"
(
    cd "$RELEASE_DIR"
    shasum -a 256 -c SHA256SUMS >/dev/null
)
python3 - "$RELEASE_DIR/release-metadata.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as handle:
    metadata = json.load(handle)
assert metadata["notarized"] is True
assert len(metadata["finalArchiveSha256"]) == 64
PY
test "$(grep -c '^xcrun notarytool submit ' "$CALL_LOG")" = 1
test "$(grep -c '^xcrun notarytool info ' "$CALL_LOG")" = 3
test "$(grep -c '^xcrun stapler ' "$CALL_LOG")" = 2
test "$(grep -c '^spctl ' "$CALL_LOG")" = 1

printf 'PASS release pipeline: fail-closed signing inputs, durable single submission, one-shot reconciliation, rejected-state containment, and accepted-only stapling\n'
