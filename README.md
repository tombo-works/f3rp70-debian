# Debian 13 (trixie/armhf) for Yokogawa F3RP70 (Y2038 Ready)

[![CI](https://github.com/tombo-works/f3rp70-debian/actions/workflows/ci.yaml/badge.svg)](https://github.com/tombo-works/f3rp70-debian/actions/workflows/ci.yaml)
[![License: Apache-2.0](https://img.shields.io/badge/License-Apache--2.0-blue.svg)](LICENSE)

English | [日本語](README.ja.md)

Open-source **Debian 13 (`trixie`, `armhf`)** evaluation and reference SD card image builder for the **Yokogawa e-RT3 F3RP70-2L** general-purpose OS-compatible CPU module ([Yokogawa e-RT3 CPU module page](https://www.yokogawa.com/solutions/products-and-services/control/control-devices/real-time-os-based-machine-controllers/ert3-products/ert3-products-cpu/), Xilinx Zynq-7000 Dual 32-bit ARM Cortex-A9 @ 866 MHz).

This repository serves as a community reference implementation for evaluating [`f3rp70-linux-bsp`](https://github.com/tombo-works/f3rp70-linux-bsp) (CIP Linux 6.12 `PREEMPT_RT` + 64-bit `time_t`) in a standard Linux userspace. **For commercial deployments requiring manufacturer support or warranty, please use Yokogawa Electric Corporation's official OS and support services.**

Key highlights:

- **[CIP Linux](https://www.cip-project.org/) 6.12 LTS (`PREEMPT_RT`)**: Built on the Civil Infrastructure Platform long-term support Linux 6.12 kernel with real-time preemption enabled by default (and an option for non-RT builds).
- **Linux 4.14–equivalent Yokogawa FA-M3 support**: All 12 open-source F3RP70 board and FA-M3 bus drivers from [`f3rp70-linux-bsp`](https://github.com/tombo-works/f3rp70-linux-bsp) are built in-tree as loadable kernel modules (`intree: Y`, zero kernel taint), auto-loaded in 3-tier order via `modules-load.d`, providing FA-M3 backplane kernel feature parity with Yokogawa's official Linux 4.14 (Ubuntu) distribution—all 8 `/dev/m3*` devices (`0666`, 127 `libm3.so` C APIs), digital/analog I/O, high-speed DMA/DPRAM, multi-CPU M-commands, FL-net, expansion subunits, RAS/WDT, and SRAM/RTC.
- **Year 2038 (Y2038) ready (`t64`)**: Debian 13 `trixie` `armhf` transitions the entire archive (including `glibc` and `libstdc++6`) to 64-bit `time_t`, paired with `f3rp70-rtc` (1970–2069 UTC), `f3rp70-rtc-sync.service`, and `chrony` `rtcsync`. See [docs/y2038.md](docs/y2038.md).
- **Non-destructive SD boot & Read-Only OverlayFS mode**: Leaves the factory QSPI U-Boot untouched. Boot normally in read-write mode to install packages, then switch to read-only ext4 + `tmpfs` OverlayFS protection with `sudo f3rp70-overlay enable`.
- **Rootless & Docker-free builds**: Reproducibly assembled with `mmdebstrap --mode=unshare` and `genimage`.

## Hardware & Feature Summary

| Feature | Description |
| --- | --- |
| CPU | Dual 32-bit ARM Cortex-A9 MPCore @ 866 MHz (VFPv3-D32 / NEON) |
| Memory | 1 GiB DDR3 SDRAM |
| OS | Debian 13 (`trixie`, `armhf` / 64-bit `time_t` `t64`) |
| Linux kernel | [CIP Linux](https://www.cip-project.org/) `6.12.111-cip32` + `rt21` (`PREEMPT_RT`, in-tree `=m` modules) |
| Storage (SD) | Front SD1 (`/dev/mmcblk0`, priority) and internal SD2 (`/dev/mmcblk1`); boots automatically from either slot |
| Partition layout | MBR 2 partitions: p1 `100 MiB` FAT32 (`uEnv.txt`, `zImage`, DTB), p2 `ext4` (`/` auto-expanded on first boot) |
| UART / Console | `ttyPS0` (115200 8N1, console only) |
| Hostname / Ethernet | Default hostname `f3rp70`; Dual 1 Gbps (`eth0`: `192.168.3.72/24` static, `eth1`: DHCPv4 via `systemd-networkd`) |
| Networking | `nftables`, `WireGuard`, `TUN`, 802.1Q VLAN, L2 Bridge |
| FA-M3 / PLC bus | 12 in-tree modules (`/dev/m3*`, Linux 4.14 FA-M3 backplane feature parity) + optional `f3rp70-phy-dump` diagnostic driver (`sudo modprobe f3rp70-phy-dump`, root `0400`) & CLI |
| GPIO / I2C / SPI | Internal onboard buses only (no external user pin header; use `/dev/m3io` for I/O) |
| RTC | Battery-backed RTC (`/dev/rtc0`, 1970–2069 UTC) with `f3rp70-rtc-sync.service` + `chrony` |

## Getting Started

1. Download the `.img.xz` image and `SHA256SUMS` from [GitHub Releases](https://github.com/tombo-works/f3rp70-debian/releases), and verify the downloaded file (pass `--ignore-missing` when downloading only the image):
   ```sh
   sha256sum --ignore-missing -c SHA256SUMS
   ```
   Alternatively, build locally (see [docs/for-developers.md](docs/for-developers.md)).
2. Write the image to a **full-size SD card** (4 GiB or larger recommended; avoid microSD-to-SD adapters):
   ```sh
   xzcat f3rp70-debian-<version>-trixie-armhf-rt.img.xz | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync
   ```
3. Insert the SD card into either the **front SD1 slot** (priority if both slots contain a bootable SD) or the **internal SD2 slot** and power on F3RP70-2L.
4. On boot, the image automatically:
   - Expands partition 2 (`ext4`) to fill the SD card on first boot (`f3rp70-growroot.service`)
   - Generates unique SSH host keys on first boot (`f3rp70-firstboot-ssh-keys.service`)
   - Loads all 12 FA-M3 drivers and synchronizes system time from `/dev/rtc0` (`f3rp70-rtc-sync.service`)
   - Turns on the front `OS` LED once boot completes and turns it off on shutdown (`f3rp70-os-led.service`)
5. Connect via serial console (`115200 8N1`) or SSH (`ssh ert3@192.168.3.72`):
   - User: `ert3` / password `user_ert3` (`sudo` enabled, SSH allowed)
   - Root: `root` / password `root_ert3` (serial console only; direct SSH root login is disabled)

> **Security Warning:** Change both `ert3` and `root` default passwords (`passwd` / `sudo passwd root`) immediately after first login before connecting the PLC to any network.

## Networking

Networking is managed by `systemd-networkd` (check status with `networkctl status`):

- `/etc/systemd/network/10-eth0.network` — static `192.168.3.72/24`
- `/etc/systemd/network/20-eth1.network` — `DHCP=ipv4`

Edit those files and run `sudo systemctl restart systemd-networkd` to customize addresses.

## Read-Only Root + OverlayFS Protection

By default, the image boots in normal read-write (`ext4`, `noatime`) mode so you can run `apt update && apt install ...` and deploy applications. Before continuous operation, protect the SD card from unexpected power loss using OverlayFS:

```sh
sudo f3rp70-overlay enable
sudo reboot
```

- While enabled, U-Boot passes `root=/dev/mmcblk${bootenv_drv}p2 ro ... init=/usr/local/sbin/f3rp70-overlay-init`, mounting the SD `ext4` partition strictly read-only at `/rootfs.ro` and placing all runtime writes into RAM (`tmpfs`, default `256M`, configurable via `overlay_size=` in `uEnv.txt` within `16M`–`768M` / `1%`–`75%`).
- `systemd-journald` is capped at `32M` in volatile `/run/log/journal` to prevent RAM exhaustion.
- To reduce SD wear, OverlayFS RAM usage, RT jitter, and offline boot stalls, `apt-daily.timer`, `apt-daily-upgrade.timer`, `dpkg-db-backup.timer`, and `e2scrub_all.timer` are disabled and `systemd-networkd-wait-online.service` is masked by default (re-enable/unmask with `systemctl` if needed).
- Check status at any time with `sudo f3rp70-overlay status`.
- Return to read-write mode for maintenance with `sudo f3rp70-overlay disable && sudo reboot` (or remove the `overlay` file from partition 1 on any PC).
- Store persistent operational data on a separate medium (e.g. the other SD slot—internal SD2 `/dev/mmcblk1` when booting from SD1—or battery-backed user SRAM `/dev/mtd1`) when running in OverlayFS mode.

## FA-M3 Modules & Using Yokogawa's `libm3.so`

Proprietary Yokogawa binaries (`libm3.so.1.0.2`, `libert3dgc.so`, `ert3dgsd`, etc.) are **not** included in this image. If you own a licensed F3RP70 installation and need `libm3.so`:

1. Copy `libm3.so.1.0.2` to `/usr/local/lib/libm3.so.1.0.2` (mode `0755`).
2. Run `sudo ldconfig` (creates `/usr/local/lib/libm3.so.1` and refreshes the linker cache).
3. Unmodified `libm3.so.1.0.2` works directly from Debian 13 `t64` (64-bit `time_t`) applications past 2038.

For the full `/dev/m3*` device table, `systemd` service startup ordering (`After=systemd-modules-load.service systemd-udev-settle.service`), and `gcc -l:libm3.so.1` build examples, see [docs/libm3-compatibility.md](docs/libm3-compatibility.md).

## Documentation

- [docs/libm3-compatibility.md](docs/libm3-compatibility.md) — `/dev/m3*` devices, `libm3.so` setup, and `systemd` unit ordering
- [docs/y2038.md](docs/y2038.md) — Debian 13 `t64` (64-bit `time_t`), RTC sync, and application guidelines
- [docs/for-developers.md](docs/for-developers.md) — Host dependencies, rootless local builds, `PREEMPT_RT` ON/OFF, and SD1/SD2 boot

## Limitations

- **Verified hardware**: Verified on **F3RP70-2L** (`zynq-f3rp70.dtb`); other variants such as `F3RP70-1R` are unverified.
- **Factory QSPI NOR protection & MTD map**: **Never erase or write to the factory QSPI NOR flash**—it holds the non-redistributable factory `BOOT.BIN` (FSBL, FPGA bitstream, and U-Boot) and board MAC/model data, and corrupting it can brick the module. Only the trailing 64 KiB is exposed read-only as `/dev/mtd2` (`reserved`, with `CONFIG_MTD_SPI_NOR_SWP_KEEP=y` and `CONFIG_MTD_PARTITIONED_MASTER=n` keeping the `BOOT.BIN` region unexposed); `/dev/mtd0` is the 256 MiB parallel NOR (`user`), and `/dev/mtd1` is the 7.5 MiB battery-backed user SRAM (`user sram`).
- **Side PCI connector (PCI host for `F3UM13-2N` 8-port RS-232C utility module)**: Not yet supported. We intend to support it, but do not currently have access to a physical `F3UM13-2N` module for hardware verification; hardware loans or testing collaboration via [GitHub Issues](https://github.com/tombo-works/f3rp70-linux-bsp/issues) are warmly welcome.
- **Internal buses only**: Internal GPIO / I2C / SPI have no external user pin header (use FA-M3 I/O modules via `/dev/m3io`; avoid unintended writes to `/dev/i2c-1`; `SPI0` / `spi1.0` is unbound by default).
- **SD cards & OverlayFS**: Factory QSPI U-Boot is never modified. Use full-size SD cards (avoid microSD-to-SD adapters) and OverlayFS protection during field operation for long-term reliability.
- **Non-RT verification scope**: Non-RT (`F3RP70_RT=0`) kernel builds are verified via cross-compilation; hardware boot verification has been performed with `PREEMPT_RT` enabled.

## License

Build scripts, configuration files, and runtime scripts in this repository are licensed under **Apache-2.0**; kernel configuration fragments are licensed under **GPL-2.0-only** (see [LICENSE](LICENSE), [REUSE.toml](REUSE.toml), and `LICENSES/`). Corresponding source archives for published `.img.xz` release binaries are provided alongside the image on GitHub Releases (`*.packages.manifest`, `*-kernel-and-bsp-sources.tar.xz`, `*-trixie-deb-sources.tar` or independent split archives `*-trixie-deb-sources.part01.tar`, `.part02.tar`, ... — extract each `.partNN.tar` individually with `tar -xf`; do **not** concatenate them with `cat`).

## Disclaimer & Trademarks

- This is an independent, unofficial open-source project maintained by Tombo Works and is **not** affiliated with, endorsed by, sponsored by, or supported by Yokogawa Electric Corporation. Please do not contact Yokogawa Electric Corporation for support regarding this project.
- This software and documentation are provided "AS IS", without warranty of any kind, express or implied. Users are solely responsible for validating suitability and safety before deploying on physical equipment.
- "Yokogawa", "FA-M3", and "e-RT3" are trademarks or registered trademarks of Yokogawa Electric Corporation. "Linux" is the registered trademark of Linus Torvalds. "Debian" is the registered trademark of Software in the Public Interest, Inc. Other company and product names mentioned are trademarks or registered trademarks of their respective owners.
