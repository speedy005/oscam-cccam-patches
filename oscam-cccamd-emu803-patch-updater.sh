#!/usr/bin/env bash
# Check, regenerate and apply standalone CCcam patches using local Git commits.
set -euo pipefail

usage() {
    cat <<'HELP'
Usage:
  oscam-cccamd-emu803-patch-updater.sh source --source standard|emu-patch|emu-802|emu-803
                                     --output DIRECTORY [--revision rNUMBER] [--commit SHA1]
                                     [--patch-commit SHA1] [--require-primary]
  oscam-cccamd-emu803-patch-updater.sh check --git REPOSITORY [--patch FILE] [--ref REF]
  oscam-cccamd-emu803-patch-updater.sh apply --git REPOSITORY --patch FILE --output DIRECTORY
                                    [--ref REF] [--build standard|aio|ssl|all] [--jobs N]
  oscam-cccamd-emu803-patch-updater.sh rollback --output DIRECTORY
  oscam-cccamd-emu803-patch-updater.sh regenerate --git REPOSITORY --patch FILE
                                         [--ref REF] [--base OLD_REF] [--output FILE]

Choose the standard patch for OSCam and the EMU patch for a separate, existing
OSCam-EMU source. EMU patches must declare the exact EMU version (802 or 803)
and the base tree. The tool only regenerates CCcam extensions. For regenerate,
the original commit or tree must be in the local target history. Use --base
to select a matching ancestor explicitly. The known legacy r12034 standard
patch can also use the bundled Git preimages.
The given patch is replaced unless --output names another file. Git conflicts
abort without replacing any file.
An existing destination is backed up and checksummed before replacement.
Verified complete integrations are reported as a successful no-op.
Partial or modified integrations stop with a diagnostic.

For source, remote commits are verified and checked out in DIRECTORY/source.
For the other commands, the repository is read locally. HEAD is the default revision. The working tree
and uncommitted files are never used. DIRECTORY must be new and its parent
must exist. The result is written to DIRECTORY/source, with an original
archive in DIRECTORY/.cccam-manager. Rollback restores source from that
archive and retains the previous tree in .cccam-manager/before-rollback.
An optional build runs in a separate copy and records logs and binaries
in DIRECTORY/builds. A conflict or failed build leaves DIRECTORY absent.
HELP
}

die() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

source_advertisement() {
    local listing selected=$2 code
    listing=$(timeout 45s git -c http.followRedirects=initial ls-remote --exit-code --symref "$1" "$selected") || {
        code=$?
        [[ $code != 2 ]] || die "Quellreferenz fehlt bei $1"
        return 1
    }
    if [[ $selected == HEAD ]]; then
        advertised_ref=$(awk '$1 == "ref:" && $3 == "HEAD" {print $2}' <<<"$listing")
    else
        advertised_ref=$selected
    fi
    advertised_commit=$(awk -v ref="$selected" '$2 == ref && NF == 2 {print $1}' <<<"$listing")
    [[ $advertised_ref == refs/heads/* && $advertised_commit =~ ^[0-9a-f]{40}$ ]] &&
        git check-ref-format "$advertised_ref" || die "Ungültige Git-Referenz von $1"
}

source_fetch() {
    local destination=$1 url=$2 remote_ref=$3 first_ref first_commit actual diagnostics code
    git init -q --object-format=sha1 "$destination" || die "Git-Initialisierung fehlgeschlagen"
    source_advertisement "$url" "$remote_ref" || return 1
    first_ref=$advertised_ref
    first_commit=$advertised_commit
    timeout 240s git -C "$destination" -c fetch.fsckObjects=true -c http.followRedirects=initial         fetch -q --no-tags "$url" "+$first_ref:refs/heads/cccam-source" || return 1
    actual=$(git -C "$destination" rev-parse --verify 'refs/heads/cccam-source^{commit}') ||
        die "Bezogene Referenz enthält keinen Commit"
    [[ $actual == "$first_commit" ]] || die "Quellbranch änderte sich beim Abruf"
    source_advertisement "$url" "$remote_ref" || die "Quellbranch nach dem Abruf nicht erneut verifizierbar"
    [[ $advertised_commit == "$first_commit" && $advertised_ref == "$first_ref" ]] ||
        die "Quellbranch änderte sich beim Abruf"
}

source_revision() {
    git -C "$1" show "$2:globals.h" | awk '
        $1=="#define" && $2=="CS_VERSION" {gsub(/"/,"",$3); n=split($3,part,"-"); rev=part[n]}
        $1=="#define" && $2=="CS_SVN_VERSION" {gsub(/"/,"",$3); svn=$3}
        END {if(rev !~ /^r?[0-9]+$/) rev=svn; sub(/^r/,"",rev); if(rev ~ /^[0-9]+$/) print rev}'
}

source_exact_preimages() {
    local entry path index_file=$3
    rm -f -- "$index_file"
    git -C "$1" apply --build-fake-ancestor="$index_file" "$2" || return 1
    GIT_INDEX_FILE="$index_file" git -C "$1" ls-files --stage -z > "$index_file.entries" || return 1
    while IFS= read -r -d '' entry; do
        path=${entry#*$'\t'}
        printf "%s\0" "$entry" > "$index_file.expected"
        git -C "$1" --literal-pathspecs ls-files --stage -z -- "$path" > "$index_file.actual" || return 1
        cmp -s -- "$index_file.expected" "$index_file.actual" || return 1
    done < "$index_file.entries"
}

source_command() (
    local kind= destination= want_revision= want_commit= want_patch_commit= output parent stage
    local primary=https://git.streamboard.tv/common/oscam.git fallback=https://github.com/speedy005/oscam.git
    local emu_url=https://github.com/speedy005/Oscam-emu patch_url=https://github.com/oscam-mirror/oscam-emu-patch
    local url remote_ref=HEAD advertised_ref advertised_commit fetched_ref fetched_commit
    local repo patch_repo patch_commit= patch_tree= patch_sha= patch_file revision commit tree stock_commit candidate
    local emu= status status_code=0 status_log advertised_revision= require_primary=0
    while (($#)); do
        case "$1" in
            -h|--help) usage; exit 0 ;;
            --require-primary) require_primary=1; shift ;;
            --source|--output|--revision|--commit|--patch-commit)
                (($# >= 2)) && [[ -n $2 && $2 != --* ]] || die "Fehlender Wert für $1"
                case "$1" in
                    --source) kind=$2 ;;
                    --output) destination=$2 ;;
                    --revision) want_revision=${2#r} ;;
                    --commit) want_commit=$2 ;;
                    --patch-commit) want_patch_commit=$2 ;;
                esac
                shift 2 ;;
            *) die "Unbekannte Option für source: $1" ;;
        esac
    done
    case "$kind" in
        standard|emu-patch) url=$primary ;;
        emu-802|emu-803) url=$emu_url; remote_ref="refs/heads/$kind" ;;
        *) die "--source verlangt standard, emu-patch, emu-802 oder emu-803" ;;
    esac
    [[ $require_primary == 0 || $url == "$primary" ]] || die "--require-primary ist nur mit standard oder emu-patch möglich"
    [[ -z $want_revision || $want_revision =~ ^[0-9]+$ ]] || die "Ungültige Revision"
    [[ -z $want_commit || $want_commit =~ ^[0-9a-f]{40}$ ]] || die "Vollständiger Commit-Hash erforderlich"
    [[ -z $want_patch_commit || ( $kind == emu-patch && $want_patch_commit =~ ^[0-9a-f]{40}$ ) ]] ||
        die "--patch-commit verlangt die Quelle emu-patch und einen vollständigen Commit-Hash"
    [[ -n $destination ]] || die "--output fehlt"
    destination=${destination%/}
    parent=$(realpath -e -- "$(dirname -- "$destination")") || die "Übergeordneter Ausgabeordner fehlt"
    output="$parent/$(basename -- "$destination")"
    [[ ! -e $output && ! -L $output ]] || die "Ausgabeordner existiert bereits"
    umask 077
    stage=$(mktemp -d -- "$parent/.cccam-source.XXXXXXXX")
    trap 'rm -rf -- "$stage"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    export GIT_TERMINAL_PROMPT=0
    repo="$stage/result/source"
    mkdir -- "$stage/result"
    if ! source_fetch "$repo" "$url" "$remote_ref"; then
        [[ $url == "$primary" && $require_primary == 0 ]] || die "Quellabruf fehlgeschlagen: $url"
        printf 'Streamboard-Abruf fehlgeschlagen. GitHub-Mirror wird verwendet.\n' >&2
        url=$fallback
        rm -rf -- "$repo"
        source_fetch "$repo" "$url" "$remote_ref" || die "Abruf vom GitHub-Mirror fehlgeschlagen"
    fi
    fetched_ref=$advertised_ref
    fetched_commit=$advertised_commit
    commit=${want_commit:-$fetched_commit}
    [[ $(git -C "$repo" cat-file -t "$commit" 2>/dev/null) == commit ]] &&
        git -C "$repo" merge-base --is-ancestor "$commit" "$fetched_commit" ||
        die "Commit liegt nicht im verifizierten Branch: $commit"
    if [[ $kind == emu-patch ]]; then
        patch_repo="$stage/patch-repo"
        source_fetch "$patch_repo" "$patch_url" refs/heads/master || die "EMU-Patch-Abruf fehlgeschlagen"
        patch_commit=${want_patch_commit:-$advertised_commit}
        [[ $(git -C "$patch_repo" cat-file -t "$patch_commit" 2>/dev/null) == commit ]] &&
            git -C "$patch_repo" merge-base --is-ancestor "$patch_commit" "$advertised_commit" ||
            die "EMU-Patch-Commit liegt nicht im verifizierten Branch"
        patch_tree=$(git -C "$patch_repo" rev-parse "$patch_commit^{tree}")
        patch_file="$stage/oscam-emu.patch"
        git -C "$patch_repo" cat-file blob "$patch_commit:oscam-emu.patch" > "$patch_file" ||
            die "oscam-emu.patch fehlt im EMU-Patchrepository"
        patch_sha=$(sha256sum -- "$patch_file")
        patch_sha=${patch_sha%% *}
        advertised_revision=$(awk '
            /^diff --git a\/globals\.h b\/globals\.h$/ {inside=1; next}
            /^diff --git / {inside=0}
            inside && /^[ -]#define[[:space:]]+CS_VERSION[[:space:]]+"[^"]+-r?[0-9]+"/ {
                value=$0; sub(/^.*-/,"",value); sub(/^r/,"",value); sub(/".*/,"",value); print value
            }' "$patch_file" | sort -u)
        [[ -z $advertised_revision || $advertised_revision =~ ^[0-9]+$ ]] ||
            die "Mehrdeutige OSCam-Revision im EMU-Patch"
        [[ -z $want_revision || -z $advertised_revision || $want_revision == "$advertised_revision" ]] ||
            die "Die erwartete Revision stimmt nicht mit dem Kontext des EMU-Patches überein"
        want_revision=${want_revision:-$advertised_revision}
    fi
    if [[ -z $want_commit && -n $want_revision && $(source_revision "$repo" "$commit") != "$want_revision" ]]; then
        commit=
        while IFS= read -r candidate; do
            if [[ $(source_revision "$repo" "$candidate") == "$want_revision" ]]; then
                commit=$candidate
                break
            fi
        done < <(git -C "$repo" log --first-parent --format=%H "$fetched_commit" -- globals.h)
        [[ -n $commit ]] || die "Revision r$want_revision fehlt im verifizierten Branch"
    fi
    revision=$(source_revision "$repo" "$commit") || die "OSCam-Versionsdatei fehlt"
    [[ -n $revision && ( -z $want_revision || $want_revision == "$revision" ) ]] ||
        die "OSCam-Revision stimmt nicht mit der Vorgabe überein"
    stock_commit=$commit
    git -C "$repo" -c core.autocrlf=false -c core.filemode=true checkout -q --detach "$commit"
    if [[ $kind == emu-patch ]]; then
        [[ ! -e $repo/module-emulator.c && ! -e $repo/module-emulator-osemu.h ]] ||
            die "Der EMU-Patch erfordert eine reine OSCam-Basis"
        source_exact_preimages "$repo" "$patch_file" "$stage/preimages.index" &&
            git -C "$repo" apply --index --check --whitespace=nowarn "$patch_file" ||
            die "EMU-Patch passt nicht exakt zu $stock_commit (r$revision)"
        git -C "$repo" apply --index --whitespace=nowarn "$patch_file"
        tree=$(git -C "$repo" write-tree)
        commit=$(git -C "$repo" -c user.name='CCcam Source Tool' -c user.email='cccam-source@localhost'             -c commit.gpgSign=false commit-tree "$tree" -p "$stock_commit" -m "Import OSCam EMU upstream patch $patch_commit" -m "Patch SHA256: $patch_sha")
        git -C "$repo" -c core.autocrlf=false checkout -q --detach "$commit"
        [[ $(source_revision "$repo" "$commit") == "$revision" ]] || die "EMU-Patch ändert die OSCam-Revision"
    fi
    tree=$(git -C "$repo" rev-parse "$commit^{tree}")
    if git -C "$repo" cat-file -e "$commit:module-emulator.c" 2>/dev/null; then
        emu=$(git -C "$repo" show "$commit:module-emulator-osemu.h" |
            awk '$1=="#define" && $2=="EMU_VERSION" {print $3}')
        [[ $emu =~ ^[0-9]+$ ]] || die "EMU-Version nicht eindeutig"
    fi
    case "$kind" in
        standard) [[ -z $emu && ! -e $repo/module-emulator-osemu.h ]] || die "Standardquelle enthält EMU" ;;
        emu-patch) [[ -n $emu ]] || die "EMU fehlt nach Anwendung des Quellpatches" ;;
        *) [[ $emu == "${kind#emu-}" ]] || die "Branch und erkannte EMU-Version stimmen nicht überein" ;;
    esac
    status_log="$stage/result/cccam-status.log"
    bash "${BASH_SOURCE[0]}" check --git "$repo" > "$status_log" 2>&1 || status_code=$?
    if ((status_code == 0)); then
        status=vollstaendig
    elif grep -q '^CCcam-Teilintegration erkannt' "$status_log"; then
        status=teilintegriert
    elif grep -q '^Error: CCcam-Merkmale vorhanden' "$status_log"; then
        status=nicht-verifiziert
    elif grep -q '^Error: Keine CCcam-Integration erkannt' "$status_log"; then
        status=fehlt
        printf "Keine CCcam-Integration vorhanden. Für die Patchprüfung check --patch ausführen.\n" > "$status_log"
    else
        cat -- "$status_log" >&2
        die "CCcam-Status konnte nicht ermittelt werden"
    fi
    {
        printf 'Quelle\t%s\nBranch\t%s\nBranch-HEAD\t%s\n' "$url" "$fetched_ref" "$fetched_commit"
        printf 'OSCam-Revision\tr%s\nQuellcommit\t%s\nErgebniscommit\t%s\nErgebnis-Tree\t%s\n' "$revision" "$stock_commit" "$commit" "$tree"
        printf 'EMU-Version\t%s\nCCcam-Status\t%s\n' "${emu:-keine}" "$status"
        if [[ -n $patch_commit ]]; then
            printf 'EMU-Patch-Quelle\t%s\nEMU-Patch-Commit\t%s\nEMU-Patch-Tree\t%s\nEMU-Patch-SHA256\t%s\n' "$patch_url" "$patch_commit" "$patch_tree" "$patch_sha"
        fi
    } > "$stage/result/quellstand.tsv"
    mv -nT -- "$stage/result" "$output"
    [[ ! -e $stage/result ]] || die "Ausgabeordner wurde zwischenzeitlich angelegt"
    cat -- "$output/quellstand.tsv" "$output/cccam-status.log"
    [[ $status != teilintegriert && $status != nicht-verifiziert ]]
)

action=${1:-help}
case "$action" in
    help|-h|--help) usage; exit 0 ;;
    source) shift; source_command "$@"; exit ;;
    check|apply|rollback|regenerate) shift ;;
    *) usage >&2; die "Unknown command: $action" ;;
esac

repo_arg= patch_arg= output_arg= base_arg= ref=HEAD build=none jobs=2
while (($#)); do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        --git|--patch|--output|--ref|--base|--build|--jobs)
            (($# >= 2)) && [[ -n $2 && $2 != --* ]] || die "Missing value for $1"
            case "$1" in
                --git) repo_arg=$2 ;;
                --patch) patch_arg=$2 ;;
                --output) output_arg=$2 ;;
                --ref) ref=$2 ;;
                --base) base_arg=$2 ;;
                --build) build=$2 ;;
                --jobs) jobs=$2 ;;
            esac
            shift 2 ;;
        *) die "Unknown option: $1" ;;
    esac
done

case "$build" in none|standard|aio|ssl|all) ;; *) die "Unknown build profile: $build" ;; esac
[[ $jobs =~ ^[1-9][0-9]*$ ]] || die "--jobs requires a positive integer"

if [[ $action != regenerate && -n $base_arg ]]; then
    die "--base is only supported by regenerate"
fi

if [[ $action == apply || $action == rollback ]]; then
    [[ -n $output_arg ]] || die "--output is required"
    output_arg=${output_arg%/}
    output_name=$(basename -- "$output_arg")
    [[ $output_name != . && $output_name != .. && $output_name != / ]] ||
        die "Choose a named output directory"
    output_parent=$(realpath -e -- "$(dirname -- "$output_arg")") ||
        die "Output parent does not exist"
    [[ -d $output_parent ]] || die "Output parent is not a directory"
    output="${output_parent%/}/$output_name"
fi

stage=
replacement=
rollback_source=
rollback_saved=
cleanup() {
    local status=$?
    if [[ -n $rollback_source && ! -e $rollback_source && -d $rollback_saved ]]; then
        mv -T -- "$rollback_saved" "$rollback_source" ||
            printf 'Recovery required. Previous tree is at %s\n' "$rollback_saved" >&2
    fi
    if [[ -n $replacement ]]; then
        rm -f -- "$replacement"
    fi
    if [[ -n $stage ]]; then
        rm -rf -- "$stage"
    fi
    return "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
umask 077

marker='oscam-cccam-patch-manager-v1'
if [[ $action == rollback ]]; then
    [[ -z $repo_arg && -z $patch_arg && $ref == HEAD && $build == none && $jobs == 2 ]] ||
        die "rollback accepts --output only"
    [[ -d $output && ! -L $output ]] || die "Managed output directory not found"
    state="$output/.cccam-manager"
    [[ -d $state && ! -L $state && -f $state/format && $(<"$state/format") == "$marker" ]] ||
        die "Output was not created by this manager"
    exec 9<"$state/format"
    flock -n -x 9 || die "Another rollback is active"
    source="$output/source"
    saved="$state/before-rollback"
    [[ ! -L $source && ! -L $saved ]] || die "Unexpected symlink in managed output"
    if [[ -d $saved ]]; then
        [[ ! -e $source ]] || die "This output has already been rolled back"
        # Resume a rollback interrupted after preserving the patched tree.
        rollback_source=$source
        rollback_saved=$saved
    else
        [[ ! -e $saved && -d $source ]] || die "Managed source tree is missing"
    fi
    (cd -- "$state" && sha256sum --status -c original.sha256) ||
        die "Backup checksum failed"
    stage=$(mktemp -d -- "$output/.cccam-restore.XXXXXXXX")
    tar -xf "$state/original.tar" -C "$stage"
    if [[ -z $rollback_saved ]]; then
        rollback_source=$source
        rollback_saved=$saved
        mv -T -- "$source" "$saved"
    fi
    mv -T -- "$stage" "$source"
    stage=
    rollback_source=
    rollback_saved=
    printf 'Restored: %s\nPrevious tree: %s\n' "$source" "$saved"
    exit 0
fi

[[ -n $repo_arg ]] || die "--git is required"
[[ $action == check || -n $patch_arg ]] || die "--patch is required for $action"
if [[ $action == check && ( -n $output_arg || $build != none || $jobs != 2 ) ]]; then
    die "Use apply for output and build options"
fi
repo=$(realpath -e -- "$repo_arg") || die "Git path not found"
[[ -d $repo ]] || die "Invalid Git repository"
patch_file=
if [[ -n $patch_arg ]]; then
    patch_file=$(realpath -e -- "$patch_arg") || die "Patch file not found"
    [[ -f $patch_file && -s $patch_file ]] || die "Invalid or empty patch file"
fi
# Avoid inheriting repository selection from a parent Git invocation.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_PREFIX
repo_root=$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null) ||
    repo_root=$(git -C "$repo" rev-parse --absolute-git-dir) ||
    die "Git repository not found"
repo_root=$(realpath -e -- "$repo_root")
commit=$(git -C "$repo" rev-parse --verify --end-of-options "$ref^{commit}") ||
    die "Cannot resolve Git reference: $ref"

variant_at() {
    if git -C "$repo" cat-file -e "$1:module-emulator.c" 2>/dev/null; then
        printf 'emu\n'
    else
        printf 'standard\n'
    fi
}

read_patch_metadata() {
    local file=$1 line
    patch_base_commit=
    patch_base_tree=
    patch_variant=
    patch_emu_version=
    while IFS= read -r line; do
        case "$line" in
            'diff --git '*) break ;;
            'patch base commit: '*)
                [[ -z $patch_base_commit ]] || die "Duplicate base commit"
                patch_base_commit=${line#patch base commit: }
                [[ $patch_base_commit =~ ^[0-9a-f]{40}$ ]] || die "Invalid base commit" ;;
            'patch base tree: '*)
                [[ -z $patch_base_tree ]] || die "Duplicate base tree"
                patch_base_tree=${line#patch base tree: }
                [[ $patch_base_tree =~ ^[0-9a-f]{40}$ ]] || die "Invalid base tree" ;;
            'patch variant: '*)
                [[ -z $patch_variant ]] || die "Duplicate patch variant"
                patch_variant=${line#patch variant: }
                [[ $patch_variant == standard || $patch_variant == emu ]] || die "Invalid patch variant" ;;
            'patch emu version: '*)
                [[ -z $patch_emu_version ]] || die "Duplicate EMU version"
                patch_emu_version=${line#patch emu version: }
                [[ $patch_emu_version == 802 || $patch_emu_version == 803 ]] ||
                    die "Unsupported patch EMU version" ;;
            'patch source variant:'*)
                die "Combined OSCam/EMU patch: use the separated CCcam extension" ;;
        esac
    done < "$file"
    case "$(basename -- "$patch_arg")" in
        oscam-cccam.patch) expected_variant=standard ;;
        oscam-cccam-emu.patch) expected_variant=emu ;;
        *) expected_variant= ;;
    esac
    if [[ -n $expected_variant && -n $patch_variant && $expected_variant != "$patch_variant" ]]; then
        die "Patch filename and metadata specify different variants"
    fi
    patch_variant=${patch_variant:-$expected_variant}
    [[ -z $patch_emu_version || $patch_variant == emu ]] || die "EMU version metadata requires an EMU patch"
}


# Only verified build footprints qualify as a complete integration.
# Exact blobs and modes on these paths are required; unrelated files may change.
integration_status() {
    local variant=$1 profile=$1 expected observed label path marker
    local found=0
    local -a missing=()
    local -a paths=(
        Makefile
        config.h
        globals.h
        module-cccam.c
        module-webif.c
        oscam-chk.c
        oscam-config-global.c
        oscam-config-reader.c
        oscam-config.h
        oscam-ecm-logging.c
        oscam-ecm-logging.h
        oscam-ecm.c
        oscam-reader.c
        oscam.c
        reader-common.c
        webif/config/global.html
        webif/config/global_cccamcfg.html
        webif/files/menu.html
        webif/files/menu_cccamcfg.html
        webif/images/IC_ecmbin_local.tpl
        webif/pages_index.txt
    )
    if [[ $variant == emu ]]; then
        profile=$(git -C "$repo" show "$commit:module-emulator-osemu.h" 2>/dev/null |
            awk '$1 == "#define" && $2 == "EMU_VERSION" {print $3}')
        if [[ -n $patch_emu_version && $patch_emu_version != "$profile" ]]; then
            die "Patch erfordert EMU $patch_emu_version. Der Quellstand meldet EMU ${profile:-unbekannt}."
        fi
    fi
    case "$profile" in
        standard) expected=16c3165b8122246e684942f28d659024ca9bf1f00b95cbeba4ea59dcbec467df ;;
        802) expected=812c7089adb28b6f29ead5511ea8fc37987de6b3ee2d4574edf82f64b2ad9989 ;;
        803) expected=812c7089adb28b6f29ead5511ea8fc37987de6b3ee2d4574edf82f64b2ad9989 ;;
        *) expected= ;;
    esac
    if [[ -n $expected ]]; then
        observed=$(git -C "$repo" ls-tree -r "$commit" -- "${paths[@]}" | sha256sum)
        if [[ ${observed%% *} == "$expected" ||
              ( $profile == 802 && ${observed%% *} == b16ea824e1a434b0f1879b9cdd7018b1ee57c6a1e671c9c6c473427eedccfad8 ) ]]; then
            if [[ $variant == emu ]]; then
                profile="OSCam-EMU $profile"
            else
                profile=OSCam
            fi
            printf 'CCcam-Erweiterungen bereits vollständig integriert (%s, Commit %s). Kein Patch angewendet oder erstellt.\n' "$profile" "$commit"
            return 0
        fi
    fi

    # These probes describe incomplete or modified integrations. They are not
    # a substitute for the verified blobs used to declare a complete tree.
    while IFS='|' read -r label path marker; do
        if git -C "$repo" grep -q -F -e "$marker" "$commit" -- "$path"; then
            ((found+=1))
        else
            missing+=("$label")
        fi
    done <<'FEATURES'
CCcam.cfg-Import|oscam-config-reader.c|options.enabled && (!cccam_cfg_import(
CCcam.cfg-Konfiguration|oscam-config-global.c|"cccam_cfg_enabled"
CCcam.cfg-WebIF-Dateieditor|module-webif.c|case FTYPE_CCCAMCFG:
CCcam.cfg-Speicherung|module-webif.c|rename(temporary, targetfile)
CCcam.cfg-Konfigurationsseite|webif/config/global_cccamcfg.html|cccam_cfg_enabled
CCcam.cfg-Dateimenü|webif/files/menu.html|VIEW_FILEMENUCCCAMCFG
Einstellung ecmcwlogdir|oscam-config-global.c|"ecmcwlogdir"
Einstellung record_ecm_start_byte|oscam-config-global.c|"record_ecm_start_byte"
Einstellung record_ecm_end_byte|oscam-config-global.c|"record_ecm_end_byte"
Einstellung ecmbin_folder|oscam-config-global.c|"ecmbin_folder"
Einstellung ecmbin_start_byte|oscam-config-global.c|"ecmbin_start_byte"
Einstellung ecmbin_end_byte|oscam-config-global.c|"ecmbin_end_byte"
ECM-Logging-Felder im WebIF|webif/config/global.html|name="ecmcwlogdir"
ECM/CW-Aufzeichnung|oscam-ecm.c|ecm_logging_record(reader, er, ea->cw)
ECM-Logging-Initialisierung|oscam.c|ecm_logging_activate(&cfg.ecm_logging)
ECMBIN-Reader|oscam-ecm-logging.c|.do_ecm = ecmbin_do_ecm
ECMBIN-Registrierung|oscam.c|&cardreader_ecmbin
ECMBIN-WebIF-Icon|webif/images/IC_ecmbin_local.tpl|data:image/png;base64,
ECMBIN-Icon-Zuordnung|webif/pages_index.txt|images/IC_ecmbin_local.tpl
ECM-Logging-Build|Makefile|oscam-ecm-logging.c
FEATURES
    if (( found == 0 )); then
        return 1
    fi
    if (( ${#missing[@]} )); then
        printf 'CCcam-Teilintegration erkannt. Fehlende oder abweichende Merkmale:\n' >&2
        printf '  - %s\n' "${missing[@]}" >&2
        die "Patch und Ausgabe bleiben unverändert."
    fi
    die "CCcam-Merkmale vorhanden, aber Integrationsdateien weichen von den verifizierten Ständen ab. Patch und Ausgabe bleiben unverändert."
}

require_patch_metadata() {
    if [[ $patch_variant == emu ]]; then
        [[ -n $patch_emu_version && -n $patch_base_tree ]] ||
            die "EMU patch must declare its emulator version and exact base tree"
    else
        [[ -z $patch_emu_version ]] || die "EMU version metadata requires an EMU patch"
    fi
}

verify_patch_paths() {
    local file=$1 stats added removed path
    stats=$(git -C "$repo" apply --numstat "$file") || die "Invalid patch"
    [[ -n $stats ]] || die "Patch has no file changes"
    while IFS=$'\t' read -r added removed path; do
        case "$path" in
            Makefile|globals.h|module-webif.c|oscam-chk.c|oscam-config-global.c|oscam-config-reader.c|oscam-config.h|oscam-ecm-logging.c|oscam-ecm-logging.h|oscam-ecm.c|oscam.c|reader-common.c|webif/config/global.html|webif/config/global_cccamcfg.html|webif/files/menu.html|webif/files/menu_cccamcfg.html|webif/images/IC_ecmbin_local.tpl|webif/pages_index.txt) ;;
            *) die "Unrelated or EMU source file in CCcam patch: $path" ;;
        esac
    done <<< "$stats"
}

verify_emu_version() {
    local repository=$1 tree=$2 version
    [[ -n $patch_emu_version ]] || die "EMU patch must declare its emulator version"
    version=$(git -C "$repository" show "$tree:module-emulator-osemu.h" |
        awk '$1 == "#define" && $2 == "EMU_VERSION" {print $3}')
    [[ $version == "$patch_emu_version" ]] ||
        die "Patch requires EMU $patch_emu_version; source reports ${version:-unknown}"
}

verify_regenerated_features() {
    local repository=$1 tree=$2 variant=$3 key
    local -a verify=(git -C "$repository" grep -q -F)
    "${verify[@]}" -e 'cccam_cfg_import(' "$tree" -- oscam-config-reader.c ||
        die "CCcam.cfg importer missing from merged tree"
    "${verify[@]}" -e 'FTYPE_CCCAMCFG' "$tree" -- module-webif.c ||
        die "CCcam.cfg WebIF support missing from merged tree"
    for key in ecmcwlogdir record_ecm_start_byte record_ecm_end_byte ecmbin_folder ecmbin_start_byte ecmbin_end_byte; do
        "${verify[@]}" -e "$key" "$tree" -- oscam-config-global.c ||
            die "ECM setting missing from merged tree: $key"
    done
    "${verify[@]}" -e 'ecm_logging_record(' "$tree" -- oscam-ecm.c ||
        die "ECM/CW recording missing from merged tree"
    "${verify[@]}" -e 'ecmbin_do_ecm' "$tree" -- oscam-ecm-logging.c ||
        die "ECMBIN reader missing from merged tree"
    "${verify[@]}" -e 'images/IC_ecmbin_local.tpl' "$tree" -- webif/pages_index.txt &&
        "${verify[@]}" -e 'data:image/png;base64,' "$tree" -- webif/images/IC_ecmbin_local.tpl ||
        die "Embedded ECMBIN icon missing from merged tree"
    if [[ $variant == emu ]]; then
        verify_emu_version "$repository" "$tree"
    fi
}

regenerate() {
    [[ $build == none && $jobs == 2 ]] || die "Build options are supported by apply"
    local requested_output output_parent output_name output
    requested_output=${output_arg:-$patch_arg}
    output_name=$(basename -- "$requested_output")
    [[ $output_name != . && $output_name != .. && $output_name == *.patch ]] ||
        die "Choose an output file ending in .patch"
    output_parent=$(realpath -e -- "$(dirname -- "$requested_output")") ||
        die "Output parent does not exist"
    [[ -d $output_parent ]] || die "Output parent is not a directory"
    output="${output_parent%/}/$output_name"
    [[ $output != "$repo_root" && $output != "$repo_root/"* ]] ||
        die "Choose an output outside the source repository"

    # Lock the destination directory without leaving any lock file behind.
    exec 8<"$output_parent"
    flock -n -x 8 || die "Another patch regeneration is active in the destination directory"
    [[ ! -L $output && ( ! -e $output || -f $output ) ]] ||
        die "Output must be a regular file"

    stage=$(mktemp -d -- "${TMPDIR:-/tmp}/oscam-cccam-regenerate.XXXXXXXX")
    local original="$stage/original.patch" local_repo="$stage/repo"
    cp -- "$patch_file" "$original"
    read_patch_metadata "$original"
    verify_patch_paths "$original"
    local base_ref variant base= seed_digest= use_seed=false
    variant=$(variant_at "$commit")
    [[ -z $patch_variant || $patch_variant == "$variant" ]] ||
        die "Patch requires an existing $patch_variant source"
    if integration_status "$variant"; then
        return 0
    fi
    require_patch_metadata
    if [[ $variant == emu ]]; then
        verify_emu_version "$repo" "$commit"
    fi

    base_ref=${base_arg:-$patch_base_commit}
    if [[ -z $base_ref && -n $patch_base_tree ]]; then
        base_ref=$(git -C "$repo" log --format='%H %T' "$commit" |
            awk -v tree="$patch_base_tree" '$2 == tree && !found { print $1; found = 1 }')
        [[ -n $base_ref ]] || die "Patch base tree not found in target history"
    fi
    if [[ -z $base_ref && $variant == standard ]]; then
        base_ref=029e881867d08d07c19886f6502ec4fb7ebc7f25
        seed_digest=ea638a474fbbcc5067ae0745f0a3d1e7aeda7b68e459ed2f6a3b4e9dad4f5dc5
    fi
    [[ -n $base_ref ]] || die "Unknown patch base. Specify --base OLD_REF."
    base=$(git -C "$repo" rev-parse --verify --end-of-options "$base_ref^{commit}" 2>/dev/null) || base=
    if [[ -n $base ]] && git -C "$repo" merge-base --is-ancestor "$base" "$commit"; then
        [[ -z $patch_base_commit || $base == "$patch_base_commit" ]] ||
            die "--base disagrees with the patch commit"
        [[ -z $patch_base_tree || $(git -C "$repo" rev-parse "$base^{tree}") == "$patch_base_tree" ]] ||
            die "--base disagrees with the patch tree"
        [[ $(variant_at "$base") == "$variant" ]] || die "Target changes the repository variant"
        if [[ $variant == emu ]]; then
            verify_emu_version "$repo" "$base"
        fi
    elif [[ -n $seed_digest ]] &&
        printf '%s  %s\n' "$seed_digest" "$original" | sha256sum --status -c -; then
        use_seed=true
    else
        die "The verified patch base must exist in the target's local history: $base_ref"
    fi

    local objects
    objects=$(git -C "$repo" rev-parse --path-format=absolute --git-path objects)
    git -c init.templateDir= init -q --bare "$local_repo"
    printf '%s\n' "$objects" > "$local_repo/objects/info/alternates"
    local -a local_git=(git -C "$local_repo")
    export GIT_INDEX_FILE="$stage/index"
    local patched_tree patched_commit merge_result merged_tree
    if "$use_seed"; then
        local pack
        pack="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)/cccam-r12034-preimages.pack"
        printf '%s  %s\n' 13787ef3320cc562156a8c954af4cf2036ba2d83e3d280b61dcd539968c8ef97 "$pack" |
            sha256sum --strict -c - || die "The bundled Git preimages are missing or invalid"
        "${local_git[@]}" unpack-objects -q < "$pack"
        "${local_git[@]}" read-tree "$commit"
        if "${local_git[@]}" apply --cached --reverse --check "$original" 2>/dev/null; then
            verify_regenerated_features "$local_repo" "$commit" "$variant"
            printf 'Target already contains the patch. Output was kept unchanged.\n'
            return
        fi
        "${local_git[@]}" apply --cached --3way --whitespace=error "$original" ||
            die "Three-way application failed. Resolve conflicts in a separate source tree or use a compatible revision."
        merged_tree=$("${local_git[@]}" write-tree)
    else
        "${local_git[@]}" read-tree "$base"
        "${local_git[@]}" apply --cached --check --whitespace=error "$original" ||
            die "Patch does not apply to its original base"
        "${local_git[@]}" apply --cached --whitespace=error "$original"
        patched_tree=$("${local_git[@]}" write-tree)
        patched_commit=$("${local_git[@]}" -c user.name='CCcam Patch Updater' \
            -c user.email=cccam-updater@example.invalid commit-tree "$patched_tree" -p "$base" -m 'Apply original CCcam patch')
        if ! merge_result=$("${local_git[@]}" merge-tree --write-tree "$commit" "$patched_commit" 2>&1); then
            printf '%s\n' "$merge_result" >&2
            die "Three-way merge failed. Resolve conflicts in a separate source tree or use a compatible revision."
        fi
        merged_tree=${merge_result%%$'\n'*}
    fi
    [[ $merged_tree =~ ^[0-9a-f]{40}$ ]] &&
        "${local_git[@]}" cat-file -e "$merged_tree^{tree}" ||
        die "No valid merged tree was returned by Git"
    verify_regenerated_features "$local_repo" "$merged_tree" "$variant"
    if "${local_git[@]}" diff --quiet "$commit" "$merged_tree"; then
        printf 'Target already contains the patch. Output was kept unchanged.\n'
        return
    fi

    local candidate="$stage/new.patch"
    {
        printf 'patch base commit: %s\npatch variant: %s\npatch base tree: %s\n' \
            "$commit" "$variant" "$(git -C "$repo" rev-parse "$commit^{tree}")"
        if [[ $variant == emu ]]; then
            printf 'patch emu version: %s\n' "$patch_emu_version"
        fi
        printf '\n' 
        "${local_git[@]}" diff --no-ext-diff --no-textconv --full-index --binary             --src-prefix=a/ --dst-prefix=b/ "$commit" "$merged_tree"
    } > "$candidate"
    verify_patch_paths "$candidate"
    "${local_git[@]}" read-tree "$commit"
    "${local_git[@]}" apply --cached --check --whitespace=error "$candidate"
    "${local_git[@]}" apply --cached --whitespace=error "$candidate"
    [[ $("${local_git[@]}" write-tree) == "$merged_tree" ]] ||
        die "Generated patch did not reproduce the merged tree"
    if cmp -s -- "$candidate" "$output"; then
        printf 'Patch already up to date: %s\n' "$output"
        return
    fi
    if [[ $output == "$patch_file" ]] && ! cmp -s -- "$original" "$output"; then
        die "Input patch changed during regeneration"
    fi

    local backup=
    replacement=$(mktemp -- "$output_parent/.cccam-patch.XXXXXXXX")
    cat -- "$candidate" > "$replacement"
    if [[ -f $output ]]; then
        backup=$(mktemp -d -- "$output_parent/backup-cccam-patch-$(date +%Y%m%d-%H%M%S).XXXXXXXX")
        cp -p -- "$output" "$backup/$output_name"
        cmp -- "$output" "$backup/$output_name"
        (cd -- "$backup" && sha256sum -- "$output_name" > SHA256SUMS && sha256sum --strict -c SHA256SUMS)
        chmod --reference="$backup/$output_name" "$replacement"
        printf 'Backup: %s/%s\n' "$backup" "$output_name"
    fi
    mv -fT -- "$replacement" "$output"
    replacement=
    cmp -- "$candidate" "$output"
    printf 'Regenerated %s patch: %s\nBase: %s\nValidated tree: %s\n' "$variant" "$output" "$commit" "$merged_tree"
    sha256sum -- "$output"
}

if [[ $action == check && -z $patch_file ]]; then
    patch_emu_version=
    if integration_status "$(variant_at "$commit")"; then
        exit 0
    fi
    die "Keine CCcam-Integration erkannt. Für eine Patch-Kompatibilitätsprüfung --patch angeben."
fi

if [[ $action == regenerate ]]; then
    regenerate
    exit 0
fi

if [[ $action == apply ]]; then
    [[ $output != "$repo_root" && $output != "$repo_root/"* ]] ||
        die "Choose an output outside the source repository"
    stage=$(mktemp -d -- "$output_parent/.cccam-apply.XXXXXXXX")
else
    stage=$(mktemp -d -- "${TMPDIR:-/tmp}/oscam-cccam-check.XXXXXXXX")
fi
stage=$(realpath -e -- "$stage")
state="$stage/.cccam-manager"
source="$stage/source"
mkdir -- "$state" "$source"
cp -- "$patch_file" "$state/applied.patch"
read_patch_metadata "$state/applied.patch"
verify_patch_paths "$state/applied.patch"
source_variant=$(variant_at "$commit")
[[ -z $patch_variant || $source_variant == "$patch_variant" ]] ||
    die "Patch requires an existing $patch_variant source"
if integration_status "$source_variant"; then
    exit 0
fi
if [[ $action == apply ]]; then
    [[ ! -e $output && ! -L $output ]] || die "Output already exists"
fi
require_patch_metadata
[[ -z $patch_base_commit || $patch_base_commit == "$commit" ]] ||
    die "Patch was verified for commit $patch_base_commit. Select that revision or regenerate the patch."
[[ -z $patch_base_tree || $(git -C "$repo" rev-parse "$commit^{tree}") == "$patch_base_tree" ]] ||
    die "Patch was verified for tree $patch_base_tree. Select a matching source or regenerate the patch."
if [[ $source_variant == emu ]]; then
    verify_emu_version "$repo" "$commit"
fi
git -C "$repo" archive --format=tar "$commit" > "$state/original.tar"
tar -xf "$state/original.tar" -C "$source"

[[ -f $source/globals.h && -f $source/oscam-config-reader.c && -f $source/Makefile ]] ||
    die "The commit does not contain an OSCam source tree"
version=$(awk '$1 == "#define" && $2 == "CS_VERSION" { gsub(/"/, "", $3); print $3; exit }' "$source/globals.h")
revision=${version##*-}
if [[ ! $revision =~ ^r?[0-9]+$ ]]; then
    revision=$(awk '$1 == "#define" && $2 == "CS_SVN_VERSION" { gsub(/"/, "", $3); print $3; exit }' "$source/globals.h")
fi
variant='OSCam Git'
if [[ -f $source/module-emulator.c ]]; then
    variant='OSCam-EMU Git'
fi
printf 'Variant: %s\nCommit: %s\nVersion: %s\nRevision: %s\n' \
    "$variant" "$commit" "${version:-unknown}" "${revision:-unknown}" | tee "$state/revision.txt"

apply_patch() {
    # Never discover a Git repository above the exported source directory.
    GIT_CEILING_DIRECTORIES="$stage" git -c apply.ignoreWhitespace=no -C "$source" apply "$@"
}
apply_patch --check --whitespace=error "$state/applied.patch" || die "Patch conflicts with this revision"
printf 'Patch compatibility check passed.\n'
[[ $action != check ]] || exit 0
apply_patch --whitespace=error "$state/applied.patch"
apply_patch --reverse --check "$state/applied.patch"
(cd -- "$state" && sha256sum original.tar > original.sha256)
printf '%s\n' "$marker" > "$state/format"

run_build() {
    local profile=$1 tree="$stage/build-tree" results="$stage/builds/$1" binary
    local -a make_args=()
    mkdir -p -- "$results"
    cp -a -- "$source" "$tree"
    if (
        cd -- "$tree"
        export GIT_CEILING_DIRECTORIES="$stage"
        case "$profile" in
            aio)
                ./config.sh --enable CS_CACHEEX_AIO || exit 1
                ./config.sh --enabled CS_CACHEEX_AIO || exit 1 ;;
            ssl) make_args+=(USE_SSL=1) ;;
        esac
        make -j"$jobs" "${make_args[@]}" || exit 1
        shopt -s nullglob
        binaries=(Distribution/oscam*)
        for binary in "${binaries[@]}"; do
            [[ -f $binary && -x $binary && $binary != *.debug ]] || continue
            "./$binary" -V > "$results/build-info.txt" 2>&1 || exit 1
            case "$profile" in
                aio) grep -Eqi 'Cache exchange AIO support[[:space:]]*:[[:space:]]*yes' "$results/build-info.txt" || exit 1 ;;
                ssl) grep -Eqi 'SSL support[[:space:]]*:[[:space:]]*yes' "$results/build-info.txt" || exit 1 ;;
            esac
            cp -p -- "$binary" "$results/" || exit 1
            exit 0
        done
        printf 'No OSCam executable found in Distribution.\n' >&2
        exit 1
    ) > "$results/build.log" 2>&1; then
        rm -rf -- "$tree"
        printf 'Build passed: %s\n' "$profile"
    else
        tail -n 40 -- "$results/build.log" >&2
        die "Build failed or profile unavailable: $profile"
    fi
}

case "$build" in
    none) ;;
    all) for profile in standard aio ssl; do run_build "$profile"; done ;;
    *) run_build "$build" ;;
esac

# A concurrent invocation must never replace a newly created destination.
mv -nT -- "$stage" "$output"
[[ ! -e $stage ]] || die "Another process created the output directory"
stage=
printf 'Patched source: %s/source\nBackup: %s/.cccam-manager/original.tar\n' "$output" "$output"
