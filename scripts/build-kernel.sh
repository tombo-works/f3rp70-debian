#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Tombo Works
# SPDX-License-Identifier: Apache-2.0
#
# Build CIP Linux 6.12 kernel, zynq-f3rp70.dtb, 12+1 in-tree (=m) F3RP70 modules,
# and f3rp70-phy-dump CLI with strict config / NEON / time64 / intree checks.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DL_DIR="${DL_DIR:-$ROOT_DIR/dl}"
BUILD_DIR="${BUILD_DIR:-$ROOT_DIR/build}"

# shellcheck source=common.sh
source "$ROOT_DIR/scripts/common.sh"
load_versions "$ROOT_DIR/config/versions.mk"

: "${F3RP70_BSP_DIR:=$BUILD_DIR/f3rp70-bsp}"
abspath_if_set F3RP70_BSP_DIR
: "${JOBS:=$(nproc)}"

KWORK="$BUILD_DIR/linux-src"
KOUT="$BUILD_DIR/linux-out"
MODSTAGE="$BUILD_DIR/staging-modules"
ARTDIR="$BUILD_DIR/artifacts"
LINUX_TAR="$DL_DIR/linux-cip-${LINUX_CIP_VERSION}.tar.gz"

mkdir -p "$BUILD_DIR" "$ARTDIR"

echo "[kernel] extracting fresh linux-cip tree ($LINUX_CIP_TAG, F3RP70_RT=$F3RP70_RT)"
rm -rf "$KWORK" "$KOUT" "$MODSTAGE"
mkdir -p "$KWORK" "$KOUT" "$MODSTAGE"
tar -xzf "$LINUX_TAR" -C "$KWORK" --strip-components=1

if [ "$F3RP70_RT" = "1" ]; then
	echo "[kernel] applying PREEMPT_RT patch: $RT_PATCH_FILE"
	xzcat "$DL_DIR/$RT_PATCH_FILE" | patch -d "$KWORK" -p1 --fuzz=0 >/dev/null
fi

echo "[kernel] applying f3rp70-linux-bsp from $F3RP70_BSP_DIR"
"$F3RP70_BSP_DIR/scripts/apply-to-kernel.sh" "$KWORK"

FRAGMENTS=(
	"$ROOT_DIR/config/kernel/zynq-f3rp70-debian.defconfig"
	"$F3RP70_BSP_DIR/configs/f3rp70-base.fragment"
)
if [ "$F3RP70_RT" = "1" ]; then
	FRAGMENTS+=("$F3RP70_BSP_DIR/configs/f3rp70-rt.fragment")
fi
FRAGMENTS+=("$ROOT_DIR/config/kernel/f3rp70-debian.fragment")

echo "[kernel] merging kernel configuration fragments"
(
	cd "$KWORK"
	ARCH=arm CROSS_COMPILE="$CROSS_COMPILE" \
		./scripts/kconfig/merge_config.sh -m -O "$KOUT" "${FRAGMENTS[@]}"
	make ARCH=arm CROSS_COMPILE="$CROSS_COMPILE" O="$KOUT" olddefconfig
)

# Strict effective .config verification
echo "[kernel] verifying effective .config requirements"
CFG="$KOUT/.config"
REQUIRED_CFG=(
	'CONFIG_ARCH_ZYNQ=y'
	'CONFIG_SMP=y'
	'CONFIG_VFP=y'
	'CONFIG_VFPv3=y'
	'CONFIG_NEON=y'
	'CONFIG_KERNEL_MODE_NEON=y'
	'CONFIG_CRYPTO_AES_ARM_BS=y'
	'CONFIG_CRYPTO_CHACHA20_NEON=y'
	'CONFIG_CRYPTO_POLY1305_ARM=y'
	'CONFIG_LOG_BUF_SHIFT=17'
	'CONFIG_DEVTMPFS=y'
	'CONFIG_DEVTMPFS_MOUNT=y'
	'CONFIG_MODULES=y'
	'CONFIG_MODULE_UNLOAD=y'
	'CONFIG_LOCALVERSION=""'
	'CONFIG_IKCONFIG=y'
	'CONFIG_IKCONFIG_PROC=y'
	'CONFIG_FHANDLE=y'
	'CONFIG_CGROUPS=y'
	'CONFIG_CGROUP_BPF=y'
	'CONFIG_AUTOFS_FS=y'
	'CONFIG_SECCOMP=y'
	'CONFIG_OVERLAY_FS=y'
	'CONFIG_EXT4_FS=y'
	'CONFIG_VFAT_FS=y'
	'CONFIG_IPV6_SIT=m'
	'CONFIG_TUN=y'
	'CONFIG_WIREGUARD=y'
	'CONFIG_VLAN_8021Q=y'
	'CONFIG_BRIDGE=y'
	'CONFIG_MTD_SPI_NOR_SWP_KEEP=y'
	'CONFIG_SYSVIPC=y'
	'CONFIG_NF_TABLES=y'
	'CONFIG_NFT_CT=y'
	'CONFIG_NFT_NAT=y'
	'CONFIG_NFT_MASQ=y'
	'CONFIG_NFT_REDIR=y'
	'CONFIG_NFT_LOG=y'
	'CONFIG_NF_LOG_SYSLOG=y'
	'CONFIG_F3RP70_SYSHW=m'
	'CONFIG_F3RP70_SRAM=m'
	'CONFIG_F3RP70_RTC=m'
	'CONFIG_F3RP70_BUS=m'
	'CONFIG_F3RP70_M3SYSCTL=m'
	'CONFIG_F3RP70_M3IO=m'
	'CONFIG_F3RP70_M3CPU=m'
	'CONFIG_F3RP70_M3RAS=m'
	'CONFIG_F3RP70_M3DEV=m'
	'CONFIG_F3RP70_M3WDT=m'
	'CONFIG_F3RP70_M3MCOM=m'
	'CONFIG_F3RP70_M3FLNET=m'
	'CONFIG_F3RP70_PHY_DUMP=m'
	'# CONFIG_PM is not set'
	'# CONFIG_CPU_IDLE is not set'
	'# CONFIG_CPU_FREQ is not set'
	'CONFIG_MTD_OF_PARTS=y'
	'# CONFIG_MTD_PARTITIONED_MASTER is not set'
	'# CONFIG_RTC_INTF_DEV_UIE_EMUL is not set'
	'# CONFIG_WATCHDOG_NOWAYOUT is not set'
)
if [ "$F3RP70_RT" = "1" ]; then
	REQUIRED_CFG+=('CONFIG_PREEMPT_RT=y')
fi

MISSING=0
for item in "${REQUIRED_CFG[@]}"; do
	if ! grep -Fxq "$item" "$CFG"; then
		echo "[kernel] ERROR: missing required .config entry: $item" >&2
		MISSING=$((MISSING + 1))
	fi
done
if [ "$F3RP70_RT" != "1" ] && grep -Eq '^CONFIG_PREEMPT_RT=' "$CFG"; then
	echo "[kernel] ERROR: CONFIG_PREEMPT_RT must not be enabled when F3RP70_RT=0" >&2
	MISSING=$((MISSING + 1))
fi
if grep -Eq '^CONFIG_CPUFREQ_DT=' "$CFG"; then
	echo "[kernel] ERROR: CONFIG_CPUFREQ_DT must not be enabled" >&2
	MISSING=$((MISSING + 1))
fi
if [ "$MISSING" -ne 0 ]; then
	echo "[kernel] ERROR: $MISSING required .config entries failed" >&2
	exit 1
fi
echo "[kernel] .config check PASSED (${#REQUIRED_CFG[@]} entries verified)"

echo "[kernel] building zImage, xilinx/zynq-f3rp70.dtb, and modules (-j$JOBS)"
make -C "$KWORK" ARCH=arm CROSS_COMPILE="$CROSS_COMPILE" O="$KOUT" -j"$JOBS" \
	zImage xilinx/zynq-f3rp70.dtb modules

echo "[kernel] strict W=1 -Werror verification on drivers/f3rp70/"
rm -f "$KOUT"/drivers/f3rp70/*/*.o "$KOUT"/drivers/f3rp70/*/*.ko "$KOUT"/drivers/f3rp70/*/*.mod.o
make -C "$KWORK" ARCH=arm CROSS_COMPILE="$CROSS_COMPILE" O="$KOUT" -j"$JOBS" \
	W=1 KCFLAGS=-Werror drivers/f3rp70/
make -C "$KWORK" ARCH=arm CROSS_COMPILE="$CROSS_COMPILE" O="$KOUT" -j"$JOBS" modules

KREL="$(tr -d '[:space:]' < "$KOUT/include/config/kernel.release")"
echo "[kernel] kernelrelease=$KREL"
echo "$KREL" > "$ARTDIR/kernelrelease"

make -C "$KWORK" ARCH=arm CROSS_COMPILE="$CROSS_COMPILE" O="$KOUT" \
	INSTALL_MOD_PATH="$MODSTAGE" modules_install >/dev/null
rm -f "$MODSTAGE/lib/modules/$KREL/build" "$MODSTAGE/lib/modules/$KREL/source"

# Verify all 13 F3RP70 modules exist and are intree: Y
KO_COUNT=0
for ko in "$MODSTAGE/lib/modules/$KREL/kernel/drivers/f3rp70"/*/*.ko; do
	[ -f "$ko" ] || continue
	KO_COUNT=$((KO_COUNT + 1))
	if ! /sbin/modinfo "$ko" | grep -Eq '^intree:[[:space:]]+Y$'; then
		echo "[kernel] ERROR: module not intree=Y: $ko" >&2
		exit 1
	fi
done
if [ "$KO_COUNT" -ne 13 ]; then
	echo "[kernel] ERROR: expected 13 f3rp70 .ko modules, found $KO_COUNT" >&2
	exit 1
fi
echo "[kernel] verified 13/13 F3RP70 modules intree=Y"

if [ ! -f "$MODSTAGE/lib/modules/$KREL/kernel/net/ipv6/sit.ko" ]; then
	echo "[kernel] ERROR: expected modular sit.ko not found" >&2
	exit 1
fi
echo "[kernel] verified sit.ko built as module (sit0@NONE hidden by default)"

cp "$KOUT/arch/arm/boot/zImage" "$ARTDIR/zImage"
cp "$KOUT/arch/arm/boot/dts/xilinx/zynq-f3rp70.dtb" "$ARTDIR/zynq-f3rp70.dtb"
cp "$CFG" "$ARTDIR/kernel.config"

# Build f3rp70-phy-dump CLI with NEON + 64-bit time_t
echo "[kernel] building f3rp70-phy-dump CLI (NEON + time64)"
PHY_BUILD="$BUILD_DIR/phy-dump"
rm -rf "$PHY_BUILD"
cp -a "$F3RP70_BSP_DIR/tools/f3rp70-phy-dump" "$PHY_BUILD"
make -C "$PHY_BUILD" \
	CC="${CROSS_COMPILE}gcc" \
	UAPI_DIR="$F3RP70_BSP_DIR/drivers/f3rp70/f3rp70-phy-dump" \
	CFLAGS="-O2 -mcpu=cortex-a9 -mfpu=neon -mfloat-abi=hard -D_FILE_OFFSET_BITS=64 -D_TIME_BITS=64"
cp "$PHY_BUILD/f3rp70-phy-dump" "$ARTDIR/f3rp70-phy-dump"

# Verify NEON and 64-bit time_t on f3rp70-phy-dump
readelf -A "$ARTDIR/f3rp70-phy-dump" | grep -q 'Tag_Advanced_SIMD_arch: NEONv1'
if readelf --dyn-syms -W "$ARTDIR/f3rp70-phy-dump" | awk '$7=="UND"{print $8}' | grep -Eq '^(clock_gettime|gettimeofday|time|gmtime_r|localtime_r|stat|lstat|fstat|stat64)@'; then
	echo "[kernel] ERROR: legacy 32-bit time_t symbol detected in f3rp70-phy-dump" >&2
	exit 1
fi
echo "[kernel] f3rp70-phy-dump verified (NEONv1, zero 32-bit time_t symbols)"

ls -lh "$ARTDIR/zImage" "$ARTDIR/zynq-f3rp70.dtb" "$ARTDIR/f3rp70-phy-dump"
