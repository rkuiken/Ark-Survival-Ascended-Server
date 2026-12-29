#!/usr/bin/env bash
#
# Restic-based incremental backups for POK-manager

if ! declare -p RESTIC_BACKUP_PATHS >/dev/null 2>&1; then
    declare -ag RESTIC_BACKUP_PATHS=()
fi

restic_backup_collect_paths() {
    local instance_name="${1:-}"
    local instance_dir
    local required_path
    local cluster_dir

    if [ -z "$instance_name" ]; then
        echo "Restic backup error: instance name is required." >&2
        return 1
    fi

    if [ -z "${BASE_DIR:-}" ]; then
        echo "Restic backup error: BASE_DIR is not configured." >&2
        return 1
    fi

    instance_dir="${BASE_DIR%/}/Instance_${instance_name}"
    cluster_dir="${BASE_DIR%/}/cluster"

    RESTIC_BACKUP_PATHS=(
        "${instance_dir}/Saved/SavedArks"
        "${instance_dir}/Saved/Config/WindowsServer"
        "${instance_dir}/docker-compose-${instance_name}.yaml"
    )

    for required_path in "${RESTIC_BACKUP_PATHS[@]}"; do
        if [ ! -e "$required_path" ]; then
            echo "Restic backup error: required path does not exist: $required_path" >&2
            RESTIC_BACKUP_PATHS=()
            return 1
        fi
    done

    if [ -d "$cluster_dir" ]; then
        RESTIC_BACKUP_PATHS+=("$cluster_dir")
    fi

    return 0
}

restic_backup_load_config() {
    local config_file

    if [ -n "${RESTIC_CONFIG_FILE:-}" ]; then
        config_file="$RESTIC_CONFIG_FILE"
    elif [ -n "${BASE_DIR:-}" ]; then
        config_file="${BASE_DIR%/}/config/POK-manager/restic.conf"
    else
        echo "Restic backup error: BASE_DIR is not configured." >&2
        return 1
    fi

    if [ ! -r "$config_file" ]; then
        echo "Restic backup error: configuration file is not readable: $config_file" >&2
        return 1
    fi

    if ! source "$config_file"; then
        echo "Restic backup error: failed to load configuration: $config_file" >&2
        return 1
    fi

    if [ -z "${RESTIC_REPOSITORY:-}" ]; then
        echo "Restic backup error: RESTIC_REPOSITORY is not configured." >&2
        return 1
    fi

    if [ -z "${RESTIC_PASSWORD_FILE:-}" ]; then
        echo "Restic backup error: RESTIC_PASSWORD_FILE is not configured." >&2
        return 1
    fi

    if [ ! -r "$RESTIC_PASSWORD_FILE" ]; then
        echo "Restic backup error: password file is not readable: $RESTIC_PASSWORD_FILE" >&2
        return 1
    fi

    return 0
}

restic_backup_instance() {
    local instance_name="${1:-}"

    if [ -z "$instance_name" ]; then
        echo "Restic backup error: instance name is required." >&2
        return 1
    fi

    if ! command -v restic >/dev/null 2>&1; then
        echo "Restic backup error: restic is not installed or is not available in PATH." >&2
        return 1
    fi

    if ! restic_backup_load_config; then
        return 1
    fi

    if ! restic_backup_collect_paths "$instance_name"; then
        return 1
    fi

    echo "Creating Restic snapshot for instance $instance_name..."

    if ! restic \
        --repo "$RESTIC_REPOSITORY" \
        --password-file "$RESTIC_PASSWORD_FILE" \
        backup \
        --tag "ark" \
        --tag "instance-${instance_name}" \
        "${RESTIC_BACKUP_PATHS[@]}"; then
        echo "Restic backup error: snapshot failed for instance $instance_name." >&2
        return 1
    fi

    echo "Restic snapshot completed for instance $instance_name."
    return 0
}

restic_backup_apply_retention() {
    local instance_name="${1:-}"

    if [ -z "$instance_name" ]; then
        echo "Restic retention error: instance name is required." >&2
        return 1
    fi

    if ! restic_backup_load_config; then
        return 1
    fi

    echo "Applying Restic retention policy for instance ${instance_name}..."

    restic \
        --repo "$RESTIC_REPOSITORY" \
        --password-file "$RESTIC_PASSWORD_FILE" \
        forget \
        --tag "instance-${instance_name}" \
        --keep-last "${RESTIC_KEEP_LAST:-48}" \
        --keep-daily "${RESTIC_KEEP_DAILY:-14}" \
        --keep-weekly "${RESTIC_KEEP_WEEKLY:-8}" \
        --keep-monthly "${RESTIC_KEEP_MONTHLY:-6}" \
        --prune
}