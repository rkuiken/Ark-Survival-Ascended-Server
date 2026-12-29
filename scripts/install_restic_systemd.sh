#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
BASE_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"

RUN_USER="${POK_MANAGER_RUN_USER:-$(id -un)}"
RUN_GROUP="${POK_MANAGER_RUN_GROUP:-$(id -gn "$RUN_USER")}"
RUN_HOME="$(getent passwd "$RUN_USER" | cut -d: -f6)"

if [ -z "$RUN_HOME" ]; then
    echo "Unable to determine home directory for user: $RUN_USER" >&2
    exit 1
fi

SYSTEMD_DIR="/etc/systemd/system"
DEFAULTS_FILE="/etc/default/pok-manager"

render_unit() {
    local template="$1"
    local output="$2"

    sed \
        -e "s|@RUN_USER@|$RUN_USER|g" \
        -e "s|@RUN_GROUP@|$RUN_GROUP|g" \
        -e "s|@RUN_HOME@|$RUN_HOME|g" \
        "$template" | sudo tee "$output" >/dev/null
}

sudo install -d -m 0755 "$SYSTEMD_DIR" /etc/default
sudo tee "$DEFAULTS_FILE" >/dev/null <<EOF
POK_MANAGER_DIR=$BASE_DIR
EOF

render_unit \
    "$BASE_DIR/systemd/pok-manager-restic-incremental.service.in" \
    "$SYSTEMD_DIR/pok-manager-restic-incremental.service"

render_unit \
    "$BASE_DIR/systemd/pok-manager-restic-incremental.timer.in" \
    "$SYSTEMD_DIR/pok-manager-restic-incremental.timer"

render_unit \
    "$BASE_DIR/systemd/pok-manager-restic-retention.service.in" \
    "$SYSTEMD_DIR/pok-manager-restic-retention.service"

render_unit \
    "$BASE_DIR/systemd/pok-manager-restic-retention.timer.in" \
    "$SYSTEMD_DIR/pok-manager-restic-retention.timer"

sudo systemctl daemon-reload

echo "Restic systemd units installed for $RUN_USER."
echo "Repository directory: $BASE_DIR"
echo "Timers are installed but not enabled yet."