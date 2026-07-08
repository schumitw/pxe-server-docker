#!/bin/bash
# Convenience run script
# -----------------------------------------------------------------------------
# IMPORTANT: uses --network=host so DHCP broadcasts reach the server.
# Also bind-mounts the local files/ directory so you can edit boot artifacts
# at runtime without rebuilding the image.
# -----------------------------------------------------------------------------
set -euo pipefail

cd "$(dirname "$0")/.."

IMAGE="${IMAGE:-pxe-server:latest}"
NAME="${NAME:-pxe}"
HTTP_DIR="$(pwd)/files/http"
TFTP_DIR="$(pwd)/files/tftp"

mkdir -p "${HTTP_DIR}" "${TFTP_DIR}"

echo "[run] docker run --name ${NAME} --network=host --cap-add=NET_ADMIN ..."
docker run -d \
    --name "${NAME}" \
    --hostname pxe-server \
    --network=host \
    --cap-add=NET_ADMIN \
    --privileged \
    -e TZ="${TZ:-Etc/UTC}" \
    -e SERVER_IP="${SERVER_IP:-}" \
    -e DHCP_INTERFACE="${DHCP_INTERFACE:-}" \
    -v "${HTTP_DIR}:/srv/http" \
    -v "${TFTP_DIR}:/srv/tftp" \
    -v pxe-dhcp-leases:/var/lib/dhcp \
    -v pxe-dhcp-run:/run/dhcp-server \
    -v pxe-logs:/var/log \
    --restart unless-stopped \
    "${IMAGE}"

echo "[run] Container started as '${NAME}'."
echo "[run] Tail logs with: docker logs -f ${NAME}"
echo "[run] Services:"
echo "       DHCP -> udp/67   TFTP -> udp/69   HTTP -> tcp/80"