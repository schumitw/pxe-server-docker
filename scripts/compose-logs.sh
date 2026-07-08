#!/bin/bash
# Tail Docker Compose logs (all services).
# -----------------------------------------------------------------------------
# Usage:
#   ./scripts/compose-logs.sh            # all logs, follow
#   ./scripts/compose-logs.sh --tail=200 # last 200 lines
# -----------------------------------------------------------------------------
set -euo pipefail
cd "$(dirname "$0")/.."

exec docker compose logs -f "$@"