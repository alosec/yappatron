#!/usr/bin/env bash
# Reconcile one Yappatron notarization submission and staple only if accepted.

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
  ./scripts/finish-notarization.sh build/distribution/Yappatron-…

This performs one status check. If Apple still reports In Progress, it exits
without waiting, polling, stapling, or changing the app.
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
SUBMIT_STATE="$RELEASE_DIR/notary-submit-state.json"
SUBMIT_RECEIPT="$RELEASE_DIR/notary-submit.json"
INFO_RECEIPT="$RELEASE_DIR/notary-info.json"
METADATA="$RELEASE_DIR/release-metadata.json"
APP_BUNDLE="$RELEASE_DIR/Yappatron.app"
LABEL="$(basename "$RELEASE_DIR")"
FINAL_ARCHIVE="$RELEASE_DIR/${LABEL}.zip"
CHECKSUMS="$RELEASE_DIR/SHA256SUMS"

if [ -z "$PROFILE" ]; then
    echo "Error: YAPPATRON_NOTARY_KEYCHAIN_PROFILE is required." >&2
    exit 64
fi
if [ ! -f "$SUBMIT_STATE" ] || [ ! -f "$SUBMIT_RECEIPT" ] || [ ! -f "$RELEASE_DIR/notary-submission-id.txt" ] || [ ! -f "$METADATA" ] || [ ! -d "$APP_BUNDLE" ]; then
    echo "Error: notarization claim, submission receipt, metadata, or app bundle is missing." >&2
    exit 66
fi
if [ -e "$FINAL_ARCHIVE" ]; then
    echo "Error: final notarized archive already exists; refusing to overwrite it." >&2
    exit 73
fi

SUBMISSION_ID="$(json_get "$SUBMIT_RECEIPT" id)"
STATE_ID="$(json_get "$SUBMIT_STATE" submissionId)"
FILE_ID="$(tr -d '\r\n' <"$RELEASE_DIR/notary-submission-id.txt")"
STATE_KIND="$(json_get "$SUBMIT_STATE" state)"
if [ "$STATE_KIND" != "submitted" ] || [ "$SUBMISSION_ID" != "$STATE_ID" ] || [ "$SUBMISSION_ID" != "$FILE_ID" ]; then
    echo "Error: notarization submission identities do not reconcile." >&2
    exit 65
fi
TMP_INFO="$INFO_RECEIPT.tmp.$$"
trap 'rm -f "$TMP_INFO"' EXIT
xcrun notarytool info \
    "$SUBMISSION_ID" \
    --keychain-profile "$PROFILE" \
    --output-format json >"$TMP_INFO"
json_validate "$TMP_INFO"
STATUS="$(json_get "$TMP_INFO" status)"
chmod 0600 "$TMP_INFO"
mv "$TMP_INFO" "$INFO_RECEIPT"
trap - EXIT

case "$STATUS" in
    "In Progress")
        echo "Apple notarization is still in progress. No app or archive was changed."
        exit 2
        ;;
    "Accepted")
        ;;
    *)
        echo "Error: Apple notarization did not pass (status: $STATUS)." >&2
        echo "Inspect the recorded receipt and retrieve Apple's log before any retry." >&2
        exit 69
        ;;
esac

codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"
xcrun stapler staple "$APP_BUNDLE"
xcrun stapler validate "$APP_BUNDLE"
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"
spctl --assess --type execute --verbose=4 "$APP_BUNDLE"

ditto -c -k --keepParent "$APP_BUNDLE" "$FINAL_ARCHIVE"
FINAL_SHA="$(shasum -a 256 "$FINAL_ARCHIVE" | awk '{print $1}')"
TMP_METADATA="$METADATA.tmp.$$"
python3 - "$METADATA" "$TMP_METADATA" "$FINAL_SHA" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as handle:
    metadata = json.load(handle)
metadata["notarized"] = True
metadata["finalArchiveSha256"] = sys.argv[3]
with open(sys.argv[2], "w", encoding="utf-8") as handle:
    json.dump(metadata, handle, indent=2, sort_keys=True)
    handle.write("\n")
PY
json_validate "$TMP_METADATA"
chmod 0600 "$TMP_METADATA"
mv "$TMP_METADATA" "$METADATA"
(
    cd "$RELEASE_DIR"
    shasum -a 256 \
        "$(basename "$FINAL_ARCHIVE")" \
        release-metadata.json \
        notary-submit-state.json \
        notary-submit.json \
        notary-submission-id.txt \
        notary-info.json >"$(basename "$CHECKSUMS")"
)
chmod 0600 "$INFO_RECEIPT" "$CHECKSUMS"

printf 'Yappatron is Developer ID-signed, notarized, stapled, and Gatekeeper-accepted:\n  %s\n' "$FINAL_ARCHIVE"
