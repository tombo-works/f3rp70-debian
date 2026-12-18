# Developer & Build Guide (`f3rp70-debian`)

English | [日本語](for-developers.ja.md)

This guide explains how to build, customize, and verify `f3rp70-debian` images locally without root privileges or Docker. For end-user installation and usage, see [README.md](../README.md).

## Host Requirements (Ubuntu 24.04 x86_64)

```sh
sudo apt install -y \
  mmdebstrap genimage qemu-user-static uidmap fakeroot \
  gcc-arm-linux-gnueabihf mtools dosfstools e2fsprogs fdisk kmod \
  bc bison flex libssl-dev xz-utils curl git make patch shellcheck
```

> **Note (Ubuntu 24.04 AppArmor userns):** On Ubuntu 24.04 systems where `kernel.apparmor_restrict_unprivileged_userns=1` is active (including GitHub Actions `ubuntu-24.04` runners), allow unprivileged user namespaces before running rootless `mmdebstrap` / `genimage`:
> ```sh
> sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0
> ```

## Building an Image

### Using Published Tags (after `f3rp70-linux-bsp` `v0.1.0` is released)

```sh
make image
```

### Using Local Checkouts / Caches (Pre-release Development)

```sh
make image \
  F3RP70_BSP_DIR=../f3rp70-linux-bsp \
  LINUX_CIP_GIT_DIR=../br2-external-f3rp70/work/linux-cip \
  RT_PATCH_LOCAL=../br2-external-f3rp70/work/dl/linux/patch-6.12.111-rt21.patch.xz
```

Build outputs are placed in `out/`:
- `out/f3rp70-debian-<version>-trixie-armhf-rt.img`
- `out/f3rp70-debian-<version>-trixie-armhf-rt.img.sha256`

## Switching `PREEMPT_RT` ON / OFF

- `PREEMPT_RT` ON (default): `make image F3RP70_RT=1`
- `PREEMPT_RT` OFF: `make image F3RP70_RT=0`

When switching `F3RP70_RT`, rebuild the kernel first (`make clean && make image F3RP70_RT=0` or `make kernel F3RP70_RT=0`); `build-rootfs.sh` and `build-image.sh` reject mismatched artifacts automatically.

The kernel build script automatically verifies all required `.config` symbols (including `CONFIG_PM=n`, `CONFIG_CPU_IDLE=n`, `CONFIG_CPUFREQ_DT=n`, `CONFIG_NEON=y`, `CONFIG_KERNEL_MODE_NEON=y`, `CONFIG_IPV6_SIT=m`, 12+1 `CONFIG_F3RP70_*=m`, `CONFIG_FHANDLE=y`, `CONFIG_OVERLAY_FS=y`, and networking features) as well as `W=1 -Werror` on `drivers/f3rp70/` and `intree: Y` on all 13 `.ko` modules.

## Source Verification & Debian Mirror Notes

- All upstream versions, URLs, and checksums are managed in `config/versions.mk`. When `LINUX_CIP_SHA256` or `F3RP70_BSP_SHA256` is set, `fetch-sources.sh` verifies the downloaded tarball before extraction (pin both checksums for tagged releases).
- `mmdebstrap` installs packages from the configured `DEBIAN_MIRROR` (`deb.debian.org` by default), which tracks the latest `trixie` security and point-release updates. To pin packages to a specific timestamp, override `DEBIAN_MIRROR` / `DEBIAN_SEC_MIRROR` (e.g. `snapshot.debian.org`).

## Booting from Internal SD2 (`/dev/mmcblk1`)

Edit `uEnv.txt` on partition 1 and change:

```text
boot_mmc=1
```

All kernel, DTB, `overlay` flag, and `root=/dev/mmcblk1p2` paths follow `boot_mmc` automatically, and `f3rp70-overlay` / `f3rp70-growroot` auto-detect the active SD slot from `/proc/cmdline` and `findmnt`.

## Automated Verification

- `make check` runs `sh -n`, `bash -n`, `shellcheck`, forbidden proprietary/secret scans, and `git diff --check`.
- `scripts/build-image.sh` automatically inspects the generated FAT32 (`mdir`) and ext4 (`debugfs`) images to verify:
  - `uEnv.txt`, `zImage`, `zynq-f3rp70.dtb` in p1
  - `/usr/bin/sudo` mode `04755` (`root:root`), `/home/ert3` owned by `1000:1000`
  - `/usr/local/sbin/f3rp70-*` runtime scripts, `/rootfs.{ro,rw}`, `/rootfs`, `/usr/lib/sysctl.d/50-default.conf`, `/etc/nsswitch.conf` (`resolve`/`myhostname`/`systemd`), `sit.ko`, BSP udev/modules-load/modprobe rules, and all 13 F3RP70 `.ko` modules
  - Zero pre-baked `/etc/ssh/ssh_host_*` keys and zero proprietary Yokogawa binaries
