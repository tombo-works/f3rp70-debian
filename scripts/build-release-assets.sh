#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Tombo Works
# SPDX-License-Identifier: Apache-2.0
#
# Assemble self-contained GitHub Release assets for f3rp70-debian:
#   - f3rp70-debian-<VER>-trixie-armhf-<rt|nonrt>.img.xz
#   - f3rp70-debian-<VER>-trixie-armhf-<rt|nonrt>.packages.manifest
#   - f3rp70-debian-<VER>-kernel-and-bsp-sources.tar.xz
#   - f3rp70-debian-<VER>-trixie-deb-sources.tar (or .part01.tar/.part02.tar... if > MAX_PART_MIB)
#   - SHA256SUMS
#
# Environment toggles:
#   COLLECT_DEB_SOURCES=1|0   Collect Debian deb-src archives (default: 1)
#   DEB_SOURCES_MAX_PART_MIB  Max single tar size in MiB before splitting (default: 1800)
#   XZ_LEVEL                  xz compression level 0..9 (default: 6)

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DL_DIR="${DL_DIR:-$ROOT_DIR/dl}"
BUILD_DIR="${BUILD_DIR:-$ROOT_DIR/build}"
OUT_DIR="${OUT_DIR:-$ROOT_DIR/out}"
RELEASE_DIR="${RELEASE_DIR:-$OUT_DIR/release}"
ARTDIR="$BUILD_DIR/artifacts"

# shellcheck source=common.sh
source "$ROOT_DIR/scripts/common.sh"
load_versions "$ROOT_DIR/config/versions.mk"

: "${F3RP70_BSP_DIR:=}"
: "${COLLECT_DEB_SOURCES:=1}"
: "${DEB_SOURCES_MAX_PART_MIB:=1800}"
: "${XZ_LEVEL:=6}"

abspath_if_set F3RP70_BSP_DIR

pack_directory_parts() {
	local src_root="$1"
	local base_output="$2"
	local max_part_mib="$3"
	local max_bytes=$((max_part_mib * 1024 * 1024))

	if [ ! -d "$src_root" ]; then
		echo "[release-assets] ERROR: source directory not found: $src_root" >&2
		return 1
	fi

	local -a entries=()
	local entry
	while IFS= read -r entry; do
		[ -n "$entry" ] && entries+=("$entry")
	done < <(find "$src_root" -mindepth 1 -maxdepth 1 -printf '%f\n' | LC_ALL=C sort)

	if [ "${#entries[@]}" -eq 0 ]; then
		echo "[release-assets] ERROR: no source entries found under $src_root" >&2
		return 1
	fi

	local -a part_lists=()
	local current_list=""
	local current_bytes=0
	local entry_bytes

	for entry in "${entries[@]}"; do
		entry_bytes="$(du -sb "$src_root/$entry" | awk '{print $1}')"
		if [ "$entry_bytes" -gt "$max_bytes" ]; then
			echo "[release-assets] ERROR: single entry $entry ($entry_bytes B) exceeds max part size ${max_part_mib} MiB" >&2
			return 1
		fi
		if [ -n "$current_list" ] && [ $((current_bytes + entry_bytes)) -gt "$max_bytes" ]; then
			part_lists+=("$current_list")
			current_list="$entry"
			current_bytes="$entry_bytes"
		else
			if [ -n "$current_list" ]; then
				current_list+=$'\n'"$entry"
			else
				current_list="$entry"
			fi
			current_bytes=$((current_bytes + entry_bytes))
		fi
	done
	if [ -n "$current_list" ]; then
		part_lists+=("$current_list")
	fi

	local total_parts="${#part_lists[@]}"
	local idx=0
	local part_num out_tar list_file
	list_file="$(mktemp)"
	# shellcheck disable=SC2064
	trap "rm -f '$list_file'" RETURN

	for current_list in "${part_lists[@]}"; do
		idx=$((idx + 1))
		if [ "$total_parts" -eq 1 ]; then
			out_tar="${base_output}.tar"
		else
			printf -v part_num '%02d' "$idx"
			out_tar="${base_output}.part${part_num}.tar"
		fi
		printf '%s\n' "$current_list" > "$list_file"
		tar -C "$src_root" --sort=name -cf "${out_tar}.tmp" -T "$list_file"
		mv "${out_tar}.tmp" "$out_tar"
		echo "[release-assets] wrote $(basename "$out_tar") ($(du -h "$out_tar" | awk '{print $1}'))"
	done
}

# Allow self-testing the tar part-splitting logic without a full image build.
if [ "${1:-}" = "--self-test-split" ]; then
	shift
	pack_directory_parts "$@"
	exit 0
fi

verify_rt_consistency "$ARTDIR" "$F3RP70_RT"

VERSION="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")"
KREL="$(tr -d '[:space:]' < "$ARTDIR/kernelrelease")"
RT_TAG="rt"
if [ "$F3RP70_RT" != "1" ]; then
	RT_TAG="nonrt"
fi

PREFIX="f3rp70-debian-${VERSION}-trixie-armhf-${RT_TAG}"
IMAGE_NAME="${PREFIX}.img"
IMG="$OUT_DIR/$IMAGE_NAME"
ROOTFS_TAR="$ARTDIR/rootfs.tar"
LINUX_TAR="$DL_DIR/linux-cip-${LINUX_CIP_VERSION}.tar.gz"
RT_PATH="$DL_DIR/$RT_PATCH_FILE"
BSP_TAR="$DL_DIR/f3rp70-linux-bsp-v${F3RP70_BSP_VERSION}.tar.gz"
KEYRING_GPG="$BUILD_DIR/keyrings/usr/share/keyrings/debian-archive-keyring.gpg"

for req in "$IMG" "$ROOTFS_TAR" "$ARTDIR/kernel.config" "$LINUX_TAR"; do
	if [ ! -f "$req" ]; then
		echo "[release-assets] ERROR: missing required build input: $req (run 'make image' first)" >&2
		exit 1
	fi
done
if [ "$F3RP70_RT" = "1" ] && [ ! -f "$RT_PATH" ]; then
	echo "[release-assets] ERROR: missing RT patch archive: $RT_PATH" >&2
	exit 1
fi

TMP_WORK="$(mktemp -d /tmp/f3rp70-release-assets.XXXXXX)"
trap 'rm -rf "$TMP_WORK"' EXIT

rm -rf "$RELEASE_DIR"
mkdir -p "$RELEASE_DIR"

# 1. Compress SD image (.img.xz)
IMG_XZ="$RELEASE_DIR/${IMAGE_NAME}.xz"
echo "[release-assets] compressing ${IMAGE_NAME} -> $(basename "$IMG_XZ") (xz -T0 -${XZ_LEVEL})"
xz -T0 "-${XZ_LEVEL}" -c "$IMG" > "${IMG_XZ}.tmp"
mv "${IMG_XZ}.tmp" "$IMG_XZ"

# 2. Extract dpkg status from rootfs.tar and generate .packages.manifest
mkdir -p "$TMP_WORK/dpkg/updates" "$TMP_WORK/dpkg/info"
if tar -tf "$ROOTFS_TAR" ./var/lib/dpkg/status >/dev/null 2>&1; then
	tar -xOf "$ROOTFS_TAR" ./var/lib/dpkg/status > "$TMP_WORK/dpkg/status"
else
	tar -xOf "$ROOTFS_TAR" var/lib/dpkg/status > "$TMP_WORK/dpkg/status"
fi

PKG_TSV="$TMP_WORK/packages.tsv"
dpkg-query --admindir="$TMP_WORK/dpkg" -W \
	-f='${binary:Package}\t${Version}\t${Architecture}\t${source:Package}\t${source:Version}\t${Built-Using}\t${Static-Built-Using}\n' \
	| LC_ALL=C sort > "$PKG_TSV"
PKG_COUNT="$(wc -l < "$PKG_TSV")"

DEBIAN_REPO_COMMIT="unknown"
if git -C "$ROOT_DIR" rev-parse --verify HEAD >/dev/null 2>&1; then
	DEBIAN_REPO_COMMIT="$(git -C "$ROOT_DIR" rev-parse HEAD)"
fi
LINUX_TAR_ACTUAL_SHA256="$(sha256sum "$LINUX_TAR" | awk '{print $1}')"
IMG_RAW_SHA256="$(sha256sum "$IMG" | awk '{print $1}')"

# Prepare BSP source tarball (either downloaded release tarball or local checkout archive)
BSP_SRC_ARCHIVE="$TMP_WORK/f3rp70-linux-bsp-v${F3RP70_BSP_VERSION}.tar.gz"
BSP_SOURCE_NOTE=""
if [ -f "$BSP_TAR" ] && [ -z "$F3RP70_BSP_DIR" ]; then
	cp "$BSP_TAR" "$BSP_SRC_ARCHIVE"
	BSP_SOURCE_NOTE="$F3RP70_BSP_URL"
elif [ -n "$F3RP70_BSP_DIR" ]; then
	if git -C "$F3RP70_BSP_DIR" rev-parse --verify HEAD >/dev/null 2>&1; then
		git -C "$F3RP70_BSP_DIR" archive --format=tar.gz \
			--prefix="f3rp70-linux-bsp-${F3RP70_BSP_VERSION}/" \
			-o "$BSP_SRC_ARCHIVE" HEAD
		BSP_SOURCE_NOTE="local-git:$(git -C "$F3RP70_BSP_DIR" rev-parse HEAD)"
	else
		tar -C "$F3RP70_BSP_DIR" --exclude='./.git' --sort=name \
			--transform="s|^\.|f3rp70-linux-bsp-${F3RP70_BSP_VERSION}|" \
			-czf "$BSP_SRC_ARCHIVE" .
		BSP_SOURCE_NOTE="local-dir:$F3RP70_BSP_DIR"
	fi
elif [ -f "$BSP_TAR" ]; then
	cp "$BSP_TAR" "$BSP_SRC_ARCHIVE"
	BSP_SOURCE_NOTE="$F3RP70_BSP_URL"
else
	echo "[release-assets] ERROR: neither $BSP_TAR nor F3RP70_BSP_DIR is available" >&2
	exit 1
fi
BSP_TAR_ACTUAL_SHA256="$(sha256sum "$BSP_SRC_ARCHIVE" | awk '{print $1}')"

MANIFEST="$RELEASE_DIR/${PREFIX}.packages.manifest"
{
	echo "# f3rp70-debian release manifest"
	echo "f3rp70_debian_version: ${VERSION}"
	echo "f3rp70_debian_commit: ${DEBIAN_REPO_COMMIT}"
	echo "image_raw_filename: ${IMAGE_NAME}"
	echo "image_raw_sha256: ${IMG_RAW_SHA256}"
	echo "kernel_release: ${KREL}"
	echo "linux_cip_tag: ${LINUX_CIP_TAG}"
	echo "linux_cip_commit: ${LINUX_CIP_COMMIT}"
	echo "linux_cip_url: ${LINUX_CIP_URL}"
	echo "linux_cip_tarball_sha256: ${LINUX_TAR_ACTUAL_SHA256}"
	echo "preempt_rt_enabled: ${F3RP70_RT}"
	if [ "$F3RP70_RT" = "1" ]; then
		echo "rt_patch_file: ${RT_PATCH_FILE}"
		echo "rt_patch_url: ${RT_PATCH_URL}"
		echo "rt_patch_sha256: ${RT_PATCH_SHA256}"
	fi
	echo "f3rp70_bsp_version: ${F3RP70_BSP_VERSION}"
	echo "f3rp70_bsp_source: ${BSP_SOURCE_NOTE}"
	echo "f3rp70_bsp_tarball_sha256: ${BSP_TAR_ACTUAL_SHA256}"
	echo "debian_suite: ${DEBIAN_SUITE}"
	echo "debian_arch: ${DEBIAN_ARCH}"
	echo "debian_mirror: ${DEBIAN_MIRROR}"
	echo "debian_sec_mirror: ${DEBIAN_SEC_MIRROR}"
	echo "debian_keyring_deb: ${DEBIAN_KEYRING_DEB}"
	echo "debian_keyring_sha256: ${DEBIAN_KEYRING_SHA256}"
	echo "installed_binary_packages: ${PKG_COUNT}"
	echo ""
	printf 'Binary-Package\tVersion\tArchitecture\tSource-Package\tSource-Version\tBuilt-Using\tStatic-Built-Using\n'
	cat "$PKG_TSV"
} > "$MANIFEST"
echo "[release-assets] wrote $(basename "$MANIFEST") (${PKG_COUNT} installed packages)"

# 3. Bundle kernel, RT patch, BSP, effective kernel.config, and f3rp70-debian source
KB_STAGE="$TMP_WORK/f3rp70-debian-${VERSION}-kernel-and-bsp-sources"
mkdir -p "$KB_STAGE"
cp "$LINUX_TAR" "$KB_STAGE/linux-cip-${LINUX_CIP_VERSION}.tar.gz"
if [ "$F3RP70_RT" = "1" ]; then
	cp "$RT_PATH" "$KB_STAGE/$RT_PATCH_FILE"
fi
cp "$BSP_SRC_ARCHIVE" "$KB_STAGE/f3rp70-linux-bsp-v${F3RP70_BSP_VERSION}.tar.gz"
cp "$ARTDIR/kernel.config" "$KB_STAGE/kernel.config"

SELF_SRC_TAR="$KB_STAGE/f3rp70-debian-${VERSION}-source.tar.gz"
if git -C "$ROOT_DIR" rev-parse --verify HEAD >/dev/null 2>&1; then
	git -C "$ROOT_DIR" archive --format=tar.gz \
		--prefix="f3rp70-debian-${VERSION}/" \
		-o "$SELF_SRC_TAR" HEAD
else
	tar -C "$ROOT_DIR" \
		--exclude='./.git' --exclude='./build' --exclude='./out' --exclude='./dl' \
		--sort=name --transform="s|^\.|f3rp70-debian-${VERSION}|" \
		-czf "$SELF_SRC_TAR" .
fi

KB_OUT="$RELEASE_DIR/f3rp70-debian-${VERSION}-kernel-and-bsp-sources.tar.xz"
echo "[release-assets] bundling $(basename "$KB_OUT")"
tar -C "$TMP_WORK" --sort=name -cf - "$(basename "$KB_STAGE")" \
	| xz -T0 "-${XZ_LEVEL}" -c > "${KB_OUT}.tmp"
mv "${KB_OUT}.tmp" "$KB_OUT"

# 4. Collect corresponding Debian source packages (GPLv2 §3(a) / GPLv3 §6(d))
if [ "$COLLECT_DEB_SOURCES" = "1" ]; then
	if [ ! -f "$KEYRING_GPG" ]; then
		echo "[release-assets] ERROR: missing Debian archive keyring: $KEYRING_GPG" >&2
		exit 1
	fi
	if ! command -v apt-get >/dev/null 2>&1; then
		echo "[release-assets] ERROR: apt-get is required to collect Debian source packages" >&2
		exit 1
	fi

	APT_ROOT="$TMP_WORK/apt"
	DEB_SRC_ROOT="$TMP_WORK/deb-sources"
	mkdir -p "$APT_ROOT/lists/partial" "$APT_ROOT/cache/archives/partial" "$DEB_SRC_ROOT"
	: > "$APT_ROOT/status"

	cat > "$APT_ROOT/sources.list" << APT_EOF
deb-src [signed-by=${KEYRING_GPG}] ${DEBIAN_MIRROR} ${DEBIAN_SUITE} main
deb-src [signed-by=${KEYRING_GPG}] ${DEBIAN_MIRROR} ${DEBIAN_SUITE}-updates main
deb-src [signed-by=${KEYRING_GPG}] ${DEBIAN_SEC_MIRROR} ${DEBIAN_SUITE}-security main
APT_EOF

	APT_OPTS=(
		-o "Dir::Etc::sourcelist=${APT_ROOT}/sources.list"
		-o "Dir::Etc::sourceparts=-"
		-o "Dir::State=${APT_ROOT}"
		-o "Dir::State::lists=${APT_ROOT}/lists"
		-o "Dir::State::status=${APT_ROOT}/status"
		-o "Dir::Cache=${APT_ROOT}/cache"
		-o "Dir::Cache::archives=${APT_ROOT}/cache/archives"
		-o "Acquire::Languages=none"
		-o "Acquire::AllowInsecureRepositories=false"
	)

	echo "[release-assets] updating isolated deb-src index (${DEBIAN_SUITE})"
	apt-get "${APT_OPTS[@]}" update >/dev/null

	SRC_LIST="$TMP_WORK/unique-sources.tsv"
	awk -F'\t' '
		{
			if ($4 != "" && $5 != "") print $4 "\t" $5
			for (col = 6; col <= 7; col++) {
				if ($col == "") continue
				n = split($col, items, ",")
				for (i = 1; i <= n; i++) {
					s = items[i]
					gsub(/^[[:space:]]+|[[:space:]]+$/, "", s)
					if (s ~ /^[A-Za-z0-9.+_-]+[[:space:]]*\(=[[:space:]]*[^)[:space:]]+\)$/) {
						pkg = s
						sub(/[[:space:]]*\(=.*$/, "", pkg)
						ver = s
						sub(/^.*\(=[[:space:]]*/, "", ver)
						sub(/\)$/, "", ver)
						print pkg "\t" ver
					}
				}
			}
		}
	' "$PKG_TSV" | LC_ALL=C sort -u > "$SRC_LIST"
	SRC_COUNT="$(wc -l < "$SRC_LIST")"
	echo "[release-assets] downloading ${SRC_COUNT} unique Debian source packages (including Built-Using / Static-Built-Using)"

	FAIL_COUNT=0
	while IFS=$'\t' read -r src_pkg src_ver; do
		[ -n "$src_pkg" ] || continue
		safe_ver="${src_ver//:/_}"
		pkg_dir="$DEB_SRC_ROOT/${src_pkg}_${safe_ver}"
		mkdir -p "$pkg_dir"
		if ! (cd "$pkg_dir" && apt-get "${APT_OPTS[@]}" -qq source --download-only "${src_pkg}=${src_ver}"); then
			echo "[release-assets] ERROR: failed to download source package ${src_pkg}=${src_ver}" >&2
			FAIL_COUNT=$((FAIL_COUNT + 1))
		fi
	done < "$SRC_LIST"

	if [ "$FAIL_COUNT" -ne 0 ]; then
		echo "[release-assets] ERROR: ${FAIL_COUNT} Debian source package(s) could not be downloaded" >&2
		exit 1
	fi

	pack_directory_parts \
		"$DEB_SRC_ROOT" \
		"$RELEASE_DIR/f3rp70-debian-${VERSION}-trixie-deb-sources" \
		"$DEB_SOURCES_MAX_PART_MIB"
else
	echo "[release-assets] COLLECT_DEB_SOURCES=0; skipping Debian deb-src bundle (non-release CI mode)"
fi

# 5. Generate and verify SHA256SUMS across all release assets
(
	cd "$RELEASE_DIR"
	mapfile -t files < <(find . -maxdepth 1 -type f ! -name 'SHA256SUMS' -printf '%f\n' | LC_ALL=C sort)
	sha256sum "${files[@]}" > SHA256SUMS
	sha256sum -c SHA256SUMS
)

echo "[release-assets] ALL RELEASE ASSETS READY in $RELEASE_DIR:"
ls -lh "$RELEASE_DIR"
