#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Tombo Works
# SPDX-License-Identifier: Apache-2.0
#
# Fetch and verify linux-cip, optional PREEMPT_RT patch, f3rp70-linux-bsp, and Debian keyring.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DL_DIR="${DL_DIR:-$ROOT_DIR/dl}"
BUILD_DIR="${BUILD_DIR:-$ROOT_DIR/build}"

# shellcheck source=common.sh
source "$ROOT_DIR/scripts/common.sh"
load_versions "$ROOT_DIR/config/versions.mk"

: "${LINUX_CIP_GIT_DIR:=}"
: "${RT_PATCH_LOCAL:=}"
: "${F3RP70_BSP_DIR:=}"
: "${LINUX_CIP_SHA256:=}"
: "${F3RP70_BSP_SHA256:=}"

abspath_if_set LINUX_CIP_GIT_DIR
abspath_if_set RT_PATCH_LOCAL
abspath_if_set F3RP70_BSP_DIR

mkdir -p "$DL_DIR" "$BUILD_DIR"

# 1. linux-cip source
LINUX_TAR="$DL_DIR/linux-cip-${LINUX_CIP_TAG}.tar.gz"
if [ -n "$LINUX_CIP_GIT_DIR" ]; then
	if [ ! -d "$LINUX_CIP_GIT_DIR" ]; then
		echo "[fetch] ERROR: LINUX_CIP_GIT_DIR not found: $LINUX_CIP_GIT_DIR" >&2
		exit 1
	fi
	if ! git -C "$LINUX_CIP_GIT_DIR" rev-parse --verify --quiet "${LINUX_CIP_COMMIT}^{commit}" >/dev/null; then
		echo "[fetch] ERROR: commit ${LINUX_CIP_COMMIT} not found in $LINUX_CIP_GIT_DIR" >&2
		exit 1
	fi
	if [ ! -f "$LINUX_TAR" ]; then
		echo "[fetch] archiving linux-cip ${LINUX_CIP_COMMIT} from local git: $LINUX_CIP_GIT_DIR"
		git -C "$LINUX_CIP_GIT_DIR" archive --format=tar.gz \
			--prefix="linux-cip-${LINUX_CIP_TAG}/" \
			-o "${LINUX_TAR}.tmp" "$LINUX_CIP_COMMIT"
		mv "${LINUX_TAR}.tmp" "$LINUX_TAR"
	fi
else
	if [ ! -f "$LINUX_TAR" ]; then
		echo "[fetch] downloading $LINUX_CIP_URL"
		curl -fL --retry 3 -o "${LINUX_TAR}.tmp" "$LINUX_CIP_URL"
		mv "${LINUX_TAR}.tmp" "$LINUX_TAR"
	fi
	if [ -n "$LINUX_CIP_SHA256" ]; then
		echo "${LINUX_CIP_SHA256}  ${LINUX_TAR}" | sha256sum -c -
	else
		echo "[fetch] WARNING: LINUX_CIP_SHA256 is unset; skipping linux-cip tarball checksum verification" >&2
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
	if [ -n "$F3RP70_BSP_SHA256" ]; then
		echo "${F3RP70_BSP_SHA256}  ${BSP_TAR}" | sha256sum -c -
	else
		echo "[fetch] WARNING: F3RP70_BSP_SHA256 is unset; skipping BSP tarball checksum verification" >&2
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
