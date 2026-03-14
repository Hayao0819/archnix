# パッケージ一覧

## 実装済みパッケージ

### filesystem

| 項目 | 値 |
|------|-----|
| バージョン | 2025.10.12 |
| arch | any |
| 依存 | iana-etc |
| ソース | インライン生成 |

FHS ディレクトリスケルトンと基本設定ファイルを提供する。

生成するもの:
- ディレクトリ構造: `/usr/{bin,lib,share}`, `/var/{cache,lib,log}`, `/etc`, `/root`, `/tmp` 等
- usr-merge シンボリックリンク: `/bin` → `usr/bin`, `/sbin` → `usr/bin`, `/lib` → `usr/lib`, `/lib64` → `usr/lib`
- 設定ファイル: `passwd`, `group`, `shadow`, `shells`, `hosts`, `fstab`, `os-release`, `nsswitch.conf`, `ld.so.conf`, `profile` 等

### linux-api-headers

| 項目 | 値 |
|------|-----|
| バージョン | 6.13 |
| arch | x86_64 |
| 依存 | なし |
| ソース | https://www.kernel.org/pub/linux/kernel/v6.x/linux-6.13.tar.xz |

Linux カーネルのユーザースペース用ヘッダ。`make headers_install` で生成。
glibc のビルド時依存。

### iana-etc

| 項目 | 値 |
|------|-----|
| バージョン | 20250306 |
| arch | any |
| 依存 | なし |
| ソース | 埋め込みデータファイル |

`/etc/protocols` と `/etc/services` を提供する。
IANA のプロトコル番号・サービス名割り当てに基づく。
データはリポジトリ内の `packages/iana-etc/protocols` と `packages/iana-etc/services` に直接埋め込み。

### tzdata

| 項目 | 値 |
|------|-----|
| バージョン | 2025a |
| arch | x86_64 |
| 依存 | なし |
| ソース | https://www.iana.org/time-zones/repository/releases/ |

IANA タイムゾーンデータ。tzcode と tzdata の両方をフェッチし、`zic` でゾーンファイルを生成。
POSIX 形式と right（うるう秒対応）形式の両方を `/usr/share/zoneinfo/` に配置。

### glibc

| 項目 | 値 |
|------|-----|
| バージョン | 2.42 |
| arch | x86_64 |
| 依存 | linux-api-headers, filesystem, tzdata |
| ソース | https://ftp.gnu.org/gnu/glibc/glibc-2.42.tar.xz |

GNU C ライブラリ。全バイナリの基盤。
バージョンは nixpkgs の glibc と一致させる必要がある（GLIBC_2.xx シンボルの互換性のため）。

ビルドの特徴:
- 自前の linux-api-headers のビルド出力を `--with-headers` で参照
- `--prefix=/usr` で FHS パスに設定
- 別ディレクトリビルド（`mkdir build && cd build && ../configure`）
- `hardeningDisable = [ "fortify" "stackprotector" ]`（glibc 自身のビルドでは使用不可）
- ランタイム .so を `lib64/` から `usr/lib/` に移動（Arch スタイル usr-merge）
- `/lib64/ld-linux-x86-64.so.2` → `/usr/lib/ld-linux-x86-64.so.2` 互換シンボリックリンク生成

### gcc-libs

| 項目 | 値 |
|------|-----|
| バージョン | 14.2.0 |
| arch | x86_64 |
| 依存 | glibc |
| ソース | https://ftp.gnu.org/gnu/gcc/gcc-14.2.0/gcc-14.2.0.tar.xz |

GCC ランタイムライブラリ（libgcc_s, libstdc++, libgomp, libatomic, libitm, libquadmath）。

ビルドの特徴:
- GCC フルソースビルド（約13分）
- GMP 6.3.0, MPFR 4.2.1, MPC 1.3.1 をインツリーで配置（GCC ビルドシステムが自動ビルド）
- `--disable-bootstrap`（セルフコンパイルスキップで高速化）
- `--disable-libsanitizer`, `--disable-libssp`（最小構成）
- `--with-sysroot=$TMPDIR/sysroot`（stdenv の libc ヘッダをビルド時参照）
- `hardeningDisable = [ "format" ]`（GCC 15 が GCC 14 コードに format-security エラーを出すため）
- インストール後、ランタイム `.so` ファイルのみ抽出

### coreutils

| 項目 | 値 |
|------|-----|
| バージョン | 9.6 |
| arch | x86_64 |
| 依存 | glibc |
| ソース | https://ftp.gnu.org/gnu/coreutils/coreutils-9.6.tar.xz |

GNU 基本ユーティリティ（ls, cp, mv, cat, etc.）。

ビルドの特徴:
- nixpkgs ライブラリ依存なし（`--without-openssl`, `--without-gmp`）
- `--enable-no-install-program=groups,hostname,kill,uptime`

### ncurses

| 項目 | 値 |
|------|-----|
| バージョン | 6.6 |
| arch | x86_64 |
| 依存 | glibc, gcc-libs |
| ソース | https://invisible-mirror.net/archives/ncurses/ncurses-6.6.tar.gz |

System V Release 4.0 curses エミュレーションライブラリ。

ビルドの特徴:
- `--enable-widec` でワイド文字対応のみビルド
- 非ワイド版（libncurses.so 等）はリンカスクリプトで互換性を提供
- tic/tinfo 互換シンボリックリンクを生成

### readline

| 項目 | 値 |
|------|-----|
| バージョン | 8.3.003 |
| arch | x86_64 |
| 依存 | glibc, ncurses |
| ソース | https://ftp.gnu.org/gnu/readline/readline-8.3.tar.gz |

GNU readline ライブラリ。コマンドライン編集機能を提供。

ビルドの特徴:
- 公式パッチ 3 件適用
- `SHLIB_LIBS=-lncurses` でリンク
- `/etc/inputrc` デフォルト設定ファイルを同梱

### bash

| 項目 | 値 |
|------|-----|
| バージョン | 5.3.009 |
| arch | x86_64 |
| 依存 | readline, glibc, ncurses |
| ソース | https://ftp.gnu.org/gnu/bash/bash-5.3.tar.gz |

GNU Bourne Again Shell。コンテナのデフォルトシェル。

ビルドの特徴:
- 公式パッチ 9 件適用
- `--with-installed-readline` で archnix の readline を使用（ビルド時は nixpkgs の readline）
- システム設定: `/etc/bash.bashrc`, `/etc/bash.bash_logout`
- ユーザースケルトン: `/etc/skel/.bashrc`, `/etc/skel/.bash_profile`, `/etc/skel/.bash_logout`
- `/usr/bin/sh` → `bash` シンボリックリンク

## ビルド順序

依存関係の根本から:

```
 1. filesystem        (依存なし)
 2. linux-api-headers (依存なし)
 3. iana-etc          (依存なし)
 4. tzdata            (依存なし)
 5. glibc             (← linux-api-headers)
 6. gcc-libs          (← glibc [ビルド時])
 7. ncurses           (← glibc, gcc-libs)
 8. readline          (← glibc, ncurses)
 9. coreutils         (← glibc [ビルド時])
10. bash              (← readline, glibc, ncurses)
```

## 未実装パッケージ（base グループ残り）

file, findutils, gawk, grep, sed, tar, gettext,
bzip2, gzip, xz, procps-ng, psmisc, pciutils, iputils, iproute2,
util-linux, shadow, licenses,
pacman, archlinux-keyring, systemd, systemd-sysvcompat
