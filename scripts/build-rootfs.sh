#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Tombo Works
# SPDX-License-Identifier: Apache-2.0
#
# Build Debian 13 (trixie/armhf) rootfs.tar using rootless mmdebstrap (--mode=unshare).

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="${BUILD_DIR:-$ROOT_DIR/build}"
MODSTAGE="$BUILD_DIR/staging-modules"
ARTDIR="$BUILD_DIR/artifacts"

: "${F3RP70_BSP_DIR:=$BUILD_DIR/f3rp70-bsp}"
: "${DEBIAN_SUITE:=trixie}"
: "${DEBIAN_ARCH:=armhf}"
: "${DEBIAN_MIRROR:=https://deb.debian.org/debian}"
: "${DEBIAN_SEC_MIRROR:=https://deb.debian.org/debian-security}"
: "${F3RP70_RT:=1}"

VERSION="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")"
KREL="$(tr -d '[:space:]' < "$ARTDIR/kernelrelease")"
BSP_VER="$(tr -d '[:space:]' < "$F3RP70_BSP_DIR/VERSION")"

if [ ! -d "$MODSTAGE/lib/modules/$KREL" ]; then
	echo "[rootfs] ERROR: kernel modules not found for $KREL; run build-kernel.sh first" >&2
	exit 1
fi

PKGS="$(grep -Ev '^[[:space:]]*(#|$)' "$ROOT_DIR/config/mmdebstrap/packages.txt" | paste -sd, -)"
ROOTFS_TAR="$ARTDIR/rootfs.tar"

KEYRING_GPG="$BUILD_DIR/keyrings/usr/share/keyrings/debian-archive-keyring.gpg"
if [ ! -f "$KEYRING_GPG" ]; then
	echo "[rootfs] ERROR: missing Debian archive keyring: $KEYRING_GPG (run fetch-sources.sh first)" >&2
	exit 1
fi

# Stage hook inputs and keyring under world-readable /tmp so mmdebstrap's unshared
# subuid can read them even when $HOME has restrictive permissions (0700/0750).
TMP_STAGE="$(mktemp -d /tmp/f3rp70-debian-stage.XXXXXX)"
trap 'rm -rf "$TMP_STAGE"' EXIT
mkdir -p "$TMP_STAGE/modules" "$TMP_STAGE/bsp-userspace" "$TMP_STAGE/bin" "$TMP_STAGE/completions" "$TMP_STAGE/overlay"
cp "$KEYRING_GPG" "$TMP_STAGE/debian-archive-keyring.gpg"
cp -a "$MODSTAGE/lib/modules/$KREL" "$TMP_STAGE/modules/"
cp -a "$F3RP70_BSP_DIR/userspace/." "$TMP_STAGE/bsp-userspace/"
cp "$ARTDIR/f3rp70-phy-dump" "$TMP_STAGE/bin/f3rp70-phy-dump"
if [ -f "$F3RP70_BSP_DIR/tools/f3rp70-phy-dump/completion/bash/f3rp70-phy-dump" ]; then
	cp "$F3RP70_BSP_DIR/tools/f3rp70-phy-dump/completion/bash/f3rp70-phy-dump" "$TMP_STAGE/completions/f3rp70-phy-dump.bash"
fi
if [ -f "$F3RP70_BSP_DIR/tools/f3rp70-phy-dump/completion/zsh/_f3rp70-phy-dump" ]; then
	cp "$F3RP70_BSP_DIR/tools/f3rp70-phy-dump/completion/zsh/_f3rp70-phy-dump" "$TMP_STAGE/completions/_f3rp70-phy-dump"
fi
cp -a "$ROOT_DIR/overlay/." "$TMP_STAGE/overlay/"

CUSTOMIZE_HOOK="$TMP_STAGE/customize.sh"
cat > "$CUSTOMIZE_HOOK" << 'HOOK_EOF'
#!/usr/bin/env bash
set -euo pipefail
TARGET="$1"

# 1. Install kernel modules and run depmod
mkdir -p "$TARGET/lib/modules"
cp -a "$TMP_STAGE/modules/$KREL" "$TARGET/lib/modules/"
chroot "$TARGET" depmod "$KREL"

# 2. Install BSP userspace rules/configs and f3rp70-phy-dump CLI
install -D -m 0644 "$TMP_STAGE/bsp-userspace/udev/99-f3rp70.rules" \
	"$TARGET/etc/udev/rules.d/99-f3rp70.rules"
install -D -m 0644 "$TMP_STAGE/bsp-userspace/modules-load.d/f3rp70.conf" \
	"$TARGET/etc/modules-load.d/f3rp70.conf"
install -D -m 0644 "$TMP_STAGE/bsp-userspace/modprobe.d/f3rp70.conf" \
	"$TARGET/etc/modprobe.d/f3rp70.conf"
install -D -m 0755 "$TMP_STAGE/bin/f3rp70-phy-dump" \
	"$TARGET/usr/local/bin/f3rp70-phy-dump"
if [ -f "$TMP_STAGE/completions/f3rp70-phy-dump.bash" ]; then
	install -D -m 0644 "$TMP_STAGE/completions/f3rp70-phy-dump.bash" \
		"$TARGET/usr/share/bash-completion/completions/f3rp70-phy-dump"
fi
if [ -f "$TMP_STAGE/completions/_f3rp70-phy-dump" ]; then
	install -D -m 0644 "$TMP_STAGE/completions/_f3rp70-phy-dump" \
		"$TARGET/usr/share/zsh/site-functions/_f3rp70-phy-dump"
fi

# 3. Install f3rp70-debian overlay configs, systemd units, and clean-room scripts
cp -a "$TMP_STAGE/overlay/etc/." "$TARGET/etc/"
for s in "$TMP_STAGE/overlay/usr/local/sbin"/*; do
	install -D -m 0755 "$s" "$TARGET/usr/local/sbin/$(basename "$s")"
done

# 4. Pre-create OverlayFS mountpoints (usable even when / is mounted ro)
mkdir -p "$TARGET/rootfs.ro" "$TARGET/rootfs.rw" "$TARGET/rootfs" "$TARGET/var/lib/f3rp70"
chmod 0755 "$TARGET/rootfs.ro" "$TARGET/rootfs.rw" "$TARGET/rootfs" "$TARGET/var/lib/f3rp70"

# 5. Locale & timezone (UTC)
if [ -f "$TARGET/etc/locale.gen" ]; then
	sed -i 's/^# *en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' "$TARGET/etc/locale.gen"
	chroot "$TARGET" locale-gen
fi
printf 'LANG=C.UTF-8\n' > "$TARGET/etc/default/locale"
ln -sfn /usr/share/zoneinfo/UTC "$TARGET/etc/localtime"
printf 'UTC\n' > "$TARGET/etc/timezone"

# 6. Accounts (matching Yokogawa F3RP70 convention; root SSH disabled)
if ! chroot "$TARGET" id -u ert3 >/dev/null 2>&1; then
	chroot "$TARGET" useradd -m -u 1000 -s /bin/bash -G sudo,dialout,adm ert3
fi
printf 'root:root_ert3\nert3:user_ert3\n' | chroot "$TARGET" chpasswd

# 7. Configure systemd services
chroot "$TARGET" systemctl enable \
	systemd-networkd.service \
	systemd-resolved.service \
	ssh.service \
	chrony.service \
	f3rp70-rtc-sync.service \
	f3rp70-firstboot-ssh-keys.service \
	f3rp70-growroot.service

# Point /etc/resolv.conf to systemd-resolved stub
ln -sfn /run/systemd/resolve/stub-resolv.conf "$TARGET/etc/resolv.conf"

# Ensure /var/log/journal does not exist so journald stays volatile (32M cap) by default
rm -rf "$TARGET/var/log/journal"

# 8. Strip SSH host keys & machine-id so each device generates unique credentials on first boot
rm -f "$TARGET"/etc/ssh/ssh_host_*_key*
: > "$TARGET/etc/machine-id"

# 9. Write clean target /etc/apt/sources.list (uses target's debian-archive-keyring)
cat > "$TARGET/etc/apt/sources.list" << APT_EOF
deb ${DEBIAN_MIRROR} ${DEBIAN_SUITE} main
deb ${DEBIAN_MIRROR} ${DEBIAN_SUITE}-updates main
deb ${DEBIAN_SEC_MIRROR} ${DEBIAN_SUITE}-security main
APT_EOF

# 10. Record image metadata
cat > "$TARGET/etc/f3rp70-debian-release" << META_EOF
F3RP70_DEBIAN_VERSION=${VERSION}
DEBIAN_SUITE=${DEBIAN_SUITE}
DEBIAN_ARCH=${DEBIAN_ARCH}
KERNEL_RELEASE=${KREL}
F3RP70_BSP_VERSION=${BSP_VER}
F3RP70_RT=${F3RP70_RT}
META_EOF

# 11. Clean apt caches to keep image compact
rm -rf "$TARGET/var/lib/apt/lists"/* "$TARGET/var/cache/apt/archives"/*.deb \
	"$TARGET/var/cache/apt/archives/partial"/*
HOOK_EOF
chmod -R a+rX "$TMP_STAGE"
chmod 0755 "$CUSTOMIZE_HOOK"

TMP_KEYRING="$TMP_STAGE/debian-archive-keyring.gpg"
echo "[rootfs] running mmdebstrap --mode=unshare (${DEBIAN_SUITE}/${DEBIAN_ARCH})"
rm -rf "$ROOTFS_TAR" "${ROOTFS_TAR}.tmp"
export TMP_STAGE KREL VERSION DEBIAN_SUITE DEBIAN_ARCH DEBIAN_MIRROR DEBIAN_SEC_MIRROR BSP_VER F3RP70_RT

mmdebstrap \
	--mode=unshare \
	--format=tar \
	--architectures="$DEBIAN_ARCH" \
	--variant=minbase \
	--keyring="$TMP_KEYRING" \
	--include="$PKGS" \
	--customize-hook="$CUSTOMIZE_HOOK" \
	"$DEBIAN_SUITE" \
	"${ROOTFS_TAR}.tmp" \
	"deb [signed-by=${TMP_KEYRING}] ${DEBIAN_MIRROR} ${DEBIAN_SUITE} main" \
	"deb [signed-by=${TMP_KEYRING}] ${DEBIAN_MIRROR} ${DEBIAN_SUITE}-updates main" \
	"deb [signed-by=${TMP_KEYRING}] ${DEBIAN_SEC_MIRROR} ${DEBIAN_SUITE}-security main"

mv "${ROOTFS_TAR}.tmp" "$ROOTFS_TAR"
ls -lh "$ROOTFS_TAR"
