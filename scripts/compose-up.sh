#!/bin/bash
# Start the stack in detached mode using Docker Compose.
# -----------------------------------------------------------------------------
# Usage:
#   ./scripts/compose-up.sh              # build (if needed) + start
#   ./scripts/compose-up.sh --force-recreate
# -----------------------------------------------------------------------------
set -euo pipefail
cd "$(dirname "$0")/.."

# Auto-create a .env from the example if one doesn't exist.
if [ ! -f .env ] && [ -f .env.example ]; then
    echo "[compose-up] No .env found — copying from .env.example"
    cp .env.example .env
fi

docker compose up -d "$@"
echo
echo "[compose-up] Services:"
docker compose ps
echo
echo "[compose-up] Tail logs with:  docker compose logs -f"