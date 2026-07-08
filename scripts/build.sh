#!/bin/bash
# Convenience build script
set -euo pipefail

cd "$(dirname "$0")/.."

IMAGE="${IMAGE:-pxe-server:latest}"

echo "[build] docker build -t ${IMAGE} ."
docker build -t "${IMAGE}" .
echo "[build] Done. Image: ${IMAGE}"