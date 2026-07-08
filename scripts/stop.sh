#!/bin/bash
# Convenience stop script
set -euo pipefail
NAME="${NAME:-pxe}"
echo "[stop] docker stop ${NAME}"
docker stop "${NAME}" || true
echo "[stop] docker rm ${NAME}"
docker rm   "${NAME}" || true