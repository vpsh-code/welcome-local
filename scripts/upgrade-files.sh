#!/usr/bin/env bash
# Internal transaction engine. Does not manage systemd services.
set -euo pipefail
umask 077

fail() {
    printf 'ERROR: %s\n' "$*" >&2
    exit 1
}

[[ $# == 3 ]] || fail \
    'Usage: upgrade-files.sh prepare|apply|rollback ROOT TRANSACTION'

ACTION="$1"
ROOT=$(realpath -e "$2")
TX=$(realpath -e "$3")

[[ "$ROOT" != / ]] || fail \
    'Live root operation not enabled in this validation build'

[[ -d "$TX/candidate" ]] || fail 'Candidate missing'

PATHS=(
    opt/netatmo-local/go2rtc
    opt/netatmo-local/libdeep_filter_ladspa.so
    opt/netatmo-welcome-apple/go2rtc
)

SOURCES=(
    go2rtc
    libdeep_filter_ladspa.so
    go2rtc
)

atomic_replace() {
    local source="$1" target="$2" tmp

    tmp=$(mktemp "$(dirname "$target")/.upgrade.XXXXXXXX")

    if ! cp --preserve=mode,ownership,timestamps \
        "$source" "$tmp"; then
        rm -f "$tmp"
        return 1
    fi

    mv -fT "$tmp" "$target"
}

case "$ACTION" in
    prepare)
        [[ ! -e "$TX/prepared" ]] || fail 'Already prepared'

        mkdir -p "$TX/previous" "$TX/next"

        for i in "${!PATHS[@]}"; do
            path="${PATHS[$i]}"
            source="${SOURCES[$i]}"
            target="$ROOT/$path"

            [[ -f "$target" && ! -L "$target" ]] ||
                fail "Invalid target: $path"

            [[ -f "$TX/candidate/$source" ]] ||
                fail "Missing candidate: $source"

            mkdir -p \
                "$TX/previous/$(dirname "$path")" \
                "$TX/next/$(dirname "$path")"

            cp -a "$target" "$TX/previous/$path"
            cp -a "$target" "$TX/next/$path"

            # Retain original target ownership and permissions.
            cat "$TX/candidate/$source" > "$TX/next/$path"

            cmp -s \
                "$TX/candidate/$source" \
                "$TX/next/$path"
        done

        (
            cd "$TX/previous"
            sha256sum "${PATHS[@]}"
        ) > "$TX/previous.sha256"

        (
            cd "$TX/next"
            sha256sum "${PATHS[@]}"
        ) > "$TX/next.sha256"

        touch "$TX/prepared"
        echo "PASS: Transaction prepared"
        ;;

    apply)
        [[ -f "$TX/prepared" ]] || fail 'Not prepared'

        (
            cd "$TX/next"
            sha256sum --strict -c "$TX/next.sha256"
        )

        for path in "${PATHS[@]}"; do
            atomic_replace "$TX/next/$path" "$ROOT/$path"
        done

        (
            cd "$ROOT"
            sha256sum --strict -c "$TX/next.sha256"
        )

        touch "$TX/applied"
        echo "PASS: All component files replaced"
        ;;

    rollback)
        [[ -f "$TX/prepared" ]] || fail 'Not prepared'

        (
            cd "$TX/previous"
            sha256sum --strict -c "$TX/previous.sha256"
        )

        for path in "${PATHS[@]}"; do
            atomic_replace "$TX/previous/$path" "$ROOT/$path"
        done

        (
            cd "$ROOT"
            sha256sum --strict -c "$TX/previous.sha256"
        )

        rm -f "$TX/applied"
        touch "$TX/rolled-back"

        echo "PASS: All original component files restored"
        ;;

    *)
        fail 'Unknown transaction operation'
        ;;
esac
