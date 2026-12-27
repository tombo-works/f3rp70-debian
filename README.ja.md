# Debian 13 (trixie/armhf) for Yokogawa F3RP70 (Y2038 対応)

[![CI](https://github.com/tombo-works/f3rp70-debian/actions/workflows/ci.yaml/badge.svg)](https://github.com/tombo-works/f3rp70-debian/actions/workflows/ci.yaml)
[![License: Apache-2.0](https://img.shields.io/badge/License-Apache--2.0-blue.svg)](LICENSE)

[English](README.md) | 日本語

横河電機 **e-RT3 F3RP70-2L** 汎用OS対応CPUモジュール（[横河電機 汎用OS対応CPUモジュール製品ページ](https://www.yokogawa.co.jp/solutions/products-and-services/control/control-devices/real-time-os-controller/rtos-cpu/rtos-osfree-cpu/)、Xilinx Zynq-7000 Dual 32-bit ARM Cortex-A9 @ 866 MHz）向けのオープンソース **Debian 13（`trixie` / `armhf`）** 評価・リファレンス SD カードイメージビルダーです。

本リポジトリは、[`f3rp70-linux-bsp`](https://github.com/tombo-works/f3rp70-linux-bsp)（CIP Linux 6.12 `PREEMPT_RT` + 64-bit `time_t`）を標準的な Linux ユーザー空間で手軽に実機評価・技術検証するためのコミュニティ向けリファレンス実装です。**メーカーの公式サポートや動作保証が必要な商用システムでは、横河電機株式会社公式の OS およびサポートをご利用ください。**

主な特長:

- **[CIP Linux](https://www.cip-project.org/) 6.12 LTS（`PREEMPT_RT`）**: Civil Infrastructure Platform の長期サポート Linux 6.12 カーネルをベースとし、既定で `PREEMPT_RT` を有効化しています（非 RT ビルドへの切替も可能）。
- **横河 Linux 4.14 相当の FA-M3 モジュール対応**: [`f3rp70-linux-bsp`](https://github.com/tombo-works/f3rp70-linux-bsp) のオープンソース F3RP70 基板・FA-M3 バスドライバ全 12 本を in-tree ロード可能モジュール（`intree: Y`、カーネル taint 0）としてビルドし、`modules-load.d` で 3 段順自動ロードします。横河公式 Linux 4.14（Ubuntu 向け）の FA-M3 バックプレーン向けカーネル機能と同等水準（全 8 `/dev/m3*` デバイス `0666`・`libm3.so` 全 127 C API・デジタル/アナログ I/O・高速 DMA/DPRAM・マルチ CPU 連携・M コマンド・FL-net・増設ユニット・RAS/WDT・SRAM/RTC 等）を提供します。
- **2038 年問題（Y2038）対応（`t64`）**: Debian 13 `trixie` `armhf` によりアーカイブ全体（`glibc`・`libstdc++6` 含む）が 64-bit `time_t` へ移行済みであり、`f3rp70-rtc`（1970〜2069 年 UTC）・`f3rp70-rtc-sync.service`・`chrony` `rtcsync` と連携します。詳細は [docs/y2038.ja.md](docs/y2038.ja.md) を参照してください。
- **非破壊 SD 起動 ＆ 読み取り専用 OverlayFS 保護**: 工場出荷 QSPI U-Boot を一切改変しません。通常 RW モードで `apt install` 等を行った後、`sudo f3rp70-overlay enable` で厳密 RO ext4＋`tmpfs` OverlayFS 保護へ切り替えられます。
- **root・Docker 不要の再現ビルド**: `mmdebstrap --mode=unshare` と `genimage` により一般ユーザー権限のみでイメージを構築できます。

## ハードウェア・機能概要

| 項目 | 仕様 |
| --- | --- |
| CPU | Dual 32-bit ARM Cortex-A9 MPCore @ 866 MHz（VFPv3-D32 / NEON） |
| メモリ | 1 GiB DDR3 SDRAM |
| OS | Debian 13（`trixie` / `armhf`、64-bit `time_t` `t64`） |
| Linux カーネル | [CIP Linux](https://www.cip-project.org/) `6.12.111-cip32` + `rt21`（`PREEMPT_RT`, in-tree `=m` モジュール） |
| ストレージ（SD） | 前面 SD1（`/dev/mmcblk0`, 優先）および内部 SD2（`/dev/mmcblk1`）。どちらのスロットからも無設定で自動起動 |
| パーティション構成 | MBR 2 パーティション: p1 `100 MiB` FAT32（`uEnv.txt`, `zImage`, DTB）、p2 `ext4`（`/` 初回起動時自動拡張） |
| UART / コンソール | `ttyPS0`（115200 8N1、コンソール専用） |
| ホスト名 / Ethernet | 既定ホスト名 `f3rp70`、Dual 1 Gbps（`eth0`: `192.168.3.72/24` 静的、`eth1`: `systemd-networkd` DHCPv4） |
| ネットワーク機能 | `nftables`、`WireGuard`、`TUN`、802.1Q VLAN、L2 Bridge |
| FA-M3 / PLC バス | 12 in-tree モジュール（`/dev/m3*`、横河 Linux 4.14 相当の FA-M3 バックプレーン機能対応）＋任意診断ドライバ（手動 `sudo modprobe f3rp70-phy-dump`、root `0400`）/CLI `f3rp70-phy-dump` |
| GPIO / I2C / SPI | 基板内部バス専用（外部ユーザーピンヘッダなし。外部 I/O には `/dev/m3io` を使用） |
| RTC | バッテリバックアップ RTC（`/dev/rtc0`, 1970〜2069 年 UTC）＋`f3rp70-rtc-sync.service`＋`chrony` |

## クイックスタート

1. [GitHub Releases](https://github.com/tombo-works/f3rp70-debian/releases) から `.img.xz` と `SHA256SUMS` をダウンロードし、検証します（イメージ単体のみダウンロードする場合は `--ignore-missing` を付与してください）：
   ```sh
   sha256sum --ignore-missing -c SHA256SUMS
   ```
   ローカルでビルドする場合は [docs/for-developers.ja.md](docs/for-developers.ja.md) を参照してください。
2. **フルサイズ SD カード**（4 GiB 以上推奨、microSD 変換アダプタ非推奨）へ書き込みます：
   ```sh
   xzcat f3rp70-debian-<version>-trixie-armhf-rt.img.xz | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync
   ```
3. SD カードを **前面 SD1 スロット**（両スロットに起動可能 SD がある場合は SD1 優先）または **内部 SD2 スロット** へ挿して F3RP70-2L の電源を入れます。
4. 起動時に以下が自動実行されます：
   - 初回起動時に第 2 パーティション（`ext4`）を SD 容量全体へ自動拡張（`f3rp70-growroot.service`）
   - 初回起動時に固有 SSH ホスト鍵を生成（`f3rp70-firstboot-ssh-keys.service`）
   - FA-M3 ドライバ 12 本のロードと `/dev/rtc0` からのシステム時刻同期（`f3rp70-rtc-sync.service`）
   - OS 起動完了時に前面 `OS` LED を点灯し、シャットダウン時に消灯（`f3rp70-os-led.service`）
5. シリアルコンソール（`115200 8N1`）または SSH（`ssh ert3@192.168.3.72`）でログインします：
   - 一般ユーザー: `ert3` / パスワード `user_ert3`（`sudo` 付与・SSH 可）
   - root: `root` / パスワード `root_ert3`（シリアルコンソール専用・SSH 直接ログイン無効）

> **セキュリティ警告:** ネットワークへ接続する前に、初回ログイン直後必ず `ert3` および `root` の初期パスワード（`passwd` / `sudo passwd root`）を変更してください。

## ネットワーク設定

ネットワークは `systemd-networkd` で管理しています（`networkctl status` で状態確認）：

- `/etc/systemd/network/10-eth0.network` — 静的 `192.168.3.72/24`
- `/etc/systemd/network/20-eth1.network` — `DHCP=ipv4`

IP アドレスを変更する場合は上記ファイルを編集し、`sudo systemctl restart systemd-networkd` を実行してください。

## 読み取り専用ルート＋OverlayFS 保護モード

初期出荷時は通常の読み書き（`ext4`, `noatime`）モードで起動するため、`apt update && apt install ...` やアプリ配備を行えます。連続稼働前は不意の電源断から SD カードを守るため OverlayFS 保護を有効化してください：

```sh
sudo f3rp70-overlay enable
sudo reboot
```

- 有効時は U-Boot が `root=/dev/mmcblk${bootenv_drv}p2 ro ... init=/usr/local/sbin/f3rp70-overlay-init` を渡し、SD の `ext4` を `/rootfs.ro` に厳密読み取り専用でマウントしたうえで実行時書込みをすべて RAM（`tmpfs`、既定 `256M`、`uEnv.txt` の `overlay_size=` で `16M`〜`768M` / `1%`〜`75%` の範囲内で変更可）へ逃がします。
- RAM 枯渇防止のため、`systemd-journald` は揮発性 `/run/log/journal` 上で最大 `32M` に制限しています。
- SD 摩耗・OverlayFS RAM 圧迫・RT ジッタ・両 NIC 未結線時の起動待ちハングを避けるため、`apt-daily.timer`・`apt-daily-upgrade.timer`・`dpkg-db-backup.timer`・`e2scrub_all.timer` を既定無効化し、`systemd-networkd-wait-online.service` をマスクしています（必要時は `systemctl` で有効化/マスク解除可能）。
- 現在の状態は `sudo f3rp70-overlay status` でいつでも確認できます。
- 保守のために通常 RW モードへ戻すには `sudo f3rp70-overlay disable && sudo reboot`（または PC 上で第 1 パーティションの `overlay` ファイルを削除）を実行してください。
- OverlayFS モード運用時の永続データは別媒体（他方の SD スロット［SD1 起動時は内部 SD2 `/dev/mmcblk1`］またはバッテリバックアップ ユーザー SRAM `/dev/mtd1` 等）へ保存してください。

## FA-M3 モジュールと横河 `libm3.so` の利用

横河電機のプロプライエタリバイナリ（`libm3.so.1.0.2`、`libert3dgc.so`、`ert3dgsd` 等）は本イメージに **一切含まれません**。正規の F3RP70 環境を所有しており `libm3.so` が必要な場合：

1. `libm3.so.1.0.2` を `/usr/local/lib/libm3.so.1.0.2`（権限 `0755`）へ配置します。
2. `sudo ldconfig` を実行します（`/usr/local/lib/libm3.so.1` の作成とリンカキャッシュ更新）。
3. 無改変の `libm3.so.1.0.2` は Debian 13 `t64`（64-bit `time_t`）アプリから 2038 年以降もそのまま動作します。

`/dev/m3*` デバイス一覧、自作アプリの `systemd` サービス起動順序（`After=systemd-modules-load.service systemd-udev-settle.service`）、`gcc -l:libm3.so.1` ビルド例は [docs/libm3-compatibility.ja.md](docs/libm3-compatibility.ja.md) を参照してください。

## ドキュメント

- [docs/libm3-compatibility.ja.md](docs/libm3-compatibility.ja.md) — `/dev/m3*` デバイス一覧・`libm3.so` 配置・`systemd` サービス順序
- [docs/y2038.ja.md](docs/y2038.ja.md) — Debian 13 `t64`（64-bit `time_t`）・RTC 同期・アプリ開発注意点
- [docs/for-developers.ja.md](docs/for-developers.ja.md) — ホスト依存・rootless ローカルビルド・`PREEMPT_RT` ON/OFF・SD1/SD2 起動

## 制限事項

- **検証済み機種**: 実機検証済みは **F3RP70-2L**（`zynq-f3rp70.dtb`）のみです。`F3RP70-1R` 等その他バリアントは未検証です。
- **工場出荷 QSPI NOR 保護と MTD マップ**: **工場出荷 QSPI NOR フラッシュを絶対に消去・書込みしないでください**。非公開の工場出荷 `BOOT.BIN`（FSBL・FPGA ビットストリーム・工場 U-Boot）および個体 MAC/機種名領域が格納されており、破損すると本体が起動不能になります。Linux からは末尾 64 KiB のみを `/dev/mtd2`（`reserved`・読取専用）として露出し、`CONFIG_MTD_SPI_NOR_SWP_KEEP=y` と `CONFIG_MTD_PARTITIONED_MASTER=n` により先頭 `BOOT.BIN` 領域を非露出に保っています（`/dev/mtd0`＝256 MiB 並列 NOR `user`、`/dev/mtd1`＝7.5 MiB バッテリバックアップ ユーザー SRAM `user sram`）。
- **側面 PCI コネクタ（[F3UM13-2N](https://www.yokogawa.co.jp/solutions/products-and-services/control/control-devices/real-time-os-controller/rtos-utility/rtos-multichannel-rs/) 多チャネル RS 通信モジュール向け PCI ホスト）**: 対応意思はありますが、検証用モジュールを入手できていないため現時点では未対応です。対応開発に向けたモジュールの貸与等にご協力いただける場合は、[GitHub Issues](https://github.com/tombo-works/f3rp70-linux-bsp/issues) 等よりご連絡いただけると大変ありがたいです。
- **内部バス専用**: GPIO / I2C / SPI は基板内部バス専用で外部ユーザーピンヘッダはありません（外部 I/O には `/dev/m3io` を使用してください。`/dev/i2c-1` への意図しない書込みを避けてください。`SPI0` / `spi1.0` は既定未バインドです）。
- **SD カード・OverlayFS**: 工場出荷 QSPI U-Boot は一切改変しません。長期運用の信頼性のため、microSD 変換アダプタを避けたフルサイズ SD カードの使用（および実運用時の OverlayFS 保護）を推奨します。
- **非 RT 検証範囲**: 非 RT（`F3RP70_RT=0`）カーネルはクロスビルド検証済みですが、実機起動検証は `PREEMPT_RT` 有効版で実施しています。

## ライセンス

本リポジトリのビルドスクリプト・設定・ランタイムスクリプトは **Apache-2.0**、カーネル設定フラグメントは **GPL-2.0-only** です（[LICENSE](LICENSE)、[REUSE.toml](REUSE.toml)、`LICENSES/` 参照）。GitHub Releases で公開する `.img.xz` バイナリイメージに対応するソースアーカイブ一式（`*.packages.manifest`、`*-kernel-and-bsp-sources.tar.xz`、`*-trixie-deb-sources.tar` または独立分割された `*-trixie-deb-sources.part01.tar`, `.part02.tar`, ...）を同一 Release に同時添付して提供します（各 `.partNN.tar` は独立した tar のため `cat` で結合せず個別に `tar -xf` で展開してください）。

## 免責事項・商標

- 本プロジェクトは Tombo Works による独立した非公式オープンソースプロジェクトであり、横河電機株式会社（Yokogawa Electric Corporation）による公式製品、公式サポート、提携、または承認を受けたものではありません。本プロジェクトに関する問い合わせを横河電機株式会社へ行わないでください。
- 本ソフトウェアおよびドキュメントは「現状のまま（AS IS）」で提供され、明示または黙示を問わずいかなる保証も行いません。実機・実設備への適用は利用者自身の責任において十分な検証のうえで行ってください。
- 「Yokogawa」「FA-M3」「e-RT3」は横河電機株式会社の商標または登録商標です。「Linux」は Linus Torvalds 氏の登録商標、「Debian」は Software in the Public Interest, Inc. の登録商標です。その他記載されている会社名・製品名は各社の商標または登録商標です。
