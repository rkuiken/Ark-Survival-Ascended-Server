#!/usr/bin/env bash
#
# Restic restore helper for POK-manager

restic_restore_load_config() {

    if [ -n "${RESTIC_CONFIG_FILE:-}" ]; then
        config_file="$RESTIC_CONFIG_FILE"
    elif [ -n "${BASE_DIR:-}" ]; then
        config_file="${BASE_DIR%/}/config/POK-manager/restic.conf"
    else
        echo "Restic restore error: BASE_DIR is not configured." >&2
        return 1
    fi

    if [ ! -r "$config_file" ]; then
        echo "Restic restore error: configuration file is not readable: $config_file"
        return 1
    fi

    if ! source "$config_file"; then
        echo "Restic restore error: failed to load configuration: $config_file" >&2
        return 1
    fi

    if [ -z "${RESTIC_REPOSITORY:-}" ]; then
        echo "Restic restore error: RESTIC_REPOSITORY is not configured." >&2
        return 1
    fi

    if [ -z "${RESTIC_PASSWORD_FILE:-}" ] || [ ! -r "$RESTIC_PASSWORD_FILE" ]; then
        echo "Restic restore error: RESTIC_PASSWORD_FILE is missing or unreadable." >&2
        return 1
    fi
}

restic_restore_list_sources() {
    restic_restore_load_config || return 1

    if ! command -v restic >/dev/null 2>&1; then
        echo "Restic restore error: restic is not installed." >&2
        return 1
    fi

    if ! command -v jq >/dev/null 2>&1; then
        echo "Restic restore error: jq is required to list source instances." >&2
        return 1
    fi

    restic \
        --repo "$RESTIC_REPOSITORY" \
        --password-file "$RESTIC_PASSWORD_FILE" \
        snapshots \
        --json |
        jq -r '
            (if type == "array" then .[] else .snapshots[]? end)
            | (.paths // [])[]
            | select(type == "string")
            | capture("/Instance_(?<name>[A-Za-z0-9][A-Za-z0-9_-]*)/")
            | .name
        ' |
        sort -u
}

restic_restore_list_source_page() {
    local page="${1:-0}"
    local page_size="${2:-10}"
    local start
    local total
    local index
    local source_output
    local -a sources=()

    if ! [[ "$page" =~ ^[0-9]+$ ]]; then
        echo "Restic restore error: page must be a non-negative integer." >&2
        return 1
    fi

    if ! [[ "$page_size" =~ ^[1-9][0-9]*$ ]]; then
        echo "Restic restore error: page size must be a positive integer." >&2
        return 1
    fi

    source_output="$(restic_restore_list_sources)" || return 1

    if [ -z "$source_output" ]; then
        return 0
    fi

    mapfile -t sources <<<"$source_output"

    start=$((page * page_size))
    total=${#sources[@]}

    if [ "$start" -ge "$total" ]; then
        return 0
    fi

    for ((index = start; index < start + page_size && index < total; index++)); do
        printf '%d) %s\n' "$((index + 1))" "${sources[index]}"
    done

    if [ $((start + page_size)) -lt "$total" ]; then
        printf '%s\n' "m) more"
    fi
}

restic_restore_validate_targets() {
    local source_instance="${1:-}"
    local target_instance="${2:-}"
    local snapshot="${3:-latest}"
    local source_dir
    local target_dir

    if [ -z "$source_instance" ]; then
        echo "Restic restore error: source instance is required." >&2
        return 1
    fi

    if [[ ! "$source_instance" =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]*$ ]]; then
        echo "Restic restore error: invalid source instance name: $source_instance" >&2
        return 1
    fi

    if [ -z "${BASE_DIR:-}" ]; then
        echo "Restic restore error: BASE_DIR is not configured." >&2
        return 1
    fi

    source_dir="${BASE_DIR%/}/Instance_${source_instance}"

    if [ ! -d "$source_dir" ]; then
        echo "Restic restore error: source instance does not exist: $source_instance" >&2
        return 1
    fi

    if [ -z "$snapshot" ]; then
        echo "Restic restore error: snapshot or 'latest' is required." >&2
        return 1
    fi

    if [ -z "$target_instance" ]; then
        echo "Restic restore error: target instance name is required." >&2
        return 1
    fi

    if [[ ! "$target_instance" =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]*$ ]]; then
        echo "Restic restore error: invalid target instance name: $target_instance" >&2
        return 1
    fi



    target_dir="${BASE_DIR%/}/Instance_${target_instance}"

    if [ ! -d "$target_dir" ]; then
        echo "Restic restore error: target instance does not exist: $target_instance" >&2
        return 1
    fi

    if [ -f "$target_dir/docker-compose-${target_instance}.yaml" ]; then
        :
    elif [ -f "$target_dir/docker-compose-${target_instance}.yml" ]; then
        :
    else
        echo "Restic restore error: target instance compose file was not found." >&2
        return 1
    fi

    return 0
}

restic_restore_stage() {
    local source_instance="${1:-}"
    local target_instance="${2:-}"
    local snapshot="${3:-latest}"
    local stage_dir

    restic_restore_load_config || return 1
    restic_restore_validate_targets "$source_instance" "$target_instance" "$snapshot" || return 1

    if ! command -v restic >/dev/null 2>&1; then
        echo "Restic restore error: restic is not installed." >&2
        return 1
    fi

    stage_dir="$(mktemp -d "${TMPDIR:-/tmp}/pok-restic-restore.XXXXXX")" || {
        echo "Restic restore error: unable to create temporary staging directory." >&2
        return 1
    }

    echo "Restoring snapshot '$snapshot' for source instance '$source_instance'..."

    if ! restic \
        --repo "$RESTIC_REPOSITORY" \
        --password-file "$RESTIC_PASSWORD_FILE" \
        restore "$snapshot" \
        --target "$stage_dir" \
        --include "${BASE_DIR%/}/Instance_${source_instance}/Saved/SavedArks/*" \
        --include "${BASE_DIR%/}/Instance_${source_instance}/Saved/Config/WindowsServer/*"; then
        echo "Restic restore error: snapshot restore failed." >&2
        rm -rf "$stage_dir"
        return 1
    fi

    printf '%s\n' "$stage_dir"
}