#!/usr/bin/env bash
set -uo pipefail

package=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd) || exit 1
updater="$package/oscam-cccamd-emu803-patch-updater.sh"
standard_patch="$package/oscam-cccam.patch"
emu_patch="$package/oscam-cccam-emu-r12049-802.patch"
[[ -f $updater && -f $standard_patch && -f $emu_patch ]] || exit 1
work=$(mktemp -d -- "${1:-$HOME}/oscam-live-quellen.XXXXXXXX") || exit 1
summary="$work/ZUSAMMENFASSUNG.tsv"
printf 'Prüfung\tErgebnis\tExitcode\n' > "$summary" || exit 1
printf 'Ergebnisordner: %s\n' "$work"
failed=0

run() {
    local name=$1 rc
    shift
    printf '\n=== %s ===\n' "$name"
    "$@" 2>&1 | tee "$work/$name.log"
    rc=$?
    if (( rc == 0 )); then
        printf '%s\tPASS\t0\n' "$name" >> "$summary" || failed=1
    else
        printf '%s\tFAIL\t%s\n' "$name" "$rc" >> "$summary"
        failed=1
    fi
}

expect_field() {
    local directory=$1 field=$2 value=$3
    if ! grep -Fx -- "$field"$'\t'"$value" "$directory/quellstand.tsv"; then
        printf 'Erwarteter Eintrag fehlt: %s = %s (%s)\n' "$field" "$value" "$directory" >&2
        return 1
    fi
}

streamboard() {
    bash "$updater" source --source standard --require-primary --output "$work/streamboard" &&
        expect_field "$work/streamboard" Quelle https://git.streamboard.tv/common/oscam.git &&
        expect_field "$work/streamboard" CCcam-Status fehlt &&
        bash "$updater" check --git "$work/streamboard/source" --patch "$standard_patch"
}

fallback() {
    env GIT_CONFIG_COUNT=1 \
        GIT_CONFIG_KEY_0="url.file://$work/streamboard-ausfall.insteadOf" \
        GIT_CONFIG_VALUE_0=https://git.streamboard.tv/common/oscam.git \
        bash "$updater" source --source standard --output "$work/speedy-fallback" &&
        expect_field "$work/speedy-fallback" Quelle https://github.com/speedy005/oscam.git &&
        expect_field "$work/speedy-fallback" CCcam-Status fehlt &&
        bash "$updater" check --git "$work/speedy-fallback/source" --patch "$standard_patch"
}

oscam_mirror() {
    bash "$updater" source --source emu-patch --output "$work/oscam-mirror" &&
        expect_field "$work/oscam-mirror" EMU-Patch-Quelle https://github.com/oscam-mirror/oscam-emu-patch &&
        expect_field "$work/oscam-mirror" OSCam-Revision r12049 &&
        expect_field "$work/oscam-mirror" EMU-Version 802 &&
        expect_field "$work/oscam-mirror" CCcam-Status fehlt &&
        bash "$updater" check --git "$work/oscam-mirror/source" --patch "$emu_patch"
}

speedy_emu() {
    local variant=$1 directory="$work/speedy-emu-$1"
    bash "$updater" source --source "emu-$variant" --output "$directory" &&
        expect_field "$directory" Quelle https://github.com/speedy005/Oscam-emu &&
        expect_field "$directory" EMU-Version "$variant" &&
        expect_field "$directory" CCcam-Status vollstaendig &&
        bash "$updater" check --git "$directory/source"
}

run streamboard streamboard
run speedy-fallback fallback
run oscam-mirror oscam_mirror
run speedy-emu-802 speedy_emu 802
run speedy-emu-803 speedy_emu 803

cat -- "$summary"
(
    cd -- "$work" || exit 1
    shopt -s nullglob
    sha256sum -- ./*.log ./*.tsv ./*/quellstand.tsv ./*/cccam-status.log > SHA256SUMS &&
        sha256sum --strict -c SHA256SUMS
) || failed=1
printf 'Ergebnisordner: %s\nGesamt-Exitcode: %s\n' "$work" "$failed"
exit "$failed"
