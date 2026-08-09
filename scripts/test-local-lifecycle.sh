#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
RUN_DEV="$PROJECT_ROOT/scripts/run-dev.sh"
APP_SOURCE="$PROJECT_ROOT/packages/app/Yappatron/Sources/YappatronApp.swift"
LIFECYCLE_SOURCE="$PROJECT_ROOT/packages/app/Yappatron/Sources/ApplicationLifecyclePlan.swift"

if grep -Fq 'launchctl submit' "$RUN_DEV" "$APP_SOURCE" "$LIFECYCLE_SOURCE"; then
    echo "Error: a keepalive-prone launchctl submit path remains." >&2
    exit 1
fi

grep -Fq 'launchctl remove "$LOCAL_JOB_LABEL"' "$RUN_DEV"
grep -Fq 'open -na "$bundle_path"' "$RUN_DEV"
grep -Fq 'applicationShouldTerminate' "$APP_SOURCE"
grep -Fq 'ApplicationLifecyclePlan.removeLegacyRelaunchJob' "$APP_SOURCE"
grep -Fq '/usr/bin/open -na' "$LIFECYCLE_SOURCE"

if grep -Fq 'osascript' "$RUN_DEV"; then
    echo "Error: the local installer still depends on UI scripting to stop Yappatron." >&2
    exit 1
fi

python3 - "$RUN_DEV" <<'PY'
from pathlib import Path
import sys
text = Path(sys.argv[1]).read_text()
start = text.index("stop_running_yappatron()")
end = text.index("\n}\n", start)
body = text[start:end]
remove = body.index('launchctl remove "$LOCAL_JOB_LABEL"')
process_check = body.index('pgrep -x Yappatron')
if remove > process_check:
    raise SystemExit("legacy launch job must be removed before checking the process")
PY

echo "Local lifecycle checks passed."
