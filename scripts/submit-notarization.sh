#!/usr/bin/env bash
# Submit one exact signed Yappatron archive to Apple without waiting or polling.

set -euo pipefail

json_get() {
    python3 - "$1" "$2" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as handle:
    value = json.load(handle)[sys.argv[2]]
if isinstance(value, bool):
    print("true" if value else "false")
else:
    print(value)
PY
}

json_validate() {
    python3 -m json.tool "$1" >/dev/null
}

usage() {
    cat <<'EOF'
Usage:
  YAPPATRON_NOTARY_KEYCHAIN_PROFILE=tinyfat-notary \
  ./scripts/submit-notarization.sh build/distribution/Yappatron-…

This is an external Apple submission. Run it only with exact authorization.
It submits once, records the submission receipt, and exits without polling.
EOF
}

if [ "${1:-}" = "--help" ] || [ "${1:-}" = "-h" ]; then
    usage
    exit 0
fi
if [ "$#" -ne 1 ]; then
    usage >&2
    exit 64
fi

RELEASE_DIR="$(cd "$1" 2>/dev/null && pwd)" || {
    echo "Error: release directory does not exist." >&2
    exit 66
}
PROFILE="${YAPPATRON_NOTARY_KEYCHAIN_PROFILE:-}"
METADATA="$RELEASE_DIR/release-metadata.json"
SUBMIT_STATE="$RELEASE_DIR/notary-submit-state.json"
SUBMIT_RECEIPT="$RELEASE_DIR/notary-submit.json"
SUBMISSION_ID_FILE="$RELEASE_DIR/notary-submission-id.txt"

if [ -z "$PROFILE" ]; then
    echo "Error: YAPPATRON_NOTARY_KEYCHAIN_PROFILE is required." >&2
    exit 64
fi
if [ ! -f "$METADATA" ]; then
    echo "Error: release metadata is missing." >&2
    exit 66
fi
if [ -e "$SUBMIT_STATE" ] || [ -e "$SUBMIT_RECEIPT" ] || [ -e "$SUBMISSION_ID_FILE" ]; then
    echo "Error: this release already has a notarization submission claim or receipt; refusing a duplicate." >&2
    exit 73
fi

LABEL="$(basename "$RELEASE_DIR")"
ARCHIVE="$RELEASE_DIR/${LABEL}-pre-notarization.zip"
APP_BUNDLE="$RELEASE_DIR/Yappatron.app"
if [ ! -f "$ARCHIVE" ] || [ ! -d "$APP_BUNDLE" ]; then
    echo "Error: signed app or pre-notarization archive is missing." >&2
    exit 66
fi

EXPECTED_SHA="$(json_get "$METADATA" preNotarizationZipSha256)"
ACTUAL_SHA="$(shasum -a 256 "$ARCHIVE" | awk '{print $1}')"
if [ "$EXPECTED_SHA" != "$ACTUAL_SHA" ]; then
    echo "Error: archive hash no longer matches its frozen release metadata." >&2
    exit 65
fi
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

# Persist the intent before the external request. If the process loses the
# response after Apple accepts it, this claim prevents an unsafe blind retry;
# reconcile notarization history instead.
STARTED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
TMP_STATE="$SUBMIT_STATE.tmp.$$"
cat >"$TMP_STATE" <<EOF
{
  "schemaVersion": 1,
  "state": "submitting",
  "startedAt": "$STARTED_AT",
  "archiveSha256": "$ACTUAL_SHA"
}
EOF
json_validate "$TMP_STATE"
chmod 0600 "$TMP_STATE"
mv "$TMP_STATE" "$SUBMIT_STATE"

TMP_RECEIPT="$SUBMIT_RECEIPT.tmp.$$"
trap 'rm -f "$TMP_RECEIPT" "$TMP_STATE"' EXIT
xcrun notarytool submit \
    "$ARCHIVE" \
    --keychain-profile "$PROFILE" \
    --output-format json >"$TMP_RECEIPT"
json_validate "$TMP_RECEIPT"
SUBMISSION_ID="$(json_get "$TMP_RECEIPT" id)"
if [ -z "$SUBMISSION_ID" ]; then
    echo "Error: Apple returned no notarization submission identifier." >&2
    exit 69
fi
chmod 0600 "$TMP_RECEIPT"
mv "$TMP_RECEIPT" "$SUBMIT_RECEIPT"
printf '%s\n' "$SUBMISSION_ID" >"$SUBMISSION_ID_FILE"
chmod 0600 "$SUBMISSION_ID_FILE"

STATUS="$(json_get "$SUBMIT_RECEIPT" status 2>/dev/null || printf 'Submitted')"
RECORDED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
TMP_STATE="$SUBMIT_STATE.tmp.$$"
cat >"$TMP_STATE" <<EOF
{
  "schemaVersion": 1,
  "state": "submitted",
  "startedAt": "$STARTED_AT",
  "recordedAt": "$RECORDED_AT",
  "archiveSha256": "$ACTUAL_SHA",
  "submissionId": "$SUBMISSION_ID",
  "status": "$STATUS"
}
EOF
json_validate "$TMP_STATE"
chmod 0600 "$TMP_STATE"
mv "$TMP_STATE" "$SUBMIT_STATE"
trap - EXIT

printf 'Apple notarization submission recorded with status: %s\n' "$STATUS"
printf 'Run one later reconciliation (no loop): YAPPATRON_NOTARY_KEYCHAIN_PROFILE=… %s/finish-notarization.sh %q\n' "$(cd "$(dirname "$0")" && pwd)" "$RELEASE_DIR"
