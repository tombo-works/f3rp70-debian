# SPDX-FileCopyrightText: 2026 Tombo Works
# SPDX-License-Identifier: Apache-2.0
#
# Pinned upstream versions and checksums for f3rp70-debian builds.

LINUX_CIP_VERSION   ?= 6.12.111-cip32
LINUX_CIP_TAG       ?= v$(LINUX_CIP_VERSION)
LINUX_CIP_COMMIT    ?= f721d8d6df5972522a35438cf356d6a41836aff1
LINUX_CIP_URL       ?= https://git.kernel.org/pub/scm/linux/kernel/git/cip/linux-cip.git/snapshot/linux-cip-$(LINUX_CIP_VERSION).tar.gz
# Pinned SHA-256 for URL downloads (local LINUX_CIP_GIT_DIR verifies LINUX_CIP_COMMIT)
LINUX_CIP_SHA256    ?= 5edc20cc81cb672625b67a14ad957ba3bead6d425c20feb6cc80a5ab339db0e4

RT_PATCH_FILE       ?= patch-6.12.111-rt21.patch.xz
RT_PATCH_URL        ?= https://cdn.kernel.org/pub/linux/kernel/projects/rt/6.12/older/$(RT_PATCH_FILE)
RT_PATCH_SHA256     ?= 8b9b7b59f0372e1e70b5fd99729765d335928ef0a0196fb1e869afc45fc69b55

F3RP70_BSP_VERSION  ?= 0.1.1
F3RP70_BSP_URL      ?= https://github.com/tombo-works/f3rp70-linux-bsp/archive/refs/tags/v$(F3RP70_BSP_VERSION).tar.gz
# Pinned SHA-256 of published f3rp70-linux-bsp v0.1.1 GitHub archive tarball
F3RP70_BSP_SHA256   ?= bcd1e31a8b6631ffb377a24d4786a00d892f937c840b12b445596e1d69be7861
F3RP70_BSP_DIR      ?=

DEBIAN_SUITE        ?= trixie
DEBIAN_ARCH         ?= armhf
DEBIAN_MIRROR       ?= https://deb.debian.org/debian
DEBIAN_SEC_MIRROR   ?= https://deb.debian.org/debian-security
DEBIAN_KEYRING_DEB  ?= debian-archive-keyring_2025.1_all.deb
DEBIAN_KEYRING_URL  ?= $(DEBIAN_MIRROR)/pool/main/d/debian-archive-keyring/$(DEBIAN_KEYRING_DEB)
DEBIAN_KEYRING_SHA256 ?= 9ea7778e443144ca490668737a8ab22dd3e748bb99e805e22ec055abeb3c7fac

F3RP70_RT           ?= 1
CROSS_COMPILE       ?= arm-linux-gnueabihf-
ROOTFS_SIZE_MB      ?= 1536
BOOT_SIZE_MB        ?= 100
