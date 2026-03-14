# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

ArchNix: Arch Linuxのパッケージビルドバックエンドをnixで置き換える実験プロジェクト。
各パッケージをnixのstdenv.mkDerivationで独自にソースからビルドし、patchelfでFHS化した
.pkg.tar.zstを生成する（Tony Finn方式の3ステージパイプライン）。
最終成果物はDockerコンテナ上で動作するArch Linux環境（コンテナ自体にnixは含まない）。

## Architecture

```
archnix/
├── flake.nix               # ルートflake（全パッケージを集約）
├── flake.lock
├── CLAUDE.md
├── lib/
│   ├── mkArchPackage.nix   # 共通Stage2/Stage3ヘルパー（mkTarball, mkArch, mkArchPackage）
│   ├── mkRootfs.nix        # Stage2 tarball群からrootfsを組み立て
│   ├── mkRepo.nix          # Stage3 .pkg.tar.zstからpacmanリポジトリDB構築
│   └── mkContainerImage.nix # dockerTools.buildImageでコンテナイメージ生成
├── packages/               # 各パッケージのビルド定義
│   ├── filesystem/         # FHSディレクトリスケルトン
│   ├── linux-api-headers/  # カーネルヘッダ
│   ├── iana-etc/           # /etc/protocols, /etc/services
│   ├── tzdata/             # タイムゾーンデータ
│   ├── glibc/              # GNU C Library
│   ├── gcc-libs/           # GCCランタイムライブラリ
│   ├── coreutils/          # GNU coreutils
│   └── <pkg-name>/
│       ├── default.nix     # 3ステージビルド定義
│       └── PKGBUILD        # Stage3用メタデータ
└── tools/
    └── pkgbuild2nix/       # PKGBUILD→flake.nix自動変換ツール (Python)
```

## 3-Stage Pipeline (Tony Finn方式)

各パッケージは3ステージで構築:

1. **Stage 1 (built)**: nixpkgsのstdenvでソースからビルド。`--prefix=/usr`を指定。
2. **Stage 2 (tarball)**: `patchelf`でinterpreter→`/usr/lib/ld-linux-x86-64.so.2`、RPATH→`/usr/lib`に書換。zstd tarball生成。
3. **Stage 3 (arch)**: `.PKGINFO`を添えて`bsdtar`で`.pkg.tar.zst`を生成。

共通処理は`lib/mkArchPackage.nix`の`mkTarball`/`mkArch`/`mkArchPackage`で提供。

## Build Order (依存関係順)

1. `filesystem` (FHSスケルトン、依存: iana-etc)
2. `linux-api-headers` (カーネルヘッダ、依存なし)
3. `iana-etc` (/etc/protocols, /etc/services、依存なし)
4. `tzdata` (タイムゾーンデータ、依存なし)
5. `glibc` (depends: filesystem, linux-api-headers, tzdata)
6. `gcc-libs` (depends: glibc)
7. `coreutils` (depends: glibc, acl, attr, gmp, libcap, openssl)
8. 残りのbase/base-develパッケージ

## pkgbuild2nix ツール

任意のPKGBUILDを3ステージパイプラインの`default.nix`+`PKGBUILD`に自動変換するCLIツール。

```bash
# ローカルPKGBUILDから変換
python -m pkgbuild2nix /path/to/PKGBUILD -o packages/mypackage/

# Arch公式リポジトリから取得して変換
python -m pkgbuild2nix --from-repo core/glibc -o packages/glibc/

# AURから取得して変換
python -m pkgbuild2nix --from-aur yay -o packages/yay/

# ドライラン
python -m pkgbuild2nix /path/to/PKGBUILD --dry-run
```

## Build & Test

```bash
# 全パッケージビルド
nix build .#all-packages

# 個別パッケージビルド（.pkg.tar.zst生成）
nix build .#coreutils

# Stage1のみ（ソースビルド確認）
nix build .#coreutils-built

# Stage2（FHS化tarball）
nix build .#coreutils-tarball

# rootfs組み立て（全Stage2 tarball展開）
nix build .#rootfs

# pacmanリポジトリ構築（repo-addでDB生成）
nix build .#repo

# コンテナイメージ生成（dockerTools.buildImage）
nix build .#container-image
# ロード: docker load < result
# 実行: docker run --rm archnix ls --version

# 生成パッケージの確認
tar -tf result/*.pkg.tar.zst
```

## Languages & Tools

- Nix (flake, stdenv.mkDerivation, dockerTools), PKGBUILD (bash), Python (pkgbuild2nix)
- patchelf, bsdtar, fakeroot, zstd, repo-add
