#!/usr/bin/env bash
set -Eeuo pipefail
umask 077

fail() {
    printf 'ERROR: %s\n' "$*" >&2
    exit 1
}

[[ $# == 4 ]] || fail \
    'Usage: upgrade-services.sh ROOT TRANSACTION SERVICE_DRIVER HEALTH_DRIVER'

ROOT=$(realpath -e "$1")
TX=$(realpath -e "$2")
SERVICE=$(realpath -e "$3")
HEALTH=$(realpath -e "$4")

[[ "$ROOT" != / ]] ||
    fail 'Live production execution is disabled'

HERE=$(cd "$(dirname "$0")" && pwd)
FILES="$HERE/upgrade-files.sh"

exec 9>"$TX/operation.lock"
flock -n 9 || fail 'Upgrade already running'

MAIN=netatmo-local.service
APPLE=netatmo-welcome-apple.service

CHANGED=0

rollback() {
    local rc=$1

    trap - EXIT INT TERM
    set +e

    if [[ "$CHANGED" == 1 ]]; then
        echo "ROLLBACK: Restoring previous release"

        "$SERVICE" stop "$APPLE"
        "$SERVICE" stop "$MAIN"

        if ! "$FILES" rollback "$ROOT" "$TX"; then
            echo "CRITICAL: File rollback failed" >&2
            exit 70
        fi

        if "$SERVICE" start "$MAIN" &&
           "$SERVICE" start "$APPLE" &&
           "$HEALTH" restored; then

            echo "PASS: Automatic rollback completed"
            echo restored > "$TX/status"
        else
            echo "CRITICAL: Restored services failed validation" >&2
            echo rollback-failed > "$TX/status"
            exit 71
        fi
    fi

    exit "$rc"
}

trap 'rollback $?' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

echo "=== PREFLIGHT ==="

"$SERVICE" is-active "$MAIN"
"$SERVICE" is-active "$APPLE"
"$HEALTH" baseline

"$FILES" prepare "$ROOT" "$TX"

echo prepared > "$TX/status"

# Arm rollback before changing service state.
CHANGED=1

echo "=== STOP SERVICES ==="

"$SERVICE" stop "$APPLE"
"$SERVICE" stop "$MAIN"

echo replacing > "$TX/status"

echo "=== REPLACE COMPONENTS ==="

"$FILES" apply "$ROOT" "$TX"

echo starting > "$TX/status"

echo "=== START SERVICES ==="

"$SERVICE" start "$MAIN"
"$SERVICE" start "$APPLE"

echo validating > "$TX/status"

echo "=== VALIDATE SERVICES ==="

"$SERVICE" is-active "$MAIN"
"$SERVICE" is-active "$APPLE"
"$HEALTH" upgraded

echo committed > "$TX/status"

CHANGED=0
trap - EXIT INT TERM

echo "PASS: Upgrade committed"
