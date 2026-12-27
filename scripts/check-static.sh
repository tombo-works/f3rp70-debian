#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Tombo Works
# SPDX-License-Identifier: Apache-2.0
#
# Static checks: shell syntax, shellcheck, forbidden proprietary/secret artifacts, whitespace.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

POSIX_SCRIPTS=(
	overlay/usr/local/sbin/f3rp70-overlay-init
	overlay/usr/local/sbin/f3rp70-overlay
	overlay/usr/local/sbin/f3rp70-rtc-sync
	overlay/usr/local/sbin/f3rp70-growroot
	overlay/usr/local/sbin/f3rp70-firstboot-ssh-keys
)

BASH_SCRIPTS=(
	scripts/common.sh
	scripts/fetch-sources.sh
	scripts/build-kernel.sh
	scripts/build-rootfs.sh
	scripts/rootfs-customize.sh
	scripts/build-image.sh
	scripts/build-release-assets.sh
	scripts/check-static.sh
)

echo "[check] POSIX sh -n on target runtime scripts"
sh -n "${POSIX_SCRIPTS[@]}"

echo "[check] bash -n on host build scripts"
bash -n "${BASH_SCRIPTS[@]}"

echo "[check] shellcheck on all shell scripts"
if ! command -v shellcheck >/dev/null 2>&1; then
	echo "[check] ERROR: shellcheck is required" >&2
	exit 1
fi
shellcheck -x -P scripts "${POSIX_SCRIPTS[@]}" "${BASH_SCRIPTS[@]}"

echo "[check] checking forbidden files or secrets"
if find . \( -path './.git' -o -path './build' -o -path './out' -o -path './dl' \) -prune -o \
	\( -name 'libm3.so*' -o -name 'libert3dgc*' -o -name 'ert3dgsd' -o -name 'ssh_host_*_key' -o -name 'id_ed25519' -o -name 'id_rsa' \) \
	-print | grep -q .; then
	echo "[check] ERROR: forbidden binary or private key found" >&2
	exit 1
fi

if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
	git diff --check
fi

echo "[check] OK"
