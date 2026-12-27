#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Tombo Works
# SPDX-License-Identifier: Apache-2.0
#
# mmdebstrap --customize-hook script for Yokogawa F3RP70-2L Debian 13 (trixie/armhf).
# Runs inside mmdebstrap's unshared user namespace with TARGET as $1 and
# staged inputs exported via TMP_STAGE and metadata env vars.

set -euo pipefail
umask 0022

TARGET="$1"

: "${TMP_STAGE:?TMP_STAGE must be set}"
: "${KREL:?KREL must be set}"
: "${VERSION:?VERSION must be set}"
: "${DEBIAN_SUITE:?DEBIAN_SUITE must be set}"
: "${DEBIAN_ARCH:?DEBIAN_ARCH must be set}"
: "${DEBIAN_MIRROR:?DEBIAN_MIRROR must be set}"
: "${DEBIAN_SEC_MIRROR:?DEBIAN_SEC_MIRROR must be set}"
: "${BSP_VER:?BSP_VER must be set}"
: "${F3RP70_RT:?F3RP70_RT must be set}"

# 1. Install kernel modules with clean root:root ownership and run depmod
mkdir -p "$TARGET/lib/modules"
cp -r --no-preserve=ownership "$TMP_STAGE/modules/$KREL" "$TARGET/lib/modules/"
chown -R 0:0 "$TARGET/lib/modules/$KREL"
chmod -R go-w "$TARGET/lib/modules/$KREL"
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

# 3. Install f3rp70-debian overlay configs, systemd units, and runtime scripts
#    Install file-by-file so unshare does not copy host UID (65534:65534) or 0775 onto /etc.
while IFS= read -r rel; do
	[ -n "$rel" ] || continue
	install -D -m 0644 "$TMP_STAGE/overlay/etc/$rel" "$TARGET/etc/$rel"
done < <(cd "$TMP_STAGE/overlay/etc" && find . -type f -printf '%P\n' | LC_ALL=C sort)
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
	f3rp70-growroot.service \
	f3rp70-root-noatime.service \
	f3rp70-os-led.service

# Disable background timers that wear SD cards, consume OverlayFS tmpfs, or add RT jitter
for t in \
	apt-daily.timer \
	apt-daily-upgrade.timer \
	dpkg-db-backup.timer \
	e2scrub_all.timer; do
	if [ -e "$TARGET/usr/lib/systemd/system/$t" ] || [ -e "$TARGET/lib/systemd/system/$t" ]; then
		chroot "$TARGET" systemctl disable "$t"
	fi
done

# Avoid 120s boot stalls / --failed when neither Ethernet port is linked at power-on
chroot "$TARGET" systemctl mask systemd-networkd-wait-online.service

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
