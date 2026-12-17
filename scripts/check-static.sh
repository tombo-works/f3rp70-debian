#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Tombo Works
# SPDX-License-Identifier: Apache-2.0
#
# Static checks: shell syntax, forbidden proprietary/secret artifacts, whitespace.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

echo "[check] POSIX sh -n on target runtime scripts"
sh -n overlay/usr/local/sbin/f3rp70-overlay-init \
	overlay/usr/local/sbin/f3rp70-overlay \
	overlay/usr/local/sbin/f3rp70-rtc-sync \
	overlay/usr/local/sbin/f3rp70-growroot

echo "[check] bash -n on host build scripts"
bash -n scripts/fetch-sources.sh \
	scripts/build-kernel.sh \
	scripts/build-rootfs.sh \
	scripts/build-image.sh \
	scripts/check-static.sh

echo "[check] checking forbidden files or secrets"
if find . -maxdepth 5 -not -path './.git/*' -not -path './build/*' -not -path './out/*' -not -path './dl/*' \
	\( -name 'libm3.so*' -o -name 'libert3dgc*' -o -name 'ert3dgsd' -o -name 'ssh_host_*_key' -o -name 'id_ed25519' -o -name 'id_rsa' \) | grep -q .; then
	echo "[check] ERROR: forbidden binary or private key found" >&2
	exit 1
fi

if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
	git diff --check
fi

echo "[check] OK"
