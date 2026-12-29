#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
BASE_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"

cd "$BASE_DIR"
export BASE_DIR

exec "${BASE_DIR}/POK-manager.sh" "$@"