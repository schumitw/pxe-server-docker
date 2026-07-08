#!/bin/bash
# =============================================================================
# Container entrypoint
# -----------------------------------------------------------------------------
# 1. Ensures the DHCP server has a writable lease directory.
# 2. Auto-detects the host IP if the user didn't override it (best-effort).
# 3. Syncs the image's default TFTP/HTTP assets into the bind-mounted dirs
#    (the mount would otherwise hide anything we put there at build time).
#    Files added by the user in files/tftp/ and files/http/ take precedence —
#    we only fill in what's missing.
# 4. Substitutes the placeholder IP 192.168.1.10 in PXE/iPXE configs with the
#    detected IP (so the menu's HTTP URLs are correct on the live network).
# 5. Launches supervisord which manages DHCP, TFTP, and nginx.
# =============================================================================
set -e

LEASE_DIR="/var/lib/dhcp"
LEASE_FILE="${LEASE_DIR}/dhcpd.leases"
RUN_DIR="/run/dhcp-server"

PXE_DEFAULTS="/usr/share/pxe-defaults"
HTTP_DEFAULTS="/usr/share/http-defaults"

mkdir -p "${LEASE_DIR}" "${RUN_DIR}"
touch "${LEASE_FILE}"
chown -R root:root "${LEASE_DIR}" "${RUN_DIR}"
chmod 644 "${LEASE_FILE}"

# ---- Sync image defaults -> bind-mounted runtime dirs ----------------------
# The image's defaults live under /usr/share/{pxe,http}-defaults/ so they
# survive the host bind-mount. Copy any file that's missing in /srv/tftp or
# /srv/http — but never overwrite a file the user supplied on the host side.
# -n  : never overwrite
sync_defaults() {
    local src="$1" dst="$2"
    if [ -d "$src" ]; then
        mkdir -p "$dst"
        # cp -rn: recursive, no-clobber. Only fills in missing files.
        cp -rn "$src"/. "$dst"/ 2>/dev/null || true
    fi
}
sync_defaults "${PXE_DEFAULTS}"   /srv/tftp
sync_defaults "${HTTP_DEFAULTS}"  /srv/http

# ---- Optional: auto-detect server IP --------------------------------------
# If SERVER_IP is not provided via -e, derive one from the routing table.
# Falls back to 192.168.1.10 if detection fails.
SERVER_IP="${SERVER_IP:-}"
if [ -z "${SERVER_IP}" ]; then
    # Try: default route source IP
    DETECTED_IP="$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") print $(i+1)}')"
    if [ -z "${DETECTED_IP}" ]; then
        DETECTED_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
    fi
    SERVER_IP="${DETECTED_IP:-192.168.1.10}"
fi
export SERVER_IP
echo "[entrypoint] SERVER_IP = ${SERVER_IP}"

# ---- Rewrite placeholders in the PXE menus with the real IP ---------------
for f in /srv/tftp/pxelinux.cfg/default /srv/tftp/menu.ipxe /etc/dhcp/dhcpd.conf; do
    if [ -f "$f" ]; then
        sed -i "s/192\.168\.1\.10/${SERVER_IP}/g" "$f"
    fi
done

# ---- Ensure mounted volumes are writable by root ---------------------------
chown -R root:root /srv/tftp /srv/http /var/log 2>/dev/null || true
chmod -R 755 /srv/tftp /srv/http 2>/dev/null || true

# ---- Optional DHCP interface hint ------------------------------------------
# If DHCP_INTERFACE env is set, rewrite the supervisord program to bind there.
if [ -n "${DHCP_INTERFACE}" ]; then
    echo "[entrypoint] DHCP_INTERFACE = ${DHCP_INTERFACE}"
fi

echo "[entrypoint] Starting supervisord..."
exec "$@"