# Operations

Common day-to-day tasks.

## Start / stop / restart

### Compose

```bash
./scripts/compose-up.sh              # build (if needed) + start detached
./scripts/compose-down.sh            # stop, keep volumes
./scripts/compose-down.sh --volumes  # stop, delete named volumes
./scripts/compose-logs.sh            # tail logs (Ctrl-C to stop)

docker compose restart pxe           # restart in place (keeps lease DB)
docker compose up -d --force-recreate   # recreate container from scratch
```

### Plain `docker run`

```bash
./scripts/run.sh     # detached, with all mounts
./scripts/stop.sh    # stop + remove container (keeps volumes)
./scripts/logs.sh    # tail logs
```

## Add a new boot entry

1. **Put artifacts in `files/http/<name>/`**:
   ```bash
   mkdir -p files/http/rhel9
   # copy vmlinuz, initrd.img, ISO contents here
   ```

2. **Edit `config/pxelinux.cfg/default`** (or `config/menu.ipxe` for UEFI):
   ```
   LABEL rhel9
       MENU LABEL ^5. Install Red Hat Enterprise Linux 9
       KERNEL http://${SERVER_IP}/rhel9/vmlinuz
       APPEND initrd=http://${SERVER_IP}/rhel9/initrd.img \
           ip=dhcp inst.repo=http://${SERVER_IP}/rhel9/ quiet ---
   ```

3. **Rebuild + restart** (config files are baked into the image):
   ```bash
   ./scripts/compose-build.sh && ./scripts/compose-up.sh
   # or:
   ./scripts/build.sh && ./scripts/stop.sh && ./scripts/run.sh
   ```

   *Tip:* for live-testing the menu without rebuilding, `docker exec -it pxe bash` and edit `/srv/tftp/pxelinux.cfg/default` directly — but the change will not survive `docker compose up -d --force-recreate`.

## Change the subnet / DHCP pool

1. Edit `config/dhcpd.conf` — change the `subnet`, `range`, `option routers`, `next-server` block.
2. Rebuild + restart (see above).

See `docs/CONFIGURATION.md` for full details.

## Tail logs

### Container-level
```bash
./scripts/compose-logs.sh          # all logs, follow
docker compose logs pxe --tail=200 # last 200 lines
```

### Service-level (inside the container)
```bash
docker exec -it pxe bash
tail -f /var/log/supervisor/dhcpd.err.log
tail -f /var/log/supervisor/tftpd.err.log
tail -f /var/log/nginx/pxe_error.log
tail -f /var/log/supervisor/supervisord.log
```

The `logs` named volume is mounted at `/var/log`, so logs persist across container recreations.

## Restart a single daemon

```bash
docker exec -it pxe supervisorctl restart dhcpd
docker exec -it pxe supervisorctl restart tftpd
docker exec -it pxe supervisorctl restart nginx
docker exec -it pxe supervisorctl status
```

## View DHCP leases

```bash
docker exec -it pxe cat /var/lib/dhcp/dhcpd.leases
# or, in real time:
docker exec -it pxe tail -f /var/lib/dhcp/dhcpd.leases
```

The `dhcp-leases` named volume holds this file, so leases survive container restarts.

## Test the menu from the host

You don't need a bare-metal PC to verify the menus — use a VM:

### QEMU/KVM (Linux)
```bash
sudo apt install qemu-system-x86 ovmf
# Download an OVMF UEFI firmware blob (e.g. from the OVMF Debian package)
# Then:
qemu-system-x86_64 \
    -enable-kvm \
    -m 2048 \
    -boot order=nc \
    -netdev user,id=n0,tftp=$(pwd)/files/tftp,bootfile=pxelinux.0 \
    -device virtio-net-pci,netdev=n0 \
    -bios /usr/share/ovmf/OVMF.fd    # for UEFI; omit for BIOS
```

For a VM on the **same subnet** as the container (best for end-to-end tests), use **bridged** networking in VirtualBox/QEMU so the VM and the host share the LAN.

### VirtualBox
1. New VM → enable "Network boot" in firmware boot order.
2. Set adapter 1 to "Bridged Adapter" (or a "Host-only" network that the host also uses).
3. Power on.

## Reset everything (DANGER)

This wipes **all** persistent state:

```bash
./scripts/compose-down.sh --volumes --rmi all
# Then rebuild from scratch:
./scripts/compose-build.sh --no-cache
./scripts/compose-up.sh
```

To also delete your local boot assets (`files/http/*`, `files/tftp/*`) and config edits:
```bash
rm -rf files/http/* files/tftp/*
# (then re-edit config/dhcpd.conf etc.)
```

## Backup / restore

The state that matters:

| What | Where | Backup command |
|---|---|---|
| DHCP leases | `pxe-dhcp-leases` volume | `docker run --rm -v pxe-dhcp-leases:/src -v $(pwd):/dst alpine tar czf /dst/leases.tar.gz -C /src .` |
| Logs | `pxe-logs` volume | `docker run --rm -v pxe-logs:/src -v $(pwd):/dst alpine tar czf /dst/logs.tar.gz -C /src .` |
| Boot assets | `files/http/`, `files/tftp/` | `tar czf assets.tar.gz files/` |
| Configuration | `config/`, `docker-compose.yml`, `.env` | `tar czf config.tar.gz config/ docker-compose.yml .env` |

Restore is the reverse with `tar xzf …`.

## Upgrade the image

```bash
git pull              # if tracking a repo
./scripts/compose-build.sh --pull   # re-pull base + rebuild
./scripts/compose-up.sh --force-recreate
```

## Multi-arch build (amd64 + arm64)

```bash
docker buildx create --use
docker buildx build \
    --platform linux/amd64,linux/arm64 \
    -t pxe-server:multi \
    --load .
```

The `ubuntu:26.04` base is a multi-arch manifest, so this works without changes.