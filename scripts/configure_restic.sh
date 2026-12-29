#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
BASE_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"

SSH_ALIAS="${RESTIC_SSH_ALIAS:-ark-backup-nas}"
SSH_KEY="${HOME}/.ssh/id_ed25519_ark_restic"
SSH_CONFIG="${HOME}/.ssh/config"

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