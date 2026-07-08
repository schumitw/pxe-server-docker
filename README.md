# PXE Boot Server — All-in-One Docker Container

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](./LICENSE)
[![Base: Ubuntu 26.04](https://img.shields.io/badge/base-Ubuntu%2026.04-E95420?logo=ubuntu&logoColor=white)](https://hub.docker.com/_/ubuntu)
[![Docker](https://img.shields.io/badge/docker-%230db7ed.svg?logo=docker&logoColor=white)](https://www.docker.com/)
[![Architecture: amd64 | arm64](https://img.shields.io/badge/arch-amd64%20%7C%20arm64-blue)](#)

A single container that bundles:

| Service | Software | Port | Purpose |
|---|---|---|---|
| **DHCP server** | `isc-dhcp-server` | UDP 67/68 | Hands out IPs and tells clients where to PXE-boot from (option 66 = `next-server`, option 67 = `bootfile-name`) |
| **TFTP server** | `tftpd-hpa` | UDP 69 | Serves the small PXE bootloader files (`pxelinux.0`, `ipxe.efi`, `menu.ipxe`, …) |
| **HTTP server** | `nginx` | TCP 80 | Serves the large boot artifacts (kernel, initrd, OS ISO, installer files) |
| **PXE bootloader** | `pxelinux` (BIOS) + `iPXE` (UEFI) | (via TFTP) | Menu the client sees at boot |

All daemons are orchestrated by **supervisord** so a single `docker run` (or `docker compose up`) starts them all.

> **Base image:** Ubuntu 26.04 LTS (pinned by digest in the `FROM` line).
> **Architecture:** amd64 / arm64 / armv7 / ppc64le / riscv64 / s390x — all in one multi-arch manifest.

---

## Documentation map

This README is the entry point. Deeper topics live in `docs/`:

| File | What's in it |
|---|---|
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | Boot-flow diagram, what each daemon does, why `network_mode: host`, what the entrypoint auto-rewrites |
| [`docs/CONFIGURATION.md`](docs/CONFIGURATION.md) | All env vars, DHCP option reference, PXE option 93 architecture codes, menu recipes |
| [`docs/OPERATIONS.md`](docs/OPERATIONS.md) | Start/stop, adding boot entries, logs, backups, multi-arch build, testing with QEMU/VirtualBox |

---

## 1. Layout

```
pxe-server/
├── Dockerfile                     # Ubuntu 26.04 + dhcp + tftp + nginx + pxelinux + ipxe + supervisor
├── docker-compose.yml             # Docker Compose v2 stack (host networking, named volumes)
├── .env.example                   # template for .env (Compose overrides)
├── README.md                      # you are here
├── LICENSE                        # MIT license (Copyright (c) 2026 schumi)
├── docs/                          # deep-dive documentation
│   ├── ARCHITECTURE.md            # boot flow, daemon roles, entrypoint behaviour
│   ├── CONFIGURATION.md           # env vars, DHCP options, menu recipes
│   └── OPERATIONS.md              # start/stop, add entries, logs, backups
├── config/                        # baked into the image at build time
│   ├── dhcpd.conf                 # DHCP leases + PXE options 66/67/93
│   ├── tftpd-hpa                  # /etc/default/tftpd-hpa
│   ├── nginx.conf                 # nginx site: /srv/http autoindex
│   ├── supervisord.conf           # process manager config
│   ├── pxelinux.cfg/default       # BIOS PXE menu
│   ├── menu.ipxe                  # UEFI iPXE menu
│   └── index.html                 # HTTP landing page (served at /)
├── files/                         # bind-mounted at runtime
│   ├── http/                      # -> /srv/http  (kernel, initrd, ISO…)
│   └── tftp/                      # -> /srv/tftp  (per-host overrides, etc.)
└── scripts/
    ├── entrypoint.sh              # runs inside the container
    ├── build.sh                   # docker build wrapper
    ├── run.sh                     # docker run wrapper (host networking)
    ├── stop.sh                    # docker stop+rm wrapper
    ├── logs.sh                    # docker logs streaming wrapper
    ├── compose-build.sh           # docker compose build wrapper
    ├── compose-up.sh              # docker compose up -d wrapper
    ├── compose-down.sh            # docker compose down wrapper
    ├── compose-logs.sh            # docker compose logs -f wrapper
    └── download-bootfiles.sh      # fetches Ubuntu 22.04 / Debian boot files
```

---

## 2. Prerequisites

- Linux host (kernel ≥ 3.10) with Docker Engine ≥ 20.10 and Docker Compose v2
- A spare IPv4 address on the LAN where you want to run the PXE server (e.g. `192.168.1.10`)
- A **dedicated subnet** (lab, isolated VLAN, or VM host-only network). Do not run this on a shared production LAN — see [§9 Security](#9-security-warning).

```bash
docker --version          # Docker version 20.10+, with Compose plugin
docker compose version    # Docker Compose version v2.x+
```

---

## 3. Build

```bash
cd /home/schumi/works/pxe-server
./scripts/build.sh                       # image: pxe-server:latest
# or:
docker build -t pxe-server .
```

---

## 4. Configure (edit BEFORE first run)

Edit `config/dhcpd.conf`:
- `subnet 192.168.1.0 netmask 255.255.255.0` — match **your** subnet
- `range 192.168.1.100 192.168.1.200` — DHCP pool
- `option routers 192.168.1.1` — your gateway
- `next-server 192.168.1.10` — **must be the IP this container will have on the LAN**
  (the entrypoint auto-detects it and rewrites this value at startup, but it must be on the correct subnet)

Edit `config/pxelinux.cfg/default` and `config/menu.ipxe`:
- Replace `192.168.1.10` with your server's IP (also auto-rewritten by the entrypoint).
- Adjust `KERNEL` / `APPEND` / `imgargs` lines to point at files that exist under `files/http/`.

Edit `config/nginx.conf` only if you need to change ports or add HTTPS.

---

## 5. Run

You can run the container two ways — plain `docker run`, or via Docker Compose. Both produce an identical setup.

### Option A: Docker Compose (recommended)

```bash
# First-time setup: copy the env template, then edit if needed
cp .env.example .env

# (Optional) Pre-populate boot assets
./scripts/download-bootfiles.sh   # fetches Ubuntu 22.04 vmlinuz, initrd, ISO

# Build + start in background
./scripts/compose-build.sh        # or:  docker compose build
./scripts/compose-up.sh           # or:  docker compose up -d

# Manage
./scripts/compose-logs.sh         # tail logs
./scripts/compose-down.sh         # stop
./scripts/compose-down.sh --volumes   # stop + wipe persistent volumes

# Plain `docker compose` works too — the wrappers just add nice defaults.
```

The compose file (`docker-compose.yml`) is a single-service stack:
- `network_mode: host` (required for DHCP)
- `privileged: true` + `cap_add: NET_ADMIN / NET_RAW` (required for raw sockets)
- Three named volumes (`<NAME>-dhcp-leases`, `<NAME>-dhcp-run`, `<NAME>-logs`) for persistence across recreations
- Two bind mounts (`./files/http`, `./files/tftp`) for editing boot assets without rebuilding

### Option B: plain `docker run`

```bash
# Optional: pre-populate boot assets
./scripts/download-bootfiles.sh   # fetches Ubuntu 22.04 vmlinuz, initrd, ISO

# Run with host networking (REQUIRED for DHCP broadcasts + best performance)
./scripts/run.sh
```

Manual equivalent:
```bash
docker run -d --name pxe \
    --network=host \
    --cap-add=NET_ADMIN \
    --privileged \
    -v "$(pwd)/files/http":/srv/http \
    -v "$(pwd)/files/tftp":/srv/tftp \
    -v pxe-dhcp-leases:/var/lib/dhcp \
    -v pxe-dhcp-run:/run/dhcp-server \
    -v pxe-logs:/var/log \
    pxe-server:latest
```

### Why `--network=host`?
DHCP must receive broadcast packets from the entire subnet, and many NIC-level behaviors don't survive `docker bridge`. `host` networking is the standard approach for PXE servers in containers. As a bonus, all four services bind on the host's IP without `-p` mapping.

If you **must** stay on a user-defined bridge, you'll need to run DHCP in proxy/relay mode and forward TFTP/UDP/69 + TCP/80 manually; this is significantly more complex.

---

## 6. Verify

```bash
# 1. Container health
docker ps                                  # status should be "healthy"
docker logs pxe                           # see startup messages

# 2. Each service from the HOST (the container is on host net, so use host IP)
curl http://192.168.1.10/                  # nginx landing page
curl http://192.168.1.10/ubuntu/           # auto-indexed /srv/http/ubuntu/

# 3. DHCP listening?
sudo ss -ulpn | grep -E ':67|:69'
# Expected:
#   udp   UNCONN 0 0   0.0.0.0:67   ...
#   udp   UNCONN 0 0   0.0.0.0:69   ...

# 4. TFTP works (get pxelinux.0 from localhost)
cd /tmp && tftp 192.168.1.10 -c get pxelinux.0 && ls -l pxelinux.0

# 5. Live tail all logs
./scripts/logs.sh
```

To test with a real client, use **VirtualBox** or **QEMU/KVM** with a VM whose NIC is attached to an "internal" or "host-only" network matching `192.168.1.0/24`, enable "Network boot" in firmware, and watch the VM come up with the menu.

---

## 7. Adding a new boot entry

See [`docs/OPERATIONS.md`](docs/OPERATIONS.md#add-a-new-boot-entry) for the full recipe. Quick summary:

```bash
# 1. Drop artifacts
mkdir -p files/http/rhel9      # then copy vmlinuz, initrd.img, ISO contents

# 2. Edit config/pxelinux.cfg/default and add:
#   LABEL rhel9
#       MENU LABEL ^5. Install Red Hat Enterprise Linux 9
#       KERNEL http://${SERVER_IP}/rhel9/vmlinuz
#       APPEND initrd=http://${SERVER_IP}/rhel9/initrd.img \
#           ip=dhcp inst.repo=http://${SERVER_IP}/rhel9/ quiet ---

# 3. Rebuild + restart
./scripts/compose-build.sh && ./scripts/compose-up.sh
# or, with plain docker:
./scripts/build.sh && ./scripts/stop.sh && ./scripts/run.sh
```

---

## 8. Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Container exits immediately | DHCP can't open port 67 | Use `--network=host` + `--cap-add=NET_ADMIN` |
| Client gets IP but no menu | TFTP not reachable / wrong `next-server` | Confirm `next-server` matches container's actual IP; check `udp/69` is open |
| `tftp get pxelinux.0` fails | Wrong file path or perms | `chmod -R 755 files/tftp`; ensure file is in `/srv/tftp/` |
| iPXE boot hangs at `iPXE initialising devices` | iPXE firmware missing or not in TFTP root | Verify `/srv/tftp/ipxe.efi` exists in the container |
| Menu loads but kernel fetch 404 | Wrong HTTP URL in `APPEND` / `imgargs` | Run `curl http://<server-ip>/path` from inside the LAN to test |
| Two DHCP servers fighting | Another DHCP on the LAN | Disable yours; or make this server `authoritative;` (already set) and disable the other |
| `dhcpd: Can't bind to dhcp address` | SELinux / firewall | In container, usually fine. On host, ensure host firewall allows UDP/67,69 inbound |

---

## 9. Security warning

This container runs with host networking and privileges that allow it to **hand out IP addresses to anything on the LAN**, broadcast packets, and serve executable boot code. **Never run it on a network you do not own or control.** Behind a lab/switched VLAN is fine; on a corporate LAN or public Wi-Fi it will cause havoc.

---

## 10. Useful commands

```bash
# Enter the container for live debugging
docker exec -it pxe bash

# Inside container: view DHCP leases
tail -f /var/lib/dhcp/dhcpd.leases

# Inside container: reload nginx
nginx -s reload

# Supervisord control (inside container)
supervisorctl status
supervisorctl restart dhcpd
```

---

## 11. License

This project is licensed under the **MIT License** — see the [`LICENSE`](./LICENSE) file for the full text.

```
MIT License

Copyright (c) 2026 schumi

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
```

### Third-party components

This project bundles several open-source components via Ubuntu 26.04 packages.
Each retains its own license:

| Component | Upstream license | Source |
|---|---|---|
| `isc-dhcp-server` | ISC License | https://www.isc.org/downloads/software-support-policy/ |
| `tftpd-hpa` | BSD-3-Clause | https://git.kernel.org/pub/scm/network/tftp/tftp-hpa.git |
| `nginx` | BSD-2-Clause | https://nginx.org/LICENSE |
| `pxelinux` / `syslinux` | GPL-2.0+ | https://wiki.syslinuxproject.org/wiki/index.php?title=Syslinux_License |
| `iPXE` | GPL-2.0+ | https://ipxe.org/licensing |
| `supervisord` | BSD-derived (Repoze) | https://github.com/Supervisor/supervisor/blob/main/LICENSES.txt |

No source code from these projects is included in this repository — they are
installed at image-build time from the official Ubuntu apt repositories. Their
licenses apply only to the installed binaries inside the resulting container
image, not to this project's own files.