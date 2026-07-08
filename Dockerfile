# =============================================================================
# PXE Boot Server container
# Bundles: ISC DHCP server + TFTP server (tftpd-hpa) + HTTP server (nginx)
#          + PXELINUX / iPXE bootloaders + supervisord to keep them all alive
# Base image: Ubuntu 26.04 LTS
# =============================================================================
# ubuntu:26.04 published 2026-07-02, multi-arch (amd64/arm64/armv7/ppc64le/riscv64/s390x)
FROM ubuntu:26.04

LABEL maintainer="schumi" \
      description="All-in-one PXE network boot server: DHCP + TFTP + HTTP + PXE" \
      version="1.0" \
      org.opencontainers.image.title="pxe-server" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.base.name="docker.io/library/ubuntu" \
      org.opencontainers.image.base.version="26.04" \
      license="MIT"

# Disable interactive prompts and set timezone early
ENV DEBIAN_FRONTEND=noninteractive \
    TZ=Asia/Taipei

# -----------------------------------------------------------------------------
# 1) Install all required packages
#    - isc-dhcp-server   : DHCP server (also tells clients the TFTP next-server)
#    - tftpd-hpa / tftp-hpa : TFTP server + client
#    - nginx             : HTTP server for large boot artifacts
#    - pxelinux          : SYSLINUX PXE bootloader (pxelinux.0 + menus)
#    - ipxe              : Modern UEFI-capable PXE firmware
#    - syslinux-common   : Core SYSLINUX modules
#    - xinetd            : Optional TFTP wrapper (we use tftpd-hpa standalone)
#    - supervisor        : Process manager that keeps daemons running
#    - syslinux-utils    : Provides pxelinux.0 binary
# -----------------------------------------------------------------------------
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        isc-dhcp-server \
        tftpd-hpa \
        tftp-hpa \
        nginx \
        pxelinux \
        syslinux-common \
        syslinux-utils \
        ipxe \
        supervisor \
        ca-certificates \
        curl \
        wget \
        iputils-ping \
        net-tools \
        iproute2 \
        file && \
    rm -rf /var/lib/apt/lists/*

# -----------------------------------------------------------------------------
# 2) Directory layout
#    /srv/tftp  -> served by TFTP (PXE bootloader, configs, BIOS/UEFI boot files)
#    /srv/http  -> served by HTTP  (kernel, initrd, installer ISOs, OS images)
# -----------------------------------------------------------------------------
RUN mkdir -p /srv/tftp /srv/http /var/log/supervisor /run/dhcp

# -----------------------------------------------------------------------------
# 2) Directory layout
#    /srv/tftp  -> served by TFTP (PXE bootloader, configs, BIOS/UEFI boot files)
#                  Bind-mounted from the host at runtime, so we DO NOT write
#                  bootloader binaries here at build time — they'd be hidden by
#                  the mount. Instead, defaults live under
#                  /usr/share/pxe-defaults/ and the entrypoint copies any
#                  missing files into /srv/tftp/ on every start.
#    /srv/http  -> served by HTTP  (kernel, initrd, installer ISOs, OS images)
# -----------------------------------------------------------------------------
RUN mkdir -p /srv/tftp /srv/http /var/log/supervisor /run/dhcp \
    /usr/share/pxe-defaults/pxelinux.cfg

# Copy PXE bootloader binaries (BIOS + UEFI) into the TFTP default store.
# Notes on Ubuntu 26.04 (resolute) package layout:
#   - syslinux-common no longer ships vesamenu.c32 / menu.c32 / libpng12.c32 /
#     ldlinux.sys; cmenu.c32 is the supported text-mode menu.
#   - The ipxe package provides ipxe-amd64.efi (not ipxe-snponly-x86_64.efi).
RUN set -eux; \
    # --- BIOS: SYSLINUX core modules ----------------------------------------
    cp /usr/lib/PXELINUX/pxelinux.0                 /usr/share/pxe-defaults/pxelinux.0; \
    cp /usr/lib/PXELINUX/lpxelinux.0                /usr/share/pxe-defaults/lpxelinux.0; \
    cp /usr/lib/syslinux/modules/bios/ldlinux.c32   /usr/share/pxe-defaults/; \
    cp /usr/lib/syslinux/modules/bios/libutil.c32   /usr/share/pxe-defaults/; \
    cp /usr/lib/syslinux/modules/bios/libcom32.c32  /usr/share/pxe-defaults/; \
    cp /usr/lib/syslinux/modules/bios/cmenu.c32     /usr/share/pxe-defaults/; \
    cp /usr/lib/syslinux/modules/bios/libmenu.c32   /usr/share/pxe-defaults/; \
    cp /usr/lib/syslinux/modules/bios/libgpl.c32    /usr/share/pxe-defaults/; \
    cp /usr/lib/syslinux/modules/bios/linux.c32     /usr/share/pxe-defaults/; \
    cp /usr/lib/syslinux/modules/bios/reboot.c32    /usr/share/pxe-defaults/; \
    cp /usr/lib/syslinux/modules/bios/chain.c32     /usr/share/pxe-defaults/; \
    # ldlinux.sys: only present on some syslinux versions; tolerate absence.
    cp /usr/lib/syslinux/modules/bios/ldlinux.sys   /usr/share/pxe-defaults/ 2>/dev/null || true; \
    # --- UEFI: iPXE firmware (multiple architectures) -----------------------
    cp /usr/lib/ipxe/ipxe-amd64.efi    /usr/share/pxe-defaults/ipxe.efi; \
    cp /usr/lib/ipxe/ipxe-amd64.efi    /usr/share/pxe-defaults/ipxe-x86_64.efi; \
    cp /usr/lib/ipxe/ipxe-arm64.efi    /usr/share/pxe-defaults/ipxe-arm64.efi; \
    cp /usr/lib/ipxe/snponly.efi       /usr/share/pxe-defaults/snponly-x86_64.efi; \
    cp /usr/lib/ipxe/undionly.kpxe     /usr/share/pxe-defaults/undionly.kpxe; \
    cp /usr/lib/ipxe/ipxe.pxe          /usr/share/pxe-defaults/ipxe.pxe; \
    chmod -R 755 /usr/share/pxe-defaults

# -----------------------------------------------------------------------------
# 3) Configuration files (templates are in ./config and baked into the image)
# -----------------------------------------------------------------------------
COPY config/dhcpd.conf       /etc/dhcp/dhcpd.conf
COPY config/tftpd-hpa        /etc/default/tftpd-hpa
COPY config/nginx.conf       /etc/nginx/sites-available/pxe
COPY config/supervisord.conf /etc/supervisor/supervisord.conf

# Default PXE menu files. These go to /usr/share/pxe-defaults/ (NOT to /srv/tftp/)
# because /srv/tftp is bind-mounted from the host at runtime. The entrypoint
# copies them into /srv/tftp/ on startup if they're missing — that way the
# image's defaults are always available but the user can override per-host.
COPY config/pxelinux.cfg     /usr/share/pxe-defaults/pxelinux.cfg/default
COPY config/menu.ipxe        /usr/share/pxe-defaults/menu.ipxe

# Default HTTP index (lists the bootable assets). Same pattern as TFTP above.
COPY config/index.html       /usr/share/http-defaults/index.html

# -----------------------------------------------------------------------------
# 4) Entrypoint: enable nginx site, ensure DHCP lease dir exists, run supervisord
# -----------------------------------------------------------------------------
COPY scripts/entrypoint.sh   /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh && \
    ln -sf /etc/nginx/sites-available/pxe /etc/nginx/sites-enabled/pxe && \
    rm -f /etc/nginx/sites-enabled/default

# Expose ports for documentation only.
# The container MUST be run with --network=host so DHCP broadcasts work and
# all four services bind on the host network. These EXPOSE lines are cosmetic
# for `docker inspect` and don't actually publish when --network=host is used.
EXPOSE 67/udp 69/udp 80/tcp 4011/udp

# Healthcheck: confirm nginx + DHCP lease file + TFTP respond
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD (curl -fs http://127.0.0.1/index.html >/dev/null || exit 1) && \
        (test -f /run/dhcp-server/dhcpd.pid || test -f /run/dhcp/dhcpd.pid) && \
        (pidof in.tftpd >/dev/null || exit 1)

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
# -n = nodaemon (run in foreground). This is required: with default (nodaemon)
# behavior, supervisord forks itself into the background, the foreground
# process exits, Docker kills the container (PID 1 gone) -> restart loop.
# The config file also sets nodaemon=true as a second safety belt.
CMD ["supervisord", "-n", "-c", "/etc/supervisor/supervisord.conf"]
