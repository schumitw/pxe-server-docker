#!/bin/bash
# Build the image using Docker Compose.
# -----------------------------------------------------------------------------
# Usage:
#   ./scripts/compose-build.sh           # builds for the host arch
#   ./scripts/compose-build.sh --no-cache
# -----------------------------------------------------------------------------
set -euo pipefail
cd "$(dirname "$0")/.."

# Forward all args to `docker compose build` (--no-cache, --pull, etc.)
docker compose build "$@"