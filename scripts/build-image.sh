#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Tombo Works
# SPDX-License-Identifier: Apache-2.0
#
# Assemble MBR 2-partition SD image via rootless unshare + genimage and verify output.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="${BUILD_DIR:-$ROOT_DIR/build}"
OUT_DIR="${OUT_DIR:-$ROOT_DIR/out}"
ARTDIR="$BUILD_DIR/artifacts"

# shellcheck source=common.sh
source "$ROOT_DIR/scripts/common.sh"
load_versions "$ROOT_DIR/config/versions.mk"
verify_rt_consistency "$ARTDIR" "$F3RP70_RT"

VERSION="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")"
KREL="$(tr -d '[:space:]' < "$ARTDIR/kernelrelease")"
RT_TAG="rt"
if [ "$F3RP70_RT" != "1" ]; then
	RT_TAG="nonrt"
fi
IMAGE_NAME="f3rp70-debian-${VERSION}-trixie-armhf-${RT_TAG}.img"

GEN_IN="$BUILD_DIR/genimage-input"
GEN_TMP="$BUILD_DIR/genimage-tmp"
ROOT_TREE="$BUILD_DIR/rootfs-tree"
GEN_CFG="$BUILD_DIR/genimage.cfg"

IMG="$OUT_DIR/$IMAGE_NAME"
BOOT_VFAT="$OUT_DIR/boot.vfat"
ROOT_EXT4="$OUT_DIR/rootfs.ext4"

VERIFIED=0
cleanup_image_intermediates() {
	rm -f "$BOOT_VFAT" "$ROOT_EXT4"
	if [ "$VERIFIED" -ne 1 ]; then
		rm -f "$IMG" "${IMG}.sha256"
	fi
}
trap cleanup_image_intermediates EXIT

mkdir -p "$OUT_DIR" "$GEN_IN"
if [ -d "$ROOT_TREE" ] || [ -d "$GEN_TMP" ]; then
	unshare --user --map-root-user --map-auto -- rm -rf "$ROOT_TREE" "$GEN_TMP"
fi
mkdir -p "$GEN_TMP" "$ROOT_TREE"

cp "$ROOT_DIR/boot/uEnv.txt" "$GEN_IN/uEnv.txt"
cp "$ARTDIR/zImage" "$GEN_IN/zImage"
cp "$ARTDIR/zynq-f3rp70.dtb" "$GEN_IN/zynq-f3rp70.dtb"

sed \
	-e "s|@BOOT_SIZE_MB@|${BOOT_SIZE_MB}|g" \
	-e "s|@ROOTFS_SIZE_MB@|${ROOTFS_SIZE_MB}|g" \
	-e "s|@IMAGE_NAME@|${IMAGE_NAME}|g" \
	"$ROOT_DIR/config/genimage.cfg.in" > "$GEN_CFG"

echo "[image] extracting rootfs.tar and running genimage inside user namespace (rootless)"
# shellcheck disable=SC2016
unshare --user --map-root-user --map-auto -- /bin/bash -euo pipefail -c '
	trap '\''rm -rf "$2" "$3"'\'' EXIT
	tar --numeric-owner --exclude="./dev/*" -xf "$1" -C "$2"
	mkdir -p "$2/dev"
	genimage \
		--rootpath "$2" \
		--tmppath "$3" \
		--inputpath "$4" \
		--outputpath "$5" \
		--config "$6"
' _ "$ARTDIR/rootfs.tar" "$ROOT_TREE" "$GEN_TMP" "$GEN_IN" "$OUT_DIR" "$GEN_CFG"

echo "[image] verifying partition table, FAT32 p1, and ext4 p2 (debugfs)"
/sbin/sfdisk -l "$IMG"

# Verify FAT32 boot partition contents
for f in uEnv.txt zImage zynq-f3rp70.dtb; do
	if ! mdir -b -i "$BOOT_VFAT" ::/ | grep -Fxq "::/${f}"; then
		echo "[image] ERROR: missing ${f} in boot.vfat" >&2
		exit 1
	fi
done

# Verify ext4 ownership/setuid/files/cleanliness via debugfs
debugfs_stat() {
	/sbin/debugfs -R "stat $1" "$ROOT_EXT4" 2>/dev/null
}

# 1. /usr/bin/sudo must be 04755 root:root
SUDO_STAT="$(debugfs_stat /usr/bin/sudo)"
echo "$SUDO_STAT" | grep -q 'Mode:  04755' || { echo "[image] ERROR: /usr/bin/sudo missing setuid 04755" >&2; echo "$SUDO_STAT" >&2; exit 1; }
echo "$SUDO_STAT" | grep -q 'User:     0   Group:     0' || { echo "[image] ERROR: /usr/bin/sudo not owned by root:root" >&2; echo "$SUDO_STAT" >&2; exit 1; }

# 2. /home/ert3 owned by 1000:1000
ERT3_STAT="$(debugfs_stat /home/ert3)"
echo "$ERT3_STAT" | grep -q 'User:  1000   Group:  1000' || { echo "[image] ERROR: /home/ert3 not owned by 1000:1000" >&2; echo "$ERT3_STAT" >&2; exit 1; }

# 2b. Verify root:root (0:0) ownership and non-group/world-writable modes on /etc, overlays, and /lib/modules
verify_root_mode() {
	local path="$1"
	local expected_mode="$2"
	local st
	st="$(debugfs_stat "$path")"
	echo "$st" | grep -q 'User:     0   Group:     0' || { echo "[image] ERROR: $path is not owned by 0:0" >&2; echo "$st" >&2; exit 1; }
	echo "$st" | grep -q "Mode:  ${expected_mode}" || { echo "[image] ERROR: $path does not have mode ${expected_mode}" >&2; echo "$st" >&2; exit 1; }
}
verify_root_mode /etc 0755
verify_root_mode /etc/f3rp70-debian-release 0644
verify_root_mode /etc/ssh 0755
verify_root_mode /etc/ssh/sshd_config.d 0755
verify_root_mode /etc/ssh/sshd_config.d/50-f3rp70.conf 0644
verify_root_mode /etc/systemd/system 0755
verify_root_mode /etc/systemd/system/f3rp70-os-led.service 0644
verify_root_mode /lib/modules 0755
verify_root_mode "/lib/modules/${KREL}" 0755
verify_root_mode "/lib/modules/${KREL}/kernel/drivers/f3rp70/f3rp70-bus/f3rp70-bus.ko" 0644

# 2c. Verify /etc/machine-id is empty (Size: 0) for per-device first-boot generation
MID_STAT="$(debugfs_stat /etc/machine-id)"
echo "$MID_STAT" | grep -Eq 'Size:[[:space:]]+0([[:space:]]|$)' || { echo "[image] ERROR: /etc/machine-id must be empty (Size: 0)" >&2; echo "$MID_STAT" >&2; exit 1; }

# 3. Required scripts, runtime binaries, mountpoints, configs, and CLI
for p in \
	/usr/local/sbin/f3rp70-overlay-init \
	/usr/local/sbin/f3rp70-overlay \
	/usr/local/sbin/f3rp70-rtc-sync \
	/usr/local/sbin/f3rp70-growroot \
	/usr/local/sbin/f3rp70-firstboot-ssh-keys \
	/usr/local/bin/f3rp70-phy-dump \
	/usr/sbin/hwclock \
	/usr/bin/growpart \
	/usr/sbin/resize2fs \
	/usr/sbin/chronyd \
	/usr/sbin/sshd \
	/usr/sbin/nft \
	/usr/lib/sysctl.d/50-default.conf \
	/lib/modules/${KREL}/kernel/net/ipv6/sit.ko \
	/etc/udev/rules.d/99-f3rp70.rules \
	/etc/modules-load.d/f3rp70.conf \
	/etc/modprobe.d/f3rp70.conf \
	/etc/systemd/network/10-eth0.network \
	/etc/systemd/network/20-eth1.network \
	/etc/systemd/system/f3rp70-root-noatime.service \
	/etc/systemd/system/f3rp70-os-led.service \
	/etc/systemd/system/multi-user.target.wants/f3rp70-os-led.service \
	/rootfs.ro /rootfs.rw /rootfs; do
	if ! debugfs_stat "$p" | grep -q '^Inode:'; then
		echo "[image] ERROR: missing path in rootfs.ext4: $p" >&2
		exit 1
	fi
done

# 4. Zero pre-baked SSH host keys
if /sbin/debugfs -R "ls /etc/ssh" "$ROOT_EXT4" 2>/dev/null | grep -q 'ssh_host_'; then
	echo "[image] ERROR: pre-baked SSH host keys found in rootfs.ext4" >&2
	exit 1
fi

# 5. Zero proprietary Yokogawa binaries
for bad in /usr/lib/libm3.so.1 /usr/local/lib/libm3.so.1 /usr/sbin/ert3dgsd; do
	if debugfs_stat "$bad" | grep -q '^Inode:'; then
		echo "[image] ERROR: prohibited proprietary file found: $bad" >&2
		exit 1
	fi
done

# 6. Verify 13 F3RP70 kernel modules present in rootfs
MOD_LIST="$(/sbin/debugfs -R "ls /lib/modules/${KREL}/kernel/drivers/f3rp70" "$ROOT_EXT4" 2>/dev/null)"
for drv in f3rp70-syshw f3rp70-sram f3rp70-rtc f3rp70-bus f3rp70-m3sysctl f3rp70-m3io f3rp70-m3cpu f3rp70-m3ras f3rp70-m3dev f3rp70-m3wdt f3rp70-m3mcom f3rp70-m3flnet f3rp70-phy-dump; do
	echo "$MOD_LIST" | grep -q "$drv" || { echo "[image] ERROR: missing module dir $drv in rootfs.ext4" >&2; exit 1; }
done

# 7. Verify NSS modules configured in /etc/nsswitch.conf and no duplicate root LABEL in /etc/fstab
NSSWITCH="$(/sbin/debugfs -R "cat /etc/nsswitch.conf" "$ROOT_EXT4" 2>/dev/null)"
for mod in resolve myhostname systemd; do
	echo "$NSSWITCH" | grep -qw "$mod" || { echo "[image] ERROR: missing NSS module '$mod' in /etc/nsswitch.conf" >&2; exit 1; }
done
if /sbin/debugfs -R "cat /etc/fstab" "$ROOT_EXT4" 2>/dev/null | grep -Eq '^[[:space:]]*LABEL=F3RP70ROOT'; then
	echo "[image] ERROR: /etc/fstab must not mount / via LABEL=F3RP70ROOT" >&2
	exit 1
fi

# 8. Verify GPL/license copyright files are preserved inside the rootfs
for lic_path in \
	/usr/share/common-licenses/GPL-2 \
	/usr/share/common-licenses/GPL-3 \
	/usr/share/doc/base-files/copyright \
	/usr/share/doc/libc6/copyright; do
	if ! debugfs_stat "$lic_path" | grep -q '^Inode:'; then
		echo "[image] ERROR: missing license/copyright file in rootfs.ext4: $lic_path" >&2
		exit 1
	fi
done
DOC_COUNT="$(/sbin/debugfs -R "ls -p /usr/share/doc" "$ROOT_EXT4" 2>/dev/null | grep -c '^/[0-9]' || true)"
if [ "$DOC_COUNT" -lt 50 ]; then
	echo "[image] ERROR: unexpected low entry count in /usr/share/doc ($DOC_COUNT < 50)" >&2
	exit 1
fi

(cd "$OUT_DIR" && sha256sum "$IMAGE_NAME" > "${IMAGE_NAME}.sha256")
VERIFIED=1
rm -f "$BOOT_VFAT" "$ROOT_EXT4"

echo "[image] ALL VERIFICATIONS PASSED:"
cat "${IMG}.sha256"
ls -lh "$IMG"
