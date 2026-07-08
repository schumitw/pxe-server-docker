# Architecture

How the four daemons cooperate to boot a client over the network.

## Boot flow at a glance

```
                          ┌─────────────────────────────────────────┐
                          │  PXE Server container (Ubuntu 26.04)   │
                          │                                         │
   Client PC              │  ┌───────────┐   ┌───────────────────┐   │
  ┌──────────────┐        │  │  isc-dhcp │   │ tftpd-hpa         │   │
  │  BIOS / UEFI │        │  │  server   │   │ (TFTP, UDP 69)    │   │
  │  NIC ROM     │        │  │ (UDP 67)  │   └───────────────────┘   │
  └──────┬───────┘        │  └─────▲─────┘            ▲              │
         │                │        │                  │              │
         │  1. DHCP       │        │ 2. offer         │ 4. TFTP     │
         │  DISCOVER ─────┼────────┘ (next-server,    │ GET pxelinux│
         │ ◄──────────────┼────────── bootfile-name) │ .0 / ipxe.efi│
         │  3. DHCP ACK   │                          │             │
         │ ──────────────►│                          │             │
         │                │                          │             │
         │  5. PXE menu   │                          │             │
         │ ◄──── (TFTP) ──┼──────────────────────────┘             │
         │                │                                         │
         │  6. GET        │  ┌─────────────────────────────────┐   │
         │  vmlinuz,      │  │   nginx (HTTP, TCP 80)          │   │
         │  initrd, ISO ──┼─►│   serves /srv/http/*            │   │
         │ ◄──────────────┼──│   (kernel, initrd, ISO mirror)  │   │
         │                │  └─────────────────────────────────┘   │
         │                │                                         │
         │                │   supervised by supervisord             │
         │                └─────────────────────────────────────────┘
         ▼
   Linux installer / live system runs
```

## What each daemon does

| Daemon | Port | Role | Talks to |
|---|---|---|---|
| `isc-dhcp-server` | UDP 67/68 | Assigns IPs; tells client where the TFTP server is and which bootloader file to fetch (PXE options 66/67/93) | Any subnet client |
| `tftpd-hpa` | UDP 69 | Serves small bootloader files: `pxelinux.0` (BIOS), `ipxe.efi` (UEFI), `ldlinux.c32`, `vesamenu.c32`, `menu.ipxe`, `pxelinux.cfg/default` | PXE clients |
| `nginx` | TCP 80 | Serves the large files: kernels (`vmlinuz`), initrd, OS installer ISOs, OS package mirrors | Bootloader chain |
| `pxelinux` / `iPXE` | (no own port — runs on the client) | Bootloader that fetches the menu, displays it, and pulls kernel/initrd over HTTP | TFTP (for itself) + HTTP (for kernel) |

## PXE options used

| DHCP option | Name | Value sent by this server |
|---|---|---|
| 1 | Subnet mask | `255.255.255.0` (configurable) |
| 3 | Routers | `192.168.1.1` (configurable) |
| 6 | DNS | `1.1.1.1, 8.8.8.8` (configurable) |
| **66** | **`next-server`** | IP of the TFTP server (`SERVER_IP`, auto-detected) |
| **67** | **`bootfile-name`** | `pxelinux.0` (BIOS), `ipxe.efi` (UEFI), selected via option 93 |
| **93** | **`architecture-type`** | 0x0000 = BIOS, 0x0006 = UEFI IA32, 0x0007 = UEFI x86-64, 0x000A = UEFI ARM64 |

`dhcpd.conf` uses a class-based `if/elsif` ladder on option 93 to serve the right
bootloader to BIOS, UEFI x86-64, UEFI IA32, and ARM64 clients from one config.

## Why `network_mode: host`?

DHCP is a broadcast protocol: clients send `DHCPDISCOVER` as Ethernet broadcast,
and only a host that has the same L2 broadcast domain as the client can hear
and answer it. Inside Docker's default `bridge` network, the container sits
behind a veth pair and a NAT; broadcasts are not propagated. So:

- **`bridge` + custom DHCP** — DHCP won't see the broadcasts, so no client will ever be served.
- **`host`** — the container shares the host's network namespace, so broadcasts reach the daemon directly. ✅

This is also why we don't map ports in `docker-compose.yml` (`network_mode: host`
+ `ports:` is mutually exclusive — `ports:` would be ignored).

## Entrypoint behaviour

`scripts/entrypoint.sh` (the container's ENTRYPOINT) does four things before
launching supervisord:

1. **Creates the lease file** — `isc-dhcp-server` won't start without a writable `/var/lib/dhcp/dhcpd.leases`.
2. **Auto-detects the server's IP** if `SERVER_IP` env var is empty:
   - First tries `ip route get 1.1.1.1` (source address of the default route).
   - Falls back to `hostname -I`.
   - Falls back to `192.168.1.10` if all else fails.
3. **Substitutes the detected IP** into three places:
   - `/etc/dhcp/dhcpd.conf` — so `next-server` matches the real IP.
   - `/srv/tftp/pxelinux.cfg/default` — so `KERNEL http://…/…` URLs are valid.
   - `/srv/tftp/menu.ipxe` — same for iPXE.
4. **Launches supervisord**, which then starts `dhcpd`, `in.tftpd`, and `nginx`.

## Volume & filesystem layout (inside the container)

```
/etc/dhcp/dhcpd.conf              DHCP config (read at startup)
/etc/default/tftpd-hpa            TFTP daemon defaults (read at startup)
/etc/supervisor/supervisord.conf  Process manager config
/etc/nginx/sites-available/pxe    Nginx site

/srv/tftp/                        TFTP root (also bind-mounted from host)
/srv/http/                        HTTP root (also bind-mounted from host)
/var/lib/dhcp/dhcpd.leases        DHCP lease DB (named volume)
/run/dhcp-server/dhcpd.pid        DHCP pid (named volume)
/var/log/{supervisor,nginx}/      Logs (named volume)
```

## What's not in this container (and why)

- **No reverse proxy / HTTPS** — PXE/TFTP clients don't use TLS. Adding HTTPS would require certificates, port 443, and client trust stores, none of which apply.
- **No DNS server** — clients use the upstream resolvers you specify in `option domain-name-servers`. If you need DNS, add `bind9` or `dnsmasq` as a separate service.
- **No `kea` (newer ISC DHCP)** — `isc-dhcp-server` is the original reference implementation and remains the most widely documented. Kea can be added in a future release.