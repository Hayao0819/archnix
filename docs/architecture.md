# ArchNix アーキテクチャ

## 概要

ArchNix は Arch Linux のパッケージビルドバックエンドを Nix で置き換える実験プロジェクトである。
各パッケージをアップストリームソースから Nix の `stdenv.mkDerivation` で独自にビルドし、
`patchelf` で FHS 準拠に変換した `.pkg.tar.zst` を生成する。
最終成果物は Docker コンテナイメージとして出力され、コンテナ自体に Nix は含まない。

## ディレクトリ構成

```
archnix/
├── flake.nix                  # ルートflake（全パッケージ・イメージを集約）
├── flake.lock
├── lib/
│   ├── mkArchPackage.nix      # 共通 Stage2/Stage3 ヘルパー（mkTarball, mkArch, mkArchPackage）
│   ├── mkArchFromPKGBUILD.nix # PKGBUILDから直接ビルドする純Nix関数 (IFD)
│   ├── depmap.nix             # Archパッケージ名→nixpkgs属性名マッピング
│   ├── mkRootfs.nix           # Stage2 tarball群 → 統合rootfs
│   ├── mkRepo.nix             # Stage3 .pkg.tar.zst → pacmanリポジトリDB
│   └── mkContainerImage.nix   # dockerTools.buildImage ラッパー
├── packages/
│   └── <pkg-name>/
│       └── default.nix        # 3ステージビルド定義
└── docs/
```

## 3ステージパイプライン（Tony Finn 方式）

各パッケージは以下の3ステージで構築される。

### Stage 1: ソースビルド (`built`)

nixpkgs の `stdenv` をビルド環境として使用し、アップストリームのソース tarball からビルドする。
nixpkgs のパッケージをライブラリ依存として使用しない（ビルドツールのみ許可）。

```nix
built = pkgs.stdenv.mkDerivation {
  pname = "coreutils";
  version = "9.6";
  src = pkgs.fetchurl {
    url = "https://ftp.gnu.org/gnu/coreutils/coreutils-9.6.tar.xz";
    hash = "sha256-...";
  };
  configureFlags = [ "--prefix=/usr" ];
  dontFixup = true;
};
```

重要な原則:
- `--prefix=/usr` で FHS パスにインストール
- `dontFixup = true` で nixpkgs の自動パッチを無効化
- `nativeBuildInputs` にはビルドツール（perl, bison 等）を許可
- `buildInputs` に nixpkgs のライブラリを使用する場合、対応する archnix パッケージが
  rootfs に含まれていることを手動で確認する必要がある（[既知の問題](known-issues.md)参照）

### Stage 2: FHS 変換 (`tarball`)

`patchelf` で全 ELF バイナリ/共有ライブラリのインタプリタと RPATH を書き換え、
zstd 圧縮 tarball を生成する。

```
インタプリタ: /nix/store/...-glibc/lib/ld-linux-x86-64.so.2
    ↓ patchelf
インタプリタ: /usr/lib/ld-linux-x86-64.so.2

RPATH: /nix/store/...-openssl/lib:/nix/store/...-zlib/lib
    ↓ patchelf
RPATH: /usr/lib
```

共通ヘルパー `lib/mkArchPackage.nix` の `mkTarball` が処理する。

注意: `ld-linux-x86-64.so.2`（動的リンカ）は特別扱いで `patchelf --remove-rpath` を使用する。
glibc はブートストラップ時に動的リンカの `DT_RUNPATH` が NULL であることをアサートするため。

### Stage 3: Arch パッケージ化 (`arch`)

`.PKGINFO` メタデータ（pkgdesc, url, license, depends, provides, conflicts, replaces, backup, groups）
を Nix 引数から生成し、`bsdtar` で `.pkg.tar.zst` を作成する。
pacman で認識可能な標準的な Arch パッケージ形式。

## パッケージ間依存

```
linux-api-headers ──→ glibc ──→ gcc-libs ──→ ncurses ──→ readline ──→ bash
iana-etc ──→ filesystem ─┘                      │
tzdata ──────────────────┘                      └──→ coreutils
```

パッケージ間の依存は `flake.nix` で管理し、ビルド出力を引数として渡す:

```nix
glibc = import ./packages/glibc {
  inherit pkgs mkArchPackage;
  linux-api-headers-built = linux-api-headers.built;
};
```

## コンテナイメージ生成

全パッケージのビルドからコンテナイメージ出力までの流れ:

```
packages/*/default.nix
    ↓ Stage 1 (built)
各パッケージのソースビルド出力
    ↓ Stage 2 (tarball)  ← lib/mkArchPackage.nix
FHS 化された tarball
    ↓ lib/mkRootfs.nix
統合 rootfs（全 tarball を展開・マージ）
    ↓ lib/mkContainerImage.nix
docker-image-archnix.tar.zst  ← dockerTools.buildImage
```

並行して:
```
packages/*/default.nix
    ↓ Stage 3 (arch)  ← lib/mkArchPackage.nix
.pkg.tar.zst ファイル群
    ↓ lib/mkRepo.nix
pacman リポジトリ DB (repo-add)
```

## nixpkgs 利用方針

| 用途 | 使用可否 | 例 |
|------|----------|-----|
| ビルド基盤 | OK | `stdenv.mkDerivation`, `fetchurl`, `runCommand` |
| ビルドツール | OK (nativeBuildInputs) | `perl`, `bison`, `python3`, `texinfo` |
| ビルドライブラリ | 条件付きOK (buildInputs) | `pkgs.readline`, `pkgs.ncurses`（対応パッケージが rootfs に必要） |
| コンテナ生成 | OK | `dockerTools.buildImage` |
| パッケージング | OK | `patchelf`, `fakeroot`, `bsdtar`, `zstd` |

注意: `buildInputs` で nixpkgs ライブラリを使用する場合、ビルドされたバイナリは nixpkgs の
glibc バージョンに依存する。rootfs に含まれる glibc のバージョンを nixpkgs と一致させること
（現在: glibc 2.42）。詳細は [既知の問題](known-issues.md) を参照。
