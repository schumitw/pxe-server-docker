# Configuration reference

All knobs available, what they default to, and where they're set.

## Environment variables

These are read either by `docker run -e …` or via the `.env` file for Compose.

| Variable | Default | Set in | Purpose |
|---|---|---|---|
| `SERVER_IP` | *(auto-detect)* | `.env` or `docker run -e` | IP that DHCP tells clients is the TFTP server. If empty, the entrypoint detects it from the routing table. Set explicitly if your host has multiple NICs and auto-detection picks the wrong one. |
| `DHCP_INTERFACE` | *(empty)* | `.env` or `docker run -e` | Reserved for future use — binds DHCP to a specific interface inside the container. Currently informational only because the container uses raw sockets via `network_mode: host`. |
| `TZ` | `Etc/UTC` | `.env` | Timezone for log timestamps. |
| `NAME` | `pxe` | `.env` | Container name (and volume prefix). |
| `IMAGE` | `pxe-server:latest` | `.env` | Image tag to run. |

Example `.env`:
```bash
NAME=pxe-lab
IMAGE=pxe-server:1.1
TZ=America/Los_Angeles
SERVER_IP=192.168.50.10
DHCP_INTERFACE=
```

## `config/dhcpd.conf` — DHCP options

The DHCP config is the main place to control the network. **You must edit the `subnet` block to match your LAN** before first run.

### Minimum edits for a new network

```dhcp
subnet 10.0.0.0 netmask 255.255.255.0 {     # <-- your subnet
    range 10.0.0.100 10.0.0.200;            # <-- your DHCP pool
    option routers 10.0.0.1;                 # <-- your gateway
    next-server 10.0.0.10;                  # <-- this container's IP
                                              #     (auto-rewritten by entrypoint.sh)
    filename "pxelinux.0";                   # <-- BIOS default (see option 93 ladder below)
    ...
}
```

### Architecture ladder (option 93)

The shipped config picks a bootloader based on the client's architecture:

| Option 93 value | Architecture | `filename` |
|---|---|---|
| `00:00` | BIOS x86 | `pxelinux.0` |
| `00:06` | UEFI IA32 (32-bit UEFI) | `ipxe.efi` |
| `00:07` | UEFI x86-64 (modern PCs) | `ipxe.efi` |
| `00:0a` | UEFI ARM64 (e.g. U-Boot, Raspberry Pi 4+) | `ipxe-arm64.efi` |

To add another architecture, append an `elsif` block. For example, to add
PowerPC PXE (option 93 = `00:0E`):

```dhcp
elsif option architecture-type = 00:0E {
    filename "yaboot";
}
```

### Static reservations

Uncomment the example block at the bottom of `dhcpd.conf`:

```dhcp
host myclient {
    hardware ethernet 00:11:22:33:44:55;
    fixed-address 192.168.1.150;
    filename "pxelinux.0";
    next-server 192.168.1.10;
}
```

After editing, either:
```bash
docker compose restart pxe         # Compose
./scripts/stop.sh && ./scripts/run.sh  # plain docker
```

## `config/pxelinux.cfg/default` — BIOS boot menu

Each `LABEL` block is one menu entry. The most important lines:

| Line | Meaning |
|---|---|
| `KERNEL <path>` | Path to the kernel **on the TFTP root** (`/srv/tftp/<path>`) or a full `http://…/…` URL. |
| `APPEND initrd=<…> ip=dhcp … ---` | Kernel command-line. `ip=dhcp` is mandatory for network boot. The trailing `---` ends kernel args. |
| `MENU LABEL ^N. Description` | Text shown in the menu. The `^N` is the hotkey. |

### Recipe: install RHEL 9 over HTTP

```sh
# 1. Drop files into files/http/rhel9/
mkdir -p files/http/rhel9
# copy vmlinuz, initrd.img, and the full ISO / RHEL BaseOS repo contents here

# 2. Append to pxelinux.cfg/default:
#   LABEL rhel9
#       MENU LABEL ^5. Install Red Hat Enterprise Linux 9
#       KERNEL http://${SERVER_IP}/rhel9/vmlinuz
#       APPEND initrd=http://${SERVER_IP}/rhel9/initrd.img \
#           ip=dhcp inst.repo=http://${SERVER_IP}/rhel9/ quiet ---
```

The placeholder `${SERVER_IP}` is replaced at container startup by `entrypoint.sh`.

## `config/menu.ipxe` — UEFI iPXE menu

iPXE uses its own scripting language. Key elements:

```ipxe
set server-ip 192.168.1.10     # entrypoint.sh rewrites this at startup

:menu
menu PXE Network Boot Menu
item local                       Boot from local disk
item ubuntu                      Install Ubuntu
choose target && goto ${target}

:ubuntu
kernel http://${server-ip}/ubuntu/casper/vmlinuz
initrd http://${server-ip}/ubuntu/casper/initrd
imgargs vmlinuz initrd=initrd ip=dhcp url=http://${server-ip}/ubuntu/ubuntu-22.04.iso quiet ---
boot || goto menu
```

Useful iPXE commands: `kernel`, `initrd`, `imgargs`, `boot`, `chain`, `imgfetch`, `sanboot`, `set`, `echo`, `sleep`.

## `config/nginx.conf` — HTTP server

Defaults to port 80, document root `/srv/http`, `autoindex on`. If you change the listen port, also adjust:

- `HEALTHCHECK` in `Dockerfile` (probe URL).
- `KERNEL` / `APPEND` URLs in the PXE/iPXE menus.
- `url=…` kernel arguments in installer commands.

## `config/tftpd-hpa`

Standalone daemon settings. To change the TFTP port or restrict the directory, edit `TFTP_ADDRESS` and `TFTP_DIRECTORY`.

## `scripts/entrypoint.sh` — startup-time rewrites

The entrypoint substitutes the placeholder `192.168.1.10` in three files:
- `/etc/dhcp/dhcpd.conf`
- `/srv/tftp/pxelinux.cfg/default`
- `/srv/tftp/menu.ipxe`

If you ever change the placeholder, update the `sed` pattern in `entrypoint.sh` too. (You can also leave the placeholder at `192.168.1.10` and the entrypoint will replace it on each boot.)