# SPDX-FileCopyrightText: 2026 Tombo Works
# SPDX-License-Identifier: Apache-2.0
#
# Top-level build entrypoint for Yokogawa F3RP70-2L Debian 13 (trixie/armhf) SD image.

include config/versions.mk

export LINUX_CIP_VERSION LINUX_CIP_TAG LINUX_CIP_COMMIT LINUX_CIP_URL LINUX_CIP_SHA256
export RT_PATCH_FILE RT_PATCH_URL RT_PATCH_SHA256
export F3RP70_BSP_VERSION F3RP70_BSP_URL F3RP70_BSP_SHA256 F3RP70_BSP_DIR
export DEBIAN_SUITE DEBIAN_ARCH DEBIAN_MIRROR DEBIAN_SEC_MIRROR
export DEBIAN_KEYRING_DEB DEBIAN_KEYRING_URL DEBIAN_KEYRING_SHA256
export F3RP70_RT CROSS_COMPILE ROOTFS_SIZE_MB BOOT_SIZE_MB
export LINUX_CIP_GIT_DIR RT_PATCH_LOCAL

.PHONY: all fetch kernel rootfs image release-assets check clean help

all: image

help:
	@echo "Targets:"
	@echo "  make fetch   - Fetch and verify linux-cip, RT patch, and f3rp70-linux-bsp"
	@echo "  make kernel  - Build CIP Linux 6.12 zImage, DTB, 12+1 (=m) modules, and f3rp70-phy-dump"
	@echo "  make rootfs  - Build Debian 13 (trixie/armhf) rootfs.tar via rootless mmdebstrap"
	@echo "  make image          - Assemble and verify MBR SD image via rootless genimage"
	@echo "  make release-assets - Build .img.xz, manifest, GPL source archives, and SHA256SUMS"
	@echo "  make check          - Run static shell/cleanliness checks"
	@echo "  make clean          - Remove build/ and out/ (keeps dl/ cache)"
	@echo ""
	@echo "Key variables:"
	@echo "  F3RP70_RT=1|0                Enable/disable PREEMPT_RT (default: 1)"
	@echo "  F3RP70_BSP_DIR=/path/to/bsp  Use local f3rp70-linux-bsp checkout"
	@echo "  LINUX_CIP_GIT_DIR=/path      Archive linux-cip from local git clone"
	@echo "  RT_PATCH_LOCAL=/path/to.xz   Use local PREEMPT_RT patch cache"
	@echo "  COLLECT_DEB_SOURCES=1|0      Include Debian deb-src archive(s) (default: 1)"

fetch:
	./scripts/fetch-sources.sh

kernel: fetch
	./scripts/build-kernel.sh

rootfs:
	@test -f build/artifacts/kernelrelease || $(MAKE) kernel
	./scripts/fetch-sources.sh
	./scripts/build-rootfs.sh

image:
	@test -f build/artifacts/rootfs.tar || $(MAKE) rootfs
	./scripts/build-image.sh

release-assets:
	./scripts/build-release-assets.sh

check:
	./scripts/check-static.sh

clean:
	@if [ -d build/rootfs-tree ] || [ -d build/genimage-tmp ]; then \
		unshare --user --map-root-user --map-auto -- rm -rf build/rootfs-tree build/genimage-tmp; \
	fi
	rm -rf build out
