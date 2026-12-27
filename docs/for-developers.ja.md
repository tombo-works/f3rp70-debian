# 開発者・ビルドガイド（`f3rp70-debian`）

[English](for-developers.md) | 日本語

本書では、`f3rp70-debian` イメージを root 権限・Docker なしでローカルビルド、カスタマイズ、および検証する手順を説明します。利用者向けの導入手順は [README.ja.md](../README.ja.md) を参照してください。

## ホスト要件（Ubuntu 24.04 x86_64）

```sh
sudo apt install -y \
  arch-test bc binfmt-support bison build-essential ca-certificates curl \
  device-tree-compiler dosfstools dpkg-dev e2fsprogs fdisk flex \
  gcc-arm-linux-gnueabihf genimage git kmod libc6-dev-armhf-cross \
  libelf-dev libssl-dev make mmdebstrap mtools patch \
  qemu-user-static shellcheck u-boot-tools uidmap xz-utils
```

> **注記（Ubuntu 24.04 AppArmor userns および subuid/subgid）:** `kernel.apparmor_restrict_unprivileged_userns=1` が有効な Ubuntu 24.04 環境（GitHub Actions の `ubuntu-24.04` ランナー含む）では、rootless `mmdebstrap` / `genimage` 実行前に非特権 user namespace の許可と `/etc/subuid`・`/etc/subgid` のエントリ確保を行ってください：
> ```sh
> sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0
> grep -q "^${USER}:" /etc/subuid 2>/dev/null || sudo usermod --add-subuids 100000-165535 "${USER}"
> grep -q "^${USER}:" /etc/subgid 2>/dev/null || sudo usermod --add-subgids 100000-165535 "${USER}"
> ```

## イメージのビルド手順

### 公開タグを使用する場合（`config/versions.mk` の `F3RP70_BSP_VERSION` 公開後）

```sh
make image
```

### ローカルチェックアウト・キャッシュを使用する場合（リリース前開発）

```sh
make image \
  F3RP70_BSP_DIR=../f3rp70-linux-bsp \
  LINUX_CIP_GIT_DIR=/path/to/linux-cip \
  RT_PATCH_LOCAL=/path/to/patch-6.12.111-rt21.patch.xz
```

ビルド成果物は `out/` へ出力されます：
- `out/f3rp70-debian-<version>-trixie-armhf-<rt|nonrt>.img`
- `out/f3rp70-debian-<version>-trixie-armhf-<rt|nonrt>.img.sha256`

リリース用アセットを `out/release/` へ生成するには以下を実行します（`.img.xz`・`Built-Using`/`Static-Built-Using` を含むパッケージマニフェスト・カーネル/BSP 対応ソースアーカイブ・`DEB_SOURCES_MAX_PART_MIB` 超過時に独立した `*-trixie-deb-sources.part01.tar`, `.part02.tar`, ... へ分割される Debian `deb-src` アーカイブ・`SHA256SUMS` 一式。ローカル検証で Debian `deb-src` 収集を省略したい場合は `COLLECT_DEB_SOURCES=0` を指定）：

```sh
make release-assets
```

分割された `deb-src` アーカイブを展開する際は、各 `.partNN.tar` は独立した tar のため `cat` で結合せず個別に `tar -xf` で展開してください。一部ファイルのみ検証する場合は `sha256sum --ignore-missing -c SHA256SUMS` を使用します。

## `PREEMPT_RT` の ON / OFF 切替

- `PREEMPT_RT` ON（既定）: `make image F3RP70_RT=1`
- `PREEMPT_RT` OFF: `make image F3RP70_RT=0`

`F3RP70_RT` を切り替えてイメージを作り直す際は、カーネルと rootfs の両方を再ビルドしてください（`make clean && make image F3RP70_RT=0` または `make kernel rootfs image F3RP70_RT=0`。カーネル単体検証のみなら `make kernel F3RP70_RT=0`）。`build-rootfs.sh` と `build-image.sh` は不整合な成果物を自動で拒否します。

カーネルビルドスクリプトは必須 `.config` 項目（`CONFIG_PM=n`, `CONFIG_CPU_IDLE=n`, `CONFIG_CPUFREQ_DT=n`, `CONFIG_MTD_SPI_NOR_SWP_KEEP=y`, `CONFIG_MTD_PARTITIONED_MASTER=n`, `CONFIG_RTC_INTF_DEV_UIE_EMUL=n`, `CONFIG_SYSVIPC=y`, `CONFIG_NF_LOG_SYSLOG=y`, `CONFIG_NEON=y`, `CONFIG_KERNEL_MODE_NEON=y`, `CONFIG_IPV6_SIT=m`, 12+1 `CONFIG_F3RP70_*=m`, `CONFIG_FHANDLE=y`, `CONFIG_OVERLAY_FS=y` およびネットワーク機能）に加え、`drivers/f3rp70/` の `W=1 -Werror` と全 13 `.ko` の `intree: Y` を自動検証します。なお `f3rp70-linux-bsp` が適用する必須パッチ（KSZ9031 の 8 ms FLP パッチ適用理由と特定スイッチとの相性切り分け指針を含む）の詳細は [`f3rp70-linux-bsp` `docs/architecture.ja.md`](https://github.com/tombo-works/f3rp70-linux-bsp/blob/main/docs/architecture.ja.md) を参照してください。

## ソース検証と Debian ミラーの注意点

- すべての上流バージョン・URL・チェックサムは `config/versions.mk` で一元管理しています。`LINUX_CIP_SHA256` または `F3RP70_BSP_SHA256` が設定されている場合、`fetch-sources.sh` が展開前に SHA-256 を検証します（タグリリース時は双方を固定してください）。
- `mmdebstrap` は既定の `DEBIAN_MIRROR`（`deb.debian.org`）から最新の `trixie` セキュリティ・ポイントリリース更新を導入します。特定時点へ厳密固定したい場合は `DEBIAN_MIRROR` / `DEBIAN_SEC_MIRROR`（例: `snapshot.debian.org`）を上書きしてください。

## 前面 SD1・内部 SD2 からの起動（設定変更不要）

`boot/uEnv.txt` は工場出荷 QSPI U-Boot が自動設定する `${bootenv_drv}`（`0`＝前面 SD1 `/dev/mmcblk0`, `1`＝内部 SD2 `/dev/mmcblk1`、両スロットに起動可能 SD がある場合は SD1 優先）を参照します。SD1/SD2 どちらから起動する場合もファイル編集は不要で、カーネル・DTB・`overlay` フラグ・`root=/dev/mmcblk${bootenv_drv}p2`・`f3rp70-overlay` / `f3rp70-growroot` のすべてが起動スロットへ自動追従します。

## 自動検証

- `make check` は `sh -n`・`bash -n`・`shellcheck`・禁止ファイル/秘密情報スキャン・`git diff --check` を実行します。
- `scripts/build-image.sh` は生成した FAT32（`mdir`）と ext4（`debugfs`）を自動検査し、以下を確認します：
  - 第 1 パーティションの `uEnv.txt`・`zImage`・`zynq-f3rp70.dtb`
  - `/usr/bin/sudo` の `04755`（`root:root`）、`/home/ert3` の `1000:1000` 所有権、`/etc`・overlay 設定/ユニット・`/lib/modules` の `root:root`（`0:0`）所有権と `0755`/`0644` 権限、および `/etc/machine-id` 空（`Size: 0`）
  - `/usr/local/sbin/f3rp70-*` ランタイムスクリプト（`f3rp70-firstboot-ssh-keys` 含む）、`/rootfs.{ro,rw}`、`/rootfs`、`/usr/lib/sysctl.d/50-default.conf`、`/etc/nsswitch.conf`（`resolve`/`myhostname`/`systemd`）、`sit.ko`、BSP の udev/modules-load/modprobe 設定、および全 13 本の F3RP70 `.ko` モジュール
  - 事前生成 `/etc/ssh/ssh_host_*` 鍵が 0 件かつ横河プロプライエタリバイナリが 0 件であること
