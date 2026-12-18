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

# shellcheck source=common.sh
source "$ROOT_DIR/scripts/common.sh"
load_versions "$ROOT_DIR/config/versions.mk"

: "${F3RP70_BSP_DIR:=$BUILD_DIR/f3rp70-bsp}"
abspath_if_set F3RP70_BSP_DIR
verify_rt_consistency "$ARTDIR" "$F3RP70_RT"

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
cp "$ROOT_DIR/scripts/rootfs-customize.sh" "$CUSTOMIZE_HOOK"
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
