#!/bin/bash
# Stop (and optionally remove) the stack.
# -----------------------------------------------------------------------------
# Usage:
#   ./scripts/compose-down.sh            # stop, keep volumes
#   ./scripts/compose-down.sh --volumes  # stop + delete named volumes
# -----------------------------------------------------------------------------
set -euo pipefail
cd "$(dirname "$0")/.."

docker compose down "$@"
echo "[compose-down] Stopped. (Use --volumes to also delete persistent volumes.)"