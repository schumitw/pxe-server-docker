#!/bin/bash
# -----------------------------------------------------------------------------
# Populate files/http/ with real boot artifacts.
# Run BEFORE starting the container, or to refresh content.
# -----------------------------------------------------------------------------
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)/files"

# ---- Ubuntu 22.04 netboot (kernel + initrd; ISO via http for installer) ----
if [ ! -f "${ROOT}/http/ubuntu/casper/vmlinuz" ]; then
    echo "[dl] Downloading Ubuntu 22.04 netboot kernel/initrd..."
    mkdir -p "${ROOT}/http/ubuntu/casper"
    VMLINUZ_URL="http://cdimage.ubuntu.com/ubuntu-base/22.04/daily-live/current/casper/vmlinuz"
    INITRD_URL="http://cdimage.ubuntu.com/ubuntu-base/22.04/daily-live/current/casper/initrd"
    wget -O "${ROOT}/http/ubuntu/casper/vmlinuz" "${VMLINUZ_URL}"
    wget -O "${ROOT}/http/ubuntu/casper/initrd"   "${INITRD_URL}"
fi

# ---- Ubuntu 22.04 Desktop ISO (live installer) -----------------------------
if [ ! -f "${ROOT}/http/ubuntu/ubuntu-22.04-desktop-amd64.iso" ]; then
    echo "[dl] Downloading Ubuntu 22.04 desktop ISO (slow, ~3.6 GB)..."
    mkdir -p "${ROOT}/http/ubuntu"
    wget -O "${ROOT}/http/ubuntu/ubuntu-22.04-desktop-amd64.iso" \
        "https://releases.ubuntu.com/22.04/ubuntu-22.04-desktop-amd64.iso"
fi

# ---- Memtest86+ (drop into TFTP) -------------------------------------------
if [ ! -f "${ROOT}/tftp/memtest86+.bin" ]; then
    echo "[dl] Downloading Memtest86+..."
    wget -O "${ROOT}/tftp/memtest86+.bin" \
        "https://memtest.org/download/v7.00/mt86plus_7.00_64.iso.zip" || \
        echo "[dl] Memtest download skipped (you can supply it manually)."
fi

echo "[dl] Done. Boot artifacts:"
find "${ROOT}" -maxdepth 4 -type f -printf '  %p (%s bytes)\n'