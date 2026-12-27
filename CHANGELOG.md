# Changelog

## v0.1.0-rc.3

- Update `F3RP70_BSP_VERSION` from `0.1.0-rc.2` to `0.1.0-rc.3`, adding optical expansion subunit (`F3LR01-0N`) support (boot-time scan, runtime hot-add / power-cycle re-initialization), `PREEMPT_RT` / locking / DMA / Kconfig hardening across kernel modules, and `f3rp70-phy-dump` CLI fixes.
- Fix rootless `unshare` file ownership in `rootfs-customize.sh` (`install` file-by-file + `umask 0022` + `chown -R 0:0 /lib/modules`) and enforce `root:root` (`0:0`) / `0755`/`0644` / empty `/etc/machine-id` checks via `debugfs` in `build-image.sh`.
- Support zero-config SD1/SD2 auto-boot via `${bootenv_drv}` in `boot/uEnv.txt`, harden `f3rp70-overlay` / `f3rp70-overlay-init` (`overlay_size` validation, clean fallback unmounts, `f3rp70-growroot` RW guard), add atomic first-boot SSH host key generation (`f3rp70-firstboot-ssh-keys`), disable 4 SD-wear/RT-jitter timers (`apt-daily*`, `dpkg-db-backup`, `e2scrub_all`) and mask `systemd-networkd-wait-online.service`, and enable `CONFIG_NF_LOG_SYSLOG=y` for `nftables` `log` rules.
- Align `linux-cip` tarball naming (`LINUX_CIP_VERSION=6.12.111-cip32`), make `Built-Using` source collection POSIX `awk`-compliant, and clean up partial `.tmp` downloads on error.
- CI: add `timeout-minutes: 15` to `checks` and `release` jobs, and `retention-days: 14` to the `upload-artifact` step.
- Docs: fix `libm3.so.1` linker flag reference (`-l:libm3.so.1`), synchronize Ubuntu 24.04 `apt install` build dependencies with CI, remove local checkout path examples, and document `F3LR01-0N` support, SD1/SD2 zero-config auto-boot, `debugfs` ownership verification, disabled timers, `/etc/subuid`/`/etc/subgid` setup, and `make release-assets`.

## v0.1.0-rc.2

- CI: install `libc6-dev-armhf-cross`, `arch-test`, and `kmod` explicitly under `--no-install-recommends`, ensure `/etc/subuid`/`/etc/subgid` mapping, and add a pre-build smoke check for `arch-test armhf`, `arm-linux-gnueabihf-gcc` (`time64`), and `unshare`.

## v0.1.0-rc.1

- Initial rootless `mmdebstrap` + `genimage` builder for Debian 13 (`trixie`, `armhf`, 64-bit `time_t` `t64`) on Yokogawa F3RP70-2L.
- CIP Linux `6.12.111-cip32` + optional `rt21` (`PREEMPT_RT`) with `f3rp70-linux-bsp` 12+1 in-tree loadable modules (`intree: Y`, `tainted=0`) and `f3rp70-phy-dump` CLI.
- MBR 2-partition layout (p1 `100 MiB` FAT32 with `uEnv.txt`/`zImage`/`zynq-f3rp70.dtb`, p2 `ext4` with first-boot auto-expansion).
- Read-only root + `tmpfs` OverlayFS mode (`/usr/local/sbin/f3rp70-overlay-init` + `f3rp70-overlay` helper).
- `f3rp70-rtc-sync.service` (64-bit `hwclock --hctosys --utc` for modular `=m` RTC and post-2038 boots), `f3rp70-root-noatime.service`, `f3rp70-os-led.service` (front `OS` LED on after boot and off on shutdown), and `f3rp70-firstboot-ssh-keys.service`.
- Bilingual English/Japanese documentation (`README.{md,ja.md}`, `docs/{libm3-compatibility,y2038,for-developers}.{md,ja.md}`), REUSE 3.3 compliance, self-contained GPL release asset bundler (`scripts/build-release-assets.sh`), and automated full-build / `v*` Release GitHub Actions CI.
