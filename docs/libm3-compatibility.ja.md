# `libm3` 互換契約・FA-M3 利用ガイド（`f3rp70-debian`）

[English](libm3-compatibility.md) | 日本語

`f3rp70-debian` は [`f3rp70-linux-bsp`](https://github.com/tombo-works/f3rp70-linux-bsp) の常駐 12 ドライバをすべて in-tree ロード可能モジュール（`=m`、`intree: Y`、カーネル taint 0）としてビルドしています。起動時に `systemd-modules-load.service` が `/etc/modules-load.d/f3rp70.conf` に従い 3 段順で自動ロードし、`/etc/udev/rules.d/99-f3rp70.rules` が全 `/dev/m3*` デバイスノードへ `0666` 権限を付与することで、横河公式 Linux 4.14（Ubuntu 向け）の FA-M3 バックプレーン向けカーネル機能と同等水準（全 8 デバイス・`libm3.so.1` 全 127 公開 C API）を提供します（側面 PCI コネクタの [F3UM13-2N](https://www.yokogawa.co.jp/solutions/products-and-services/control/control-devices/real-time-os-controller/rtos-utility/rtos-multichannel-rs/) 多チャネル RS 通信モジュール向け PCI ホストのみ検証機材未入手のため未対応）。

> **注意**: 横河電機のプロプライエタリなユーザー空間ライブラリ・ヘッダ・デーモン（`libm3.so.1.0.2`、`libert3dgc.so`、`ert3dgsd` 等）は本イメージに **一切含まれません**。正規の F3RP70 環境を所有するユーザー自身が別途配置してください。

## デバイスノードと権限

| デバイスノード | モジュール（`=m`） | 権限 | 主な機能 |
| --- | --- | --- | --- |
| `/dev/m3sysctl` | `f3rp70-m3sysctl` | `0666` | 前面 LED・ロータリ/モードスイッチ・バッテリ/SD 状態・SRAM ログ（`/proc/m3log`） |
| `/dev/m3io` | `f3rp70-m3io` | `0666` | FA-M3 I/O モジュール読書き・割込み・レジスタ・DMA バースト・SRAM バックアップ/復元 |
| `/dev/m3cpu` | `f3rp70-m3cpu` | `0666` | CPU 構成・他 CPU シグナル・共有通信領域・M コマンドクライアント |
| `/dev/m3dev` | `f3rp70-m3dev` | `0666` | 内部 RAM/SRAM デバイス・共有/共通デバイス・リンクデバイス（`L`/`W`） |
| `/dev/m3ras` | `f3rp70-m3ras` | `0666` | 電源断/電池低下/過熱イベント・LR/CPU チェック・ハードリセット・FAIL 接点 |
| `/dev/m3wdt` | `f3rp70-m3wdt` | `0666` | FA-M3 BIC ウォッチドッグ（`RESET` / `HALT` / `SIG`、`CLOSESTOP`、probe 時無効） |
| `/dev/m3mcom` | `f3rp70-m3mcom` | `0666` | CPU 間 M コマンド受信サーバ（`/proc/m3mcom`） |
| `/dev/m3flnet` | `f3rp70-m3flnet` | `0666` | FL-net（`F3LX02-2N`）サイクリックリフレッシュ・メッセージ通信（`/proc/m3flnet`） |

udev により `0666` が設定されるため、`ert3` 等の一般ユーザーからも `sudo` なしで `/dev/m3*` へアクセスできます。

## ユーザー所有 `libm3.so` の配置手順

通常 RW モード（OverlayFS が有効な場合は先に無効化）で以下を実行します：

```sh
sudo install -m 0755 libm3.so.1.0.2 /usr/local/lib/libm3.so.1.0.2
sudo ldconfig
ldconfig -p | grep libm3
```

`ldconfig` により `SONAME` シンボリックリンク `/usr/local/lib/libm3.so.1 -> libm3.so.1.0.2` が自動作成され、`/etc/ld.so.cache` が更新されます。

### Debian 13（`armhf` / `t64`）上でのコンパイル・リンク例

F3RP70 実機上でネイティブビルド（RW モードで `build-essential` 導入後）する場合は Debian 13 `t64` 既定で 64-bit `time_t` になります。Ubuntu 24.04 ホストから `arm-linux-gnueabihf-gcc` でクロスビルドする場合は `-D_FILE_OFFSET_BITS=64 -D_TIME_BITS=64` を明示指定してください：

```sh
# F3RP70 実機ネイティブ（Debian 13 t64）
gcc -O2 -I/path/to/yokogawa_include app.c -L/usr/local/lib -l:libm3.so.1 -o app

# Ubuntu 24.04 ホストからのクロスビルド
arm-linux-gnueabihf-gcc -O2 -D_FILE_OFFSET_BITS=64 -D_TIME_BITS=64 \
    -I/path/to/yokogawa_include app.c -L/path/to/libm3_dir -l:libm3.so.1 -o app
```

## `systemd` サービス起動順序の必須設定

`libm3.so.1` はプロセス起動時の共有ライブラリコンストラクタで `/dev/m3*`（`/dev/m3wdt` を除く）を `open()` するため、`libm3.so.1` にリンクした自作アプリを `systemd` サービス化する場合は、**必ずモジュールロードと udev 反映の完了後に起動** させてください：

```ini
[Unit]
Description=My FA-M3 Control Application
After=systemd-modules-load.service systemd-udev-settle.service
Wants=systemd-udev-settle.service

[Service]
User=ert3
ExecStart=/usr/local/bin/my-m3-app
Restart=on-failure

[Install]
WantedBy=multi-user.target
```

## ABI・Y2038・OverlayFS 運用上の注意点

- **ARM32 little-endian ABI と独自 errno**: 全 `/dev/m3*` ioctl レイアウト、SysV IPC 割込み通知（`CONFIG_SYSVIPC=y`, `f3rp70_do_msgsnd()`）、8 MiB SRAM 領域分割、サブシステム独自負値 errno（157〜460 帯）を維持しています。
- **Y2038 互換性**: 静的 ABI 監査により、`libm3.so.1.0.2` は `time_t` / `stat` 依存を一切持たず、2038 年以降も Debian 13 `t64`（64-bit `time_t`）アプリから無改変で動作することを確認済みです。詳細は [docs/y2038.ja.md](y2038.ja.md) を参照してください。
- **OverlayFS 運用時の永続データ**: `f3rp70-overlay enable` 有効中は `/` への書込みが `tmpfs` へ退避され再起動で消えるため、永続データは他方の SD スロット（SD1 起動時は内部 SD2 `/dev/mmcblk1`）またはバッテリバックアップ ユーザー SRAM（`/dev/mtd1` / `M3IO_STORE_SRAM`）へ保存してください。
