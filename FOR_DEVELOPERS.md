# Developer & Build Guide (`f3rp70-debian`)

This guide explains how to build, customize, and verify `f3rp70-debian` images locally without root privileges or Docker.

## Host Requirements (Ubuntu 24.04 x86_64)

```sh
sudo apt install -y \
  mmdebstrap genimage qemu-user-static uidmap fakeroot \
  gcc-arm-linux-gnueabihf mtools dosfstools e2fsprogs \
  bc bison flex libssl-dev xz-utils curl git
```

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

The kernel build script automatically verifies all required `.config` symbols (including `CONFIG_PM=n`, `CONFIG_CPU_IDLE=n`, `CONFIG_CPUFREQ_DT=n`, `CONFIG_NEON=y`, `CONFIG_KERNEL_MODE_NEON=y`, 12+1 `CONFIG_F3RP70_*=m`, `CONFIG_FHANDLE=y`, `CONFIG_OVERLAY_FS=y`, and networking features) as well as `W=1 -Werror` on `drivers/f3rp70/` and `intree: Y` on all 13 `.ko` modules.

## Booting from Internal SD2 (`/dev/mmcblk1`)

Edit `uEnv.txt` on partition 1 and change:

```text
boot_mmc=1
```

All kernel, DTB, `overlay` flag, and `root=/dev/mmcblk1p2` paths follow `boot_mmc` automatically, and `f3rp70-overlay` / `f3rp70-growroot` auto-detect the active SD slot from `/proc/cmdline` and `findmnt`.

## Automated Verification

- `make check` runs `sh -n`, `bash -n`, forbidden proprietary/secret scans, and `git diff --check`.
- `scripts/build-image.sh` automatically inspects the generated FAT32 (`mdir`) and ext4 (`debugfs`) images to verify:
  - `uEnv.txt`, `zImage`, `zynq-f3rp70.dtb` in p1
  - `/usr/bin/sudo` mode `0104755` (`root:root`), `/home/ert3` owned by `1000:1000`
  - Clean-room `/usr/local/sbin/f3rp70-*` scripts, `/rootfs.{ro,rw}`, `/rootfs`, BSP udev/modules-load/modprobe rules, and all 13 F3RP70 `.ko` modules
  - Zero pre-baked `/etc/ssh/ssh_host_*` keys and zero proprietary Yokogawa binaries
