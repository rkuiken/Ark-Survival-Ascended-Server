#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
BASE_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"

ensure_restic() {
    if command -v restic >/dev/null 2>&1; then
        echo "Restic is already installed: $(restic version | head -n 1)"
        return 0
    fi

    echo "Restic is not installed"

    read -r -p "Install Restic now? [Y/n] " install_restic

    case "${install_restic,,}" in
        n|no)
            echo "Restic installation skipped"
            return 1
            ;;
    esac

    if command -v apt-get >/dev/null 2>&1; then
        sudo apt-get update
        sudo apt-get install -y restic
    elif command -v dnf >/dev/null 2>&1; then
        sudo dnf install -y restic
    elif command -v apk >/dev/null 2>&1; then
        sudo apk add restic
    else
        echo "No supported package manager was found." >&2
        echo "Please install Restic manually for this operating system." >&2
        return 1
    fi

    if ! command -v restic >/dev/null 2>&1; then
        echo "Restic installation did not complete successfully." >&2
        return 1
    fi

    echo "Restic installed successfully: $(restic version | head -n 1)"
}

SSH_ALIAS="${RESTIC_SSH_ALIAS:-ark-backup-nas}"
SSH_KEY="${HOME}/.ssh/id_ed25519_ark_restic"
SSH_CONFIG="${HOME}/.ssh/config"

ensure_restic

read -r -p "NAS hostname or IP: " NAS_HOST
if [ -z "$NAS_HOST" ]; then
    echo "NAS hostname or IP is required" >&2
    exit 1
fi

read -r -p "NAS SFTP port [22]: " NAS_PORT
NAS_PORT="${NAS_PORT:-22}"

read -r -p "NAS username [ark-restic]: " NAS_USER
NAS_USER="${NAS_USER:-ark-restic}"

mkdir -p "${HOME}/.ssh"
chmod 700 "${HOME}/.ssh"
touch "$SSH_CONFIG"
chmod 600 "$SSH_CONFIG"

if [ ! -f "$SSH_KEY" ]; then
    echo "Generating SSH key: $SSH_KEY"
    ssh-keygen -t ed25519 -f "$SSH_KEY" -N "" -C "ark-restic-backup"
else
    echo "Using existing SSH key: $SSH_KEY"
fi

if ! grep -qE "^Host[[:space:]]+${SSH_ALIAS}$" "$SSH_CONFIG"; then
    cat >> "$SSH_CONFIG" <<EOF
Host ${SSH_ALIAS}
    HostName ${NAS_HOST}
    Port ${NAS_PORT}
    User ${NAS_USER}
    IdentityFile ${SSH_KEY}
    IdentitiesOnly yes
EOF
fi

echo ""

if printf 'bye\n' | sftp -q -oBatchMode=yes "$SSH_ALIAS" true 2>/dev/null; then
    echo "Passwordless SFTP access is already working."
else
    echo "Installing the public key on the NAS."
    echo "You may be asked for the NAS password once."

    if ! ssh-copy-id -i "${SSH_KEY}.pub" "$SSH_ALIAS"; then
        echo ""
        echo "Unable to install the SSH key automatically."
        echo "Please check the SSH-key setup instruction for your NAS or operating systems."
        echo "After passwordless SFTP works, run this setup command again."
        exit 1
    fi
    echo ""
    echo "Testing passwordless SFTP access..."

    if ! printf 'bye\n' | sftp -q -oBatchMode=yes "$SSH_ALIAS" true 2>/dev/null; then
        echo ""
        echo "The SSH was copied, but passwordless SFTP access still failed."
        echo "Please verify the NAS SFTP configuration manually."
        exit 1
    fi
fi
echo ""
echo "NAS SSH connection configured successfully."
echo "Alias: ${SSH_ALIAS}"
echo "User: ${NAS_USER}"
echo "Host: ${NAS_HOST}"
echo "Port: ${NAS_PORT}"

CONFIG_DIR="${BASE_DIR}/config/POK-manager"
RESTIC_CONFIG="${CONFIG_DIR}/restic.conf"
PASSWORD_DIR="${HOME}/.config/pok-manager"
PASSWORD_FILE="${PASSWORD_DIR}/restic-password"

mkdir -p "$CONFIG_DIR" "$PASSWORD_DIR"
chmod 700 "$PASSWORD_DIR"

read -r -p "Remote Restic repository path [ARK-Restic/ark-server-repository]: " RESTIC_REMOTE_PATH
RESTIC_REMOTE_PATH="${RESTIC_REMOTE_PATH:-ARK-Restic/ark-server-repository}"

if [ -f "$PASSWORD_FILE" ]; then
    echo "Using the existing Restic password file."
else
    read -r -s -p "Restic repository password: " RESTIC_PASSWORD
    echo ""
    read -r -s -p "Repeat Restic repository password: " RESTIC_PASSWORD_CONFIRM
    echo ""

    if [ "$RESTIC_PASSWORD" != "$RESTIC_PASSWORD_CONFIRM" ]; then
        echo "The passwords do not match." >&2
        exit 1
    fi

    umask 077
    printf '%s\n' "$RESTIC_PASSWORD" > "$PASSWORD_FILE"
    chmod 600 "$PASSWORD_FILE"
fi

RESTIC_REPOSITORY="sftp:${SSH_ALIAS}:${RESTIC_REMOTE_PATH}"

if [ -f "$RESTIC_CONFIG" ]; then
    echo "Existing Restic configuration found:"
    echo "  $RESTIC_CONFIG"
else
    cat > "$RESTIC_CONFIG" <<EOF
RESTC_REPOSITORY=${RESTIC_REPOSITORY}
RESTIC_PASSWORD_FILE=${PASSWORD_FILE}
RESTIC_KEEP_LAST=48
RESTIC_KEEP_DAILY=14
RESTIC_KEEP_WEEKLY=8
RESTIC_KEEP_MONTHLY=6
EOF
    chmod 600 "$RESTIC_CONFIG"
    echo "Restic configuration created:"
    echo "  $RESTIC_CONFIG"
fi