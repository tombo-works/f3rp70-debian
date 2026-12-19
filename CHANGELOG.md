# Changelog

## v0.1.0-rc.2

- CI: install `libc6-dev-armhf-cross`, `arch-test`, and `kmod` explicitly under `--no-install-recommends`, ensure `/etc/subuid`/`/etc/subgid` mapping, and add a pre-build smoke check for `arch-test armhf`, `arm-linux-gnueabihf-gcc` (`time64`), and `unshare`.

## v0.1.0-rc.1

- Initial rootless `mmdebstrap` + `genimage` builder for Debian 13 (`trixie`, `armhf`, 64-bit `time_t` `t64`) on Yokogawa F3RP70-2L.
- CIP Linux `6.12.111-cip32` + optional `rt21` (`PREEMPT_RT`) with `f3rp70-linux-bsp` 12+1 in-tree loadable modules (`intree: Y`, `tainted=0`) and `f3rp70-phy-dump` CLI.
- MBR 2-partition layout (p1 `100 MiB` FAT32 with `uEnv.txt`/`zImage`/`zynq-f3rp70.dtb`, p2 `ext4` with first-boot auto-expansion).
- Read-only root + `tmpfs` OverlayFS mode (`/usr/local/sbin/f3rp70-overlay-init` + `f3rp70-overlay` helper).
- `f3rp70-rtc-sync.service` (64-bit `hwclock --hctosys --utc` for modular `=m` RTC and post-2038 boots), `f3rp70-root-noatime.service`, `f3rp70-os-led.service` (front `OS` LED on after boot and off on shutdown), and `f3rp70-firstboot-ssh-keys.service`.
- Bilingual English/Japanese documentation (`README.{md,ja.md}`, `docs/{libm3-compatibility,y2038,for-developers}.{md,ja.md}`), REUSE 3.3 compliance, self-contained GPL release asset bundler (`scripts/build-release-assets.sh`), and automated full-build / `v*` Release GitHub Actions CI.
