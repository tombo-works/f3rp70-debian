# Developer & Build Guide (`f3rp70-debian`)

English | [日本語](for-developers.ja.md)

This guide explains how to build, customize, and verify `f3rp70-debian` images locally without root privileges or Docker. For end-user installation and usage, see [README.md](../README.md).

## Host Requirements (Ubuntu 24.04 x86_64)

```sh
sudo apt install -y \
  arch-test bc binfmt-support bison build-essential ca-certificates curl \
  device-tree-compiler dosfstools dpkg-dev e2fsprogs fdisk flex \
  gcc-arm-linux-gnueabihf genimage git kmod libc6-dev-armhf-cross \
  libelf-dev libssl-dev make mmdebstrap mtools patch \
  qemu-user-static shellcheck u-boot-tools uidmap xz-utils
```

> **Note (Ubuntu 24.04 AppArmor userns & subuid/subgid):** On Ubuntu 24.04 systems where `kernel.apparmor_restrict_unprivileged_userns=1` is active (including GitHub Actions `ubuntu-24.04` runners), allow unprivileged user namespaces and ensure `/etc/subuid` and `/etc/subgid` entries exist for your user before running rootless `mmdebstrap` / `genimage`:
> ```sh
> sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0
> grep -q "^${USER}:" /etc/subuid 2>/dev/null || sudo usermod --add-subuids 100000-165535 "${USER}"
> grep -q "^${USER}:" /etc/subgid 2>/dev/null || sudo usermod --add-subgids 100000-165535 "${USER}"
> ```

## Building an Image

### Using Published Tags (matching `F3RP70_BSP_VERSION` in `config/versions.mk`)

```sh
make image
```

### Using Local Checkouts / Caches (Pre-release Development)

```sh
make image \
  F3RP70_BSP_DIR=../f3rp70-linux-bsp \
  LINUX_CIP_GIT_DIR=/path/to/linux-cip \
  RT_PATCH_LOCAL=/path/to/patch-6.12.111-rt21.patch.xz
```

Build outputs are placed in `out/`:
- `out/f3rp70-debian-<version>-trixie-armhf-<rt|nonrt>.img`
- `out/f3rp70-debian-<version>-trixie-armhf-<rt|nonrt>.img.sha256`

To assemble release archives in `out/release/` (`.img.xz`, package manifest including `Built-Using`/`Static-Built-Using`, kernel/BSP corresponding source bundle, Debian `deb-src` archives split into independent `*-trixie-deb-sources.part01.tar`, `.part02.tar`, ... when exceeding `DEB_SOURCES_MAX_PART_MIB`, and `SHA256SUMS`; pass `COLLECT_DEB_SOURCES=0` to skip collecting Debian `deb-src` archives during local verification):

```sh
make release-assets
```

When extracting split `deb-src` archives, run `tar -xf` on each `.partNN.tar` file individually (do **not** concatenate them with `cat`). To verify a subset of downloaded files against `SHA256SUMS`, run `sha256sum --ignore-missing -c SHA256SUMS`.

## Switching `PREEMPT_RT` ON / OFF

- `PREEMPT_RT` ON (default): `make image F3RP70_RT=1`
- `PREEMPT_RT` OFF: `make image F3RP70_RT=0`

When switching `F3RP70_RT` to rebuild an image, rebuild both kernel and rootfs (`make clean && make image F3RP70_RT=0` or `make kernel rootfs image F3RP70_RT=0`; for a kernel-only check, run `make kernel F3RP70_RT=0`). `build-rootfs.sh` and `build-image.sh` reject mismatched artifacts automatically.

The kernel build script automatically verifies all required `.config` symbols (including `CONFIG_PM=n`, `CONFIG_CPU_IDLE=n`, `CONFIG_CPUFREQ_DT=n`, `CONFIG_MTD_SPI_NOR_SWP_KEEP=y`, `CONFIG_MTD_PARTITIONED_MASTER=n`, `CONFIG_RTC_INTF_DEV_UIE_EMUL=n`, `CONFIG_SYSVIPC=y`, `CONFIG_NF_LOG_SYSLOG=y`, `CONFIG_NEON=y`, `CONFIG_KERNEL_MODE_NEON=y`, `CONFIG_IPV6_SIT=m`, 12+1 `CONFIG_F3RP70_*=m`, `CONFIG_FHANDLE=y`, `CONFIG_OVERLAY_FS=y`, and networking features) as well as `W=1 -Werror` on `drivers/f3rp70/` and `intree: Y` on all 13 `.ko` modules. For details on the mandatory kernel patches applied by `f3rp70-linux-bsp` (including the KSZ9031 8 ms FLP timing patch rationale and link-partner troubleshooting), see [`f3rp70-linux-bsp` `docs/architecture.md`](https://github.com/tombo-works/f3rp70-linux-bsp/blob/main/docs/architecture.md).

## Source Verification & Debian Mirror Notes

- All upstream versions, URLs, and checksums are managed in `config/versions.mk`. When `LINUX_CIP_SHA256` or `F3RP70_BSP_SHA256` is set, `fetch-sources.sh` verifies the downloaded tarball before extraction (pin both checksums for tagged releases).
- `mmdebstrap` installs packages from the configured `DEBIAN_MIRROR` (`deb.debian.org` by default), which tracks the latest `trixie` security and point-release updates. To pin packages to a specific timestamp, override `DEBIAN_MIRROR` / `DEBIAN_SEC_MIRROR` (e.g. `snapshot.debian.org`).

## Booting from Front SD1 or Internal SD2 (Zero-Config)

`boot/uEnv.txt` uses `${bootenv_drv}` populated automatically by the factory QSPI U-Boot (`0` = front SD1 `/dev/mmcblk0`, `1` = internal SD2 `/dev/mmcblk1`; SD1 takes priority if both slots contain a bootable SD). No edits are required to boot from either slot: kernel, DTB, `overlay` flag, `root=/dev/mmcblk${bootenv_drv}p2`, and `f3rp70-overlay` / `f3rp70-growroot` all follow the active boot slot automatically.

## Automated Verification

- `make check` runs `sh -n`, `bash -n`, `shellcheck`, forbidden proprietary/secret scans, and `git diff --check`.
- `scripts/build-image.sh` automatically inspects the generated FAT32 (`mdir`) and ext4 (`debugfs`) images to verify:
  - `uEnv.txt`, `zImage`, `zynq-f3rp70.dtb` in p1
  - `/usr/bin/sudo` mode `04755` (`root:root`), `/home/ert3` owned by `1000:1000`, `root:root` (`0:0`) ownership and `0755`/`0644` modes on `/etc`, overlay configs/units, and `/lib/modules`, and empty `/etc/machine-id` (`Size: 0`)
  - `/usr/local/sbin/f3rp70-*` runtime scripts (including `f3rp70-firstboot-ssh-keys`), `/rootfs.{ro,rw}`, `/rootfs`, `/usr/lib/sysctl.d/50-default.conf`, `/etc/nsswitch.conf` (`resolve`/`myhostname`/`systemd`), `sit.ko`, BSP udev/modules-load/modprobe rules, and all 13 F3RP70 `.ko` modules
  - Zero pre-baked `/etc/ssh/ssh_host_*` keys and zero proprietary Yokogawa binaries
