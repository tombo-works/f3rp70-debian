#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Tombo Works
# SPDX-License-Identifier: Apache-2.0
#
# Fetch and verify linux-cip, optional PREEMPT_RT patch, and f3rp70-linux-bsp.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DL_DIR="${DL_DIR:-$ROOT_DIR/dl}"
BUILD_DIR="${BUILD_DIR:-$ROOT_DIR/build}"

# Load defaults from versions.mk when run directly
: "${LINUX_CIP_TAG:=v6.12.111-cip32}"
: "${LINUX_CIP_COMMIT:=f721d8d6df5972522a35438cf356d6a41836aff1}"
: "${LINUX_CIP_URL:=https://git.kernel.org/pub/scm/linux/kernel/git/cip/linux-cip.git/snapshot/linux-cip-${LINUX_CIP_TAG}.tar.gz}"
: "${RT_PATCH_FILE:=patch-6.12.111-rt21.patch.xz}"
: "${RT_PATCH_URL:=https://cdn.kernel.org/pub/linux/kernel/projects/rt/6.12/older/${RT_PATCH_FILE}}"
: "${RT_PATCH_SHA256:=8b9b7b59f0372e1e70b5fd99729765d335928ef0a0196fb1e869afc45fc69b55}"
: "${F3RP70_BSP_VERSION:=0.1.0}"
: "${F3RP70_BSP_URL:=https://github.com/pojiro/f3rp70-linux-bsp/archive/refs/tags/v${F3RP70_BSP_VERSION}.tar.gz}"
: "${F3RP70_BSP_DIR:=}"
: "${F3RP70_RT:=1}"
: "${LINUX_CIP_GIT_DIR:=}"
: "${RT_PATCH_LOCAL:=}"
: "${DEBIAN_KEYRING_DEB:=debian-archive-keyring_2025.1_all.deb}"
: "${DEBIAN_KEYRING_URL:=https://deb.debian.org/debian/pool/main/d/debian-archive-keyring/${DEBIAN_KEYRING_DEB}}"
: "${DEBIAN_KEYRING_SHA256:=9ea7778e443144ca490668737a8ab22dd3e748bb99e805e22ec055abeb3c7fac}"

mkdir -p "$DL_DIR" "$BUILD_DIR"

# 1. linux-cip source
LINUX_TAR="$DL_DIR/linux-cip-${LINUX_CIP_TAG}.tar.gz"
if [ ! -f "$LINUX_TAR" ]; then
	if [ -n "$LINUX_CIP_GIT_DIR" ] && [ -d "$LINUX_CIP_GIT_DIR" ]; then
		echo "[fetch] archiving linux-cip ${LINUX_CIP_COMMIT} from local git: $LINUX_CIP_GIT_DIR"
		git -C "$LINUX_CIP_GIT_DIR" archive --format=tar.gz \
			--prefix="linux-cip-${LINUX_CIP_TAG}/" \
			-o "${LINUX_TAR}.tmp" "$LINUX_CIP_COMMIT"
		mv "${LINUX_TAR}.tmp" "$LINUX_TAR"
	else
		echo "[fetch] downloading $LINUX_CIP_URL"
		curl -fL --retry 3 -o "${LINUX_TAR}.tmp" "$LINUX_CIP_URL"
		mv "${LINUX_TAR}.tmp" "$LINUX_TAR"
	fi
fi

# 2. Optional PREEMPT_RT patch (always SHA-256 verified)
if [ "$F3RP70_RT" = "1" ]; then
	RT_DEST="$DL_DIR/$RT_PATCH_FILE"
	if [ ! -f "$RT_DEST" ]; then
		if [ -n "$RT_PATCH_LOCAL" ] && [ -f "$RT_PATCH_LOCAL" ]; then
			echo "[fetch] copying local RT patch: $RT_PATCH_LOCAL"
			cp "$RT_PATCH_LOCAL" "${RT_DEST}.tmp"
			mv "${RT_DEST}.tmp" "$RT_DEST"
		else
			echo "[fetch] downloading $RT_PATCH_URL"
			curl -fL --retry 3 -o "${RT_DEST}.tmp" "$RT_PATCH_URL"
			mv "${RT_DEST}.tmp" "$RT_DEST"
		fi
	fi
	echo "${RT_PATCH_SHA256}  ${RT_DEST}" | sha256sum -c -
fi

# 3. f3rp70-linux-bsp
if [ -n "$F3RP70_BSP_DIR" ]; then
	if [ ! -x "$F3RP70_BSP_DIR/scripts/apply-to-kernel.sh" ]; then
		echo "[fetch] ERROR: F3RP70_BSP_DIR missing apply-to-kernel.sh: $F3RP70_BSP_DIR" >&2
		exit 1
	fi
	echo "[fetch] using local F3RP70_BSP_DIR=$F3RP70_BSP_DIR"
else
	BSP_TAR="$DL_DIR/f3rp70-linux-bsp-v${F3RP70_BSP_VERSION}.tar.gz"
	if [ ! -f "$BSP_TAR" ]; then
		echo "[fetch] downloading $F3RP70_BSP_URL"
		curl -fL --retry 3 -o "${BSP_TAR}.tmp" "$F3RP70_BSP_URL"
		mv "${BSP_TAR}.tmp" "$BSP_TAR"
	fi
	rm -rf "$BUILD_DIR/f3rp70-bsp"
	mkdir -p "$BUILD_DIR/f3rp70-bsp"
	tar -xzf "$BSP_TAR" -C "$BUILD_DIR/f3rp70-bsp" --strip-components=1
fi

# 4. Official Debian 13 (trixie) archive keyring (allows verified builds on Ubuntu hosts)
KEYRING_DEST="$DL_DIR/$DEBIAN_KEYRING_DEB"
if [ ! -f "$KEYRING_DEST" ]; then
	echo "[fetch] downloading $DEBIAN_KEYRING_URL"
	curl -fL --retry 3 -o "${KEYRING_DEST}.tmp" "$DEBIAN_KEYRING_URL"
	mv "${KEYRING_DEST}.tmp" "$KEYRING_DEST"
fi
echo "${DEBIAN_KEYRING_SHA256}  ${KEYRING_DEST}" | sha256sum -c -
rm -rf "$BUILD_DIR/keyrings"
mkdir -p "$BUILD_DIR/keyrings"
dpkg-deb -x "$KEYRING_DEST" "$BUILD_DIR/keyrings"

echo "[fetch] OK"
