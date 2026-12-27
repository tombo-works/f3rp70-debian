# `libm3` Compatibility & FA-M3 Usage Guide (`f3rp70-debian`)

English | [日本語](libm3-compatibility.ja.md)

`f3rp70-debian` builds all 12 resident drivers from [`f3rp70-linux-bsp`](https://github.com/tombo-works/f3rp70-linux-bsp) in-tree as loadable kernel modules (`=m`, `intree: Y`, zero kernel taint). At boot, `systemd-modules-load.service` loads them in 3-tier order via `/etc/modules-load.d/f3rp70.conf`, and `/etc/udev/rules.d/99-f3rp70.rules` assigns `0666` permissions to every `/dev/m3*` device node—providing kernel-level FA-M3 backplane feature parity with Yokogawa's official Linux 4.14 (Ubuntu) distribution (all 8 `/dev/m3*` devices and all 127 public `libm3.so.1` C APIs; side PCI host for `F3UM` utility modules is not yet supported due to lack of verification hardware).

> **Note:** Proprietary Yokogawa userspace libraries, headers, and daemons (such as `libm3.so.1.0.2`, `libert3dgc.so`, or `ert3dgsd`) are **not** included in this image. Users who own a licensed F3RP70 environment must install them separately.

## Device Nodes and Permissions

| Device Node | Module (`=m`) | Mode | Primary Function |
| --- | --- | --- | --- |
| `/dev/m3sysctl` | `f3rp70-m3sysctl` | `0666` | Front LEDs, rotary/mode switches, battery/SD status, SRAM log (`/proc/m3log`) |
| `/dev/m3io` | `f3rp70-m3io` | `0666` | FA-M3 I/O module read/write, interrupts, registers, burst DMA, SRAM store/restore |
| `/dev/m3cpu` | `f3rp70-m3cpu` | `0666` | CPU configuration, inter-CPU signals, shared communication area, M-command client |
| `/dev/m3dev` | `f3rp70-m3dev` | `0666` | Internal RAM/SRAM devices, shared/common devices, link devices (`L`/`W`) |
| `/dev/m3ras` | `f3rp70-m3ras` | `0666` | Power-fail / battery-low / overheat events, LR/CPU checks, hard reset, FAIL contact |
| `/dev/m3wdt` | `f3rp70-m3wdt` | `0666` | FA-M3 BIC watchdog (`RESET` / `HALT` / `SIG`, `CLOSESTOP`; disabled on probe) |
| `/dev/m3mcom` | `f3rp70-m3mcom` | `0666` | Inter-CPU M-command receiver server (`/proc/m3mcom`) |
| `/dev/m3flnet` | `f3rp70-m3flnet` | `0666` | FL-net (`F3LX02-2N`) cyclic refresh and message communication (`/proc/m3flnet`) |

Because udev sets mode `0666`, non-root users such as `ert3` can access `/dev/m3*` directly without `sudo`.

## Installing User-Supplied `libm3.so`

In normal read-write mode (disable OverlayFS first if active):

```sh
sudo install -m 0755 libm3.so.1.0.2 /usr/local/lib/libm3.so.1.0.2
sudo ldconfig
ldconfig -p | grep libm3
```

`ldconfig` automatically creates the `SONAME` symlink `/usr/local/lib/libm3.so.1 -> libm3.so.1.0.2` and updates `/etc/ld.so.cache`.

### Compiling and Linking Against `libm3.so` on Debian 13 (`armhf` / `t64`)

When compiling natively on F3RP70 (after installing `build-essential` in RW mode), Debian 13 `t64` defaults to 64-bit `time_t`. When cross-compiling from an Ubuntu 24.04 host with `arm-linux-gnueabihf-gcc`, pass `-D_FILE_OFFSET_BITS=64 -D_TIME_BITS=64` explicitly:

```sh
# Native on F3RP70 (Debian 13 t64)
gcc -O2 -I/path/to/yokogawa_include app.c -L/usr/local/lib -l:libm3.so.1 -o app

# Cross-compile from Ubuntu 24.04 host
arm-linux-gnueabihf-gcc -O2 -D_FILE_OFFSET_BITS=64 -D_TIME_BITS=64 \
    -I/path/to/yokogawa_include app.c -L/path/to/libm3_dir -l:libm3.so.1 -o app
```

## `systemd` Service Ordering Requirement

Because `libm3.so.1` opens `/dev/m3*` (except `/dev/m3wdt`) inside its shared-library constructor when a process starts, any `systemd` service that links against `libm3.so.1` **must wait for both module loading and udev rule settlement**:

```ini
[Unit]
Description=My FA-M3 Control Application
After=systemd-modules-load.service systemd-udev-settle.service
Wants=systemd-udev-settle.service

[Service]
User=ert3
ExecStart=/usr/local/bin/my-m3-app
Restart=on-failure

[Install]
WantedBy=multi-user.target
```

## ABI, Y2038, and OverlayFS Notes

- **ARM32 little-endian ABI & custom errno**: All `/dev/m3*` ioctl layouts, SysV IPC interrupt notifications (`CONFIG_SYSVIPC=y`, `f3rp70_do_msgsnd()`), 8 MiB SRAM partitioning, and subsystem-specific negative errno codes (157–460 range) are preserved.
- **Optical expansion subunit (`F3LR01-0N`)**: Supports both boot-time automatic detection and runtime hot-add / power-cycle re-initialization for expansion subunits connected via `F3LR01-0N`.
- **Y2038 compatibility**: Static ABI audit confirmed that `libm3.so.1.0.2` has zero `time_t` / `stat` dependencies and runs unmodified from Debian 13 `t64` (64-bit `time_t`) applications past 2038. See [docs/y2038.md](y2038.md).
- **OverlayFS persistence**: When running with `f3rp70-overlay enable`, writes to `/` go to `tmpfs` and are discarded on reboot; store persistent application data on the other SD slot (e.g. internal SD2 `/dev/mmcblk1` when booting from SD1) or battery-backed user SRAM (`/dev/mtd1` / `M3IO_STORE_SRAM`).
