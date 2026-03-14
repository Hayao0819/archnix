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
│   ├── mkArchFromPKGBUILD.nix # PKGBUILDから直接ビルドする純Nix関数 (IFD)
│   ├── depmap.nix          # Archパッケージ名→nixpkgs属性名マッピング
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
│   ├── ncurses/            # ncursesライブラリ
│   ├── readline/           # GNU readlineライブラリ
│   ├── coreutils/          # GNU coreutils
│   ├── bash/               # GNU Bash
│   └── <pkg-name>/
│       └── default.nix     # 3ステージビルド定義
└── docs/                   # プロジェクトドキュメント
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
7. `ncurses` (depends: glibc, gcc-libs)
8. `readline` (depends: glibc, ncurses)
9. `coreutils` (depends: glibc, acl, attr, gmp, libcap, openssl)
10. `bash` (depends: readline, glibc, ncurses)
11. 残りのbase/base-develパッケージ

## mkArchFromPKGBUILD

PKGBUILDファイルから直接Archパッケージをビルドする純Nix関数（`lib/mkArchFromPKGBUILD.nix`）。
IFD (Import From Derivation) でPKGBUILDをbash+jqでパースし、既存パイプラインを駆動する。

```nix
# flake.nixから利用
mkArchFromPKGBUILD { pkgbuild = ./packages/newpkg/PKGBUILD; }

# カスタマイズ付き
mkArchFromPKGBUILD {
  pkgbuild = ./PKGBUILD;
  extraNativeBuildInputs = with pkgs; [ cmake ];
  depends = [ "glibc" "openssl" ];  # メタデータオーバーライド
}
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

## Known Issues

### Stage 1ビルドでのライブラリ依存がコンテナに反映されない

現在、各パッケージのStage 1ビルドはnixpkgsの`buildInputs`でライブラリを解決している
（例: bashは`pkgs.readline`と`pkgs.ncurses`をリンク）。
しかし、Stage 2のpatchelfはRPATHを`/usr/lib`に書き換えるだけであり、
対応するライブラリがコンテナのrootfsに存在するかどうかはNixレベルでは検証されない。

**影響**: あるパッケージが依存するライブラリのarchnixパッケージが未実装の場合、
コンテナ内で`error while loading shared libraries: libXXX.so`が発生する。
bashの`libreadline.so.8`欠落（ncurses/readlineパッケージ未実装時）がこの典型例。

**根本原因**: Nixのビルド依存（`buildInputs`）とArchのランタイム依存（`depends`）が
別系統で管理されており、両者の整合性をNixの型システムやビルドグラフで保証する仕組みがない。
各パッケージの`depends`リストはStage 3の`.PKGINFO`メタデータとしてのみ使用され、
実際のリンク先ライブラリの存在確認には使われない。

**現在の回避策**: 新パッケージ追加時は、`ldd`等でリンク先の共有ライブラリを確認し、
対応するarchnixパッケージが実装済みであることを手動で確認する。

## Languages & Tools

- Nix (flake, stdenv.mkDerivation, dockerTools)
- patchelf, bsdtar, fakeroot, zstd, repo-add
