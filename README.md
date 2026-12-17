# Debian 13 (trixie/armhf) for Yokogawa F3RP70 (Y2038 Ready)

Open-source **Debian 13 (`trixie`, `armhf`)** SD card image builder for the **Yokogawa e-RT3 F3RP70-2L** industrial PLC CPU module (Xilinx Zynq-7000 Dual Cortex-A9).

Key highlights:

- **[CIP Linux](https://www.cip-project.org/) 6.12 LTS (`PREEMPT_RT`)**: Built on the Civil Infrastructure Platform long-term support Linux 6.12 kernel with real-time preemption enabled by default (and an option for non-RT builds).
- **Yokogawa FA-M3 module support**: All 12 open-source F3RP70 board and FA-M3 bus drivers from [`f3rp70-linux-bsp`](https://github.com/pojiro/f3rp70-linux-bsp) are built in-tree as loadable kernel modules (`intree: Y`, zero kernel taint), auto-loaded in 3-tier order via `modules-load.d`, exposing `/dev/m3*` (`0666`).
- **Year 2038 (Y2038) ready (`t64`)**: Debian 13 `trixie` `armhf` transitions the entire archive (including `glibc` and `libstdc++6`) to 64-bit `time_t`, paired with `f3rp70-rtc` (1970–2069 UTC), `f3rp70-rtc-sync.service`, and `chrony` `rtcsync`.
- **Non-destructive SD boot & Read-Only OverlayFS mode**: Leaves the factory QSPI U-Boot untouched. Boot normally in read-write mode to install packages, then switch to read-only ext4 + `tmpfs` OverlayFS protection with `sudo f3rp70-overlay enable`.
- **Rootless & Docker-free builds**: Reproducibly assembled with `mmdebstrap --mode=unshare` and `genimage`.

## Hardware & Feature Summary

| Feature | Description |
| --- | --- |
| CPU | Dual 32-bit ARM Cortex-A9 MPCore @ 866 MHz (VFPv3-D32 / NEON) |
| Memory | 1 GiB DDR3 SDRAM |
| OS | Debian 13 (`trixie`, `armhf` / 64-bit `time_t` `t64`) |
| Linux kernel | [CIP Linux](https://www.cip-project.org/) `6.12.111-cip32` + `rt21` (`PREEMPT_RT`, in-tree `=m` modules) |
| Storage (SD) | Front SD1 (`/dev/mmcblk0`, default boot) and internal SD2 (`/dev/mmcblk1`) |
| Partition layout | MBR 2 partitions: p1 `100 MiB` FAT32 (`uEnv.txt`, `zImage`, DTB), p2 `ext4` (`/` auto-expanded on first boot) |
| UART / Console | `ttyPS0` (115200 8N1, console only) |
| Ethernet | Dual 1 Gbps (`eth0`: `192.168.3.72/24` static, `eth1`: DHCPv4 via `systemd-networkd`) |
| Networking | `nftables`, `WireGuard`, `TUN`, 802.1Q VLAN, L2 Bridge |
| FA-M3 / PLC bus | 12 in-tree modules (`/dev/m3*`) + optional `f3rp70-phy-dump` diagnostic driver/CLI |
| GPIO / I2C / SPI | Internal onboard buses only (no external user pin header; use `/dev/m3io` for I/O) |
| RTC | Battery-backed RTC (`/dev/rtc0`, 1970–2069 UTC) with `f3rp70-rtc-sync.service` + `chrony` |

## Getting Started

1. Write the generated image to an SD card (full-size SD card recommended; 4 GiB+):
   ```sh
   sudo dd if=out/f3rp70-debian-0.1.0-dev-trixie-armhf-rt.img of=/dev/sdX bs=4M status=progress conv=fsync
   ```
2. Insert the SD card into the **front SD1 slot** and power on F3RP70-2L.
3. On first boot, the image automatically:
   - Expands partition 2 (`ext4`) to fill the SD card (`f3rp70-growroot.service`)
   - Generates unique SSH host keys (`f3rp70-firstboot-ssh-keys.service`)
   - Loads all 12 FA-M3 drivers and synchronizes system time from `/dev/rtc0` (`f3rp70-rtc-sync.service`)
4. Connect via serial console (`115200 8N1`) or SSH (`ssh ert3@192.168.3.72`):
   - User: `ert3` / password `user_ert3` (`sudo` enabled, SSH allowed)
   - Root: `root` / password `root_ert3` (serial console only; direct SSH root login is disabled)

> **Security Warning:** Change both `ert3` and `root` default passwords (`passwd` / `sudo passwd root`) immediately after first login before connecting the PLC to any production network.

## Networking

Networking is managed by `systemd-networkd` (check status with `networkctl status`):

- `/etc/systemd/network/10-eth0.network` — static `192.168.3.72/24`
- `/etc/systemd/network/20-eth1.network` — `DHCP=ipv4`

Edit those files and run `sudo systemctl restart systemd-networkd` to customize addresses.

## Read-Only Root + OverlayFS Protection

By default, the image boots in normal read-write (`ext4`) mode so you can run `apt update && apt install ...` and deploy applications. Before field deployment, protect the SD card from unexpected power loss using OverlayFS:

```sh
sudo f3rp70-overlay enable
sudo reboot
```

- While enabled, U-Boot passes `root=/dev/mmcblk0p2 ro ... init=/usr/local/sbin/f3rp70-overlay-init`, mounting the SD `ext4` partition strictly read-only at `/rootfs.ro` and placing all runtime writes into RAM (`tmpfs`, default `256M`, configurable via `overlay_size=` in `uEnv.txt`).
- `systemd-journald` is capped at `32M` in volatile `/run/log/journal` to prevent RAM exhaustion.
- Check status at any time with `sudo f3rp70-overlay status`.
- Return to read-write mode for maintenance with `sudo f3rp70-overlay disable && sudo reboot` (or remove the `overlay` file from partition 1 on any PC).
- Store persistent operational data on a separate medium (e.g. internal SD2 `/dev/mmcblk1`) when running in OverlayFS mode.

## Using Yokogawa's `libm3.so`

Proprietary Yokogawa binaries (`libm3.so.1.0.2`, `libert3dgc.so`, `ert3dgsd`, etc.) are **not** included in this image. If you own a licensed F3RP70 installation and need `libm3.so`:

1. Copy `libm3.so.1.0.2` to `/usr/local/lib/libm3.so.1.0.2` (mode `0755`).
2. Run `sudo ldconfig` (this creates `/usr/local/lib/libm3.so.1` and refreshes the linker cache).
3. Unmodified `libm3.so.1.0.2` has zero `time_t`/`stat` dependencies and works directly from Debian 13 `t64` (64-bit `time_t`) applications past 2038.

## Building & Customizing

See [FOR_DEVELOPERS.md](FOR_DEVELOPERS.md) for host dependencies, local build commands, switching `PREEMPT_RT` ON/OFF, and boot SD slot customization.

## Limitations

- Verified target hardware is **F3RP70-2L** (`zynq-f3rp70.dtb`); other variants such as `F3RP70-1R` are unverified.
- Internal GPIO / I2C / SPI have no external user pin header (use FA-M3 I/O modules via `/dev/m3io`; avoid unintended writes to `/dev/i2c-1`).
- Factory QSPI U-Boot is never modified. Full-size SD cards are recommended for long-term reliability.

## License

Build scripts, configuration files, and clean-room runtime scripts in this repository are licensed under **Apache-2.0**; kernel configuration fragments are licensed under **GPL-2.0-only** (see [LICENSE](LICENSE), `REUSE.toml`, and `LICENSES/`).
