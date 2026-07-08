#!/bin/bash
# Convenience: stream all four daemons' logs from supervisor
set -euo pipefail
NAME="${NAME:-pxe}"
exec docker exec -it "${NAME}" tail -F \
    /var/log/supervisor/supervisord.log \
    /var/log/supervisor/dhcpd.err.log \
    /var/log/supervisor/tftpd.err.log \
    /var/log/supervisor/nginx.err.log \
    /var/log/nginx/pxe_*.log