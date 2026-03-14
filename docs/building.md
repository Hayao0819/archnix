# ビルドガイド

## 前提条件

- Nix (flakes 有効)
- x86_64-linux

## 基本操作

### 個別パッケージのビルド

```bash
# Stage 3: .pkg.tar.zst パッケージ生成
nix build .#coreutils

# Stage 1 のみ: ソースからのビルド確認
nix build .#coreutils-built

# Stage 2 のみ: FHS 変換済み tarball
nix build .#coreutils-tarball
```

### 全パッケージビルド

```bash
# 全 .pkg.tar.zst を生成
nix build .#all-packages

# 結果確認
ls -la result/
```

### rootfs 組み立て

```bash
# 全 Stage 2 tarball を展開・マージした rootfs
nix build .#rootfs

# 中身確認
ls result/usr/bin/
```

### pacman リポジトリ構築

```bash
# repo-add で DB 生成
nix build .#repo

# 結果
ls result/
# archnix.db.tar.zst  coreutils-9.6-1-x86_64.pkg.tar.zst  ...
```

### コンテナイメージ生成

```bash
# dockerTools.buildImage で OCI イメージ生成
nix build .#container-image

# Docker にロード
docker load < result

# 実行
docker run --rm archnix ls --version
docker run --rm archnix cat /etc/os-release
```

## flake 出力一覧

| 出力 | 説明 |
|------|------|
| `.#<pkg>` | Stage 3 - .pkg.tar.zst |
| `.#<pkg>-built` | Stage 1 - ソースビルド |
| `.#<pkg>-tarball` | Stage 2 - FHS 化 tarball |
| `.#all-packages` | 全パッケージの symlink join |
| `.#rootfs` | 統合 rootfs |
| `.#repo` | pacman リポジトリ (DB + パッケージ) |
| `.#container-image` | Docker イメージ (tar.zst) |
| `.#default` | = container-image |

`<pkg>` は: filesystem, linux-api-headers, iana-etc, tzdata, glibc, gcc-libs, ncurses, readline, coreutils, bash

## ビルド時間の目安

| パッケージ | 時間 |
|------------|------|
| filesystem | 数秒 |
| linux-api-headers | 1-2 分 |
| iana-etc | 数秒 |
| tzdata | 1 分以下 |
| glibc | 5-10 分 |
| gcc-libs | 10-15 分 |
| ncurses | 1-2 分 |
| readline | 1 分以下 |
| coreutils | 2-3 分 |
| bash | 1-2 分 |
| rootfs + image | 1 分以下 |

gcc-libs が最も時間がかかる（GCC フルソースビルド）。

## 生成パッケージの検証

```bash
# tarball 内容一覧
tar -tf result/*.pkg.tar.zst

# .PKGINFO 確認
tar -xf result/coreutils-*.pkg.tar.zst .PKGINFO -O

# ELF バイナリのパス確認
nix build .#coreutils-tarball
tar -xf result/coreutils-*.tar.zst usr/bin/ls
readelf -d usr/bin/ls | grep -E 'NEEDED|RUNPATH|interpreter'
patchelf --print-interpreter usr/bin/ls
# /usr/lib/ld-linux-x86-64.so.2
patchelf --print-rpath usr/bin/ls
# /usr/lib
```

## トラブルシューティング

### ハッシュミスマッチ

```
error: hash mismatch in fixed-output derivation
         specified: sha256-AAA...
            got:    sha256-BBB...
```

`default.nix` のハッシュを `got:` の値に置き換える。

### flake が認識されない

```
error: Path 'flake.nix' is not tracked by Git
```

`git add -A` を実行する。

### ビルドログの確認

```bash
nix log /nix/store/...-<pkg>.drv
```
