# Changelog

## v0.1.1

- Update `f3rp70-linux-bsp` to `v0.1.1` (`PREEMPT_RT` per-transfer 100 ms RTC poll budget, standard `ofpart` `user sram` `mtd1` partitioning + payload-first SRAM log write, `CLOCK_MONOTONIC_RAW` watchdog countdown, immediate `m3mcom`/`m3flnet` period-shortening wakeup, `m3sysctl` removal ordering, `f3rp70-phy-dump` `open_memstream()`, and internal driver simplifications preserving 4.14 `libm3` ABI compatibility).
- Add `CONFIG_MTD_OF_PARTS=y` to `scripts/build-kernel.sh` `REQUIRED_CFG` to enforce standard `ofpart` SRAM partitioning at build time.

## v0.1.0

- Initial rootless `mmdebstrap` + `genimage` builder for Debian 13 (`trixie`, `armhf`, 64-bit `time_t` `t64`) on Yokogawa e-RT3 F3RP70-2L.
- CIP Linux `6.12.111-cip32` + optional `rt21` (`PREEMPT_RT`) with `f3rp70-linux-bsp v0.1.0` (12+1 in-tree loadable modules `intree: Y`, `tainted=0`, optical expansion subunit `F3LR01-0N` boot-time scan and runtime hot-add / power-cycle re-initialization, and `f3rp70-phy-dump` CLI), plus `CONFIG_NF_LOG_SYSLOG=y` for `nftables` `log` rules and pinned upstream tarball SHA-256 checksums.
- MBR 2-partition layout (p1 `100 MiB` FAT32 with `uEnv.txt`/`zImage`/`zynq-f3rp70.dtb`, p2 `ext4` with first-boot auto-expansion via `f3rp70-growroot`) and zero-config SD1/SD2 auto-boot via `${bootenv_drv}` in `boot/uEnv.txt`.
- Rootless `unshare` ownership preservation (`install` + `umask 0022` + `chown -R 0:0 /lib/modules`) verified by `debugfs` checks (`root:root`, `0755`/`0644`, empty `/etc/machine-id`) in `build-image.sh`.
- Read-only root + `tmpfs` OverlayFS mode (`/usr/local/sbin/f3rp70-overlay-init` + `f3rp70-overlay` helper with `overlay_size` validation, clean fallback unmounts, and `f3rp70-growroot` RW guard).
- System services and runtime tuning: `f3rp70-rtc-sync.service` (64-bit `hwclock --hctosys --utc` for modular `=m` RTC and post-2038 boots), `f3rp70-root-noatime.service`, `f3rp70-os-led.service` (front `OS` LED on after boot and off on shutdown), atomic `f3rp70-firstboot-ssh-keys.service`, disabled SD-wear/RT-jitter timers (`apt-daily*`, `dpkg-db-backup`, `e2scrub_all`), and masked `systemd-networkd-wait-online.service`.
- Bilingual English/Japanese documentation (`README.{md,ja.md}`, `docs/{libm3-compatibility,y2038,for-developers}.{md,ja.md}`), REUSE 3.3 compliance, self-contained GPL release asset bundler (`scripts/build-release-assets.sh` with POSIX `awk` `Built-Using` source collection), and automated full-build / `v*` Release GitHub Actions CI.
