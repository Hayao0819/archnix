# NixOS ブートストラップとの比較

ArchNix の 3 ステージパイプラインと NixOS のブートストラップ手法を比較する。

## 設計思想の違い

| 観点 | NixOS | ArchNix |
|------|-------|---------|
| 目的 | 種バイナリから完全に自己完結した OS を構築 | nixpkgs の既存インフラを借りて Arch 互換パッケージを生成 |
| ファイルシステム | `/nix/store/<hash>-<name>/`（非 FHS） | FHS 準拠（`/usr/bin`, `/usr/lib`） |
| バイナリのリンク先 | `/nix/store/...` 内の絶対パス | `/usr/lib/ld-linux-x86-64.so.2`, RPATH=`/usr/lib` |
| 最終成果物 | NixOS system closure | `.pkg.tar.zst` + pacman リポジトリ + Docker コンテナ |

## ブートストラップチェーン

### NixOS: 5 段階の自己参照的ブートストラップ

NixOS は約 21MB の種バイナリ（bootstrap-tools）から出発し、段階的にすべてのビルドツールを
ソースから再ビルドして種への依存をゼロにする。

```
bootstrap-tools (21MB の種バイナリ: busybox, glibc, gcc, binutils 等)
  → Stage 0: 種を展開、patchelf で /nix/store パスに修正
  → Stage 1: binutils をソースからビルド
  → Stage 2: glibc をソースからビルド
  → Stage 3: gmp/mpfr/mpc/isl をビルド（gcc の依存）
  → Stage 4: gcc をソースからビルド
  → Final stdenv: 全ツールを Stage 4 の gcc で再ビルド → 種への依存がゼロに
```

gcc と glibc の循環依存（gcc のビルドに glibc ヘッダが必要、glibc のビルドに gcc が必要）を
解消するために 5 段階が必要になっている。

実験的には hex0（512 バイトの最小シード）からの完全ソースブートストラップも進行中であり、
事前ビルド済みバイナリへの信頼を一切不要にする取り組みがある。

### ArchNix: 3 段階のフォーマット変換パイプライン

ArchNix は nixpkgs の完成済み stdenv（NixOS のブートストラップ済み環境）をそのまま利用する。

```
nixpkgs の stdenv（ブートストラップ済み gcc, glibc, coreutils 等）
  → Stage 1 (built): stdenv.mkDerivation でソースビルド（--prefix=/usr）
  → Stage 2 (tarball): patchelf で FHS 化（/nix/store → /usr/lib）
  → Stage 3 (arch): .PKGINFO を添えて .pkg.tar.zst 生成
```

ArchNix はブートストラップを行わない。これは設計上の欠陥ではなく、
「Nix のビルド再現性」と「Arch のパッケージ形式・FHS レイアウト」の両立を意図した選択である。

## patchelf の使い方が真逆

同じツール（patchelf）を正反対の目的で使用している点が興味深い。

| | NixOS | ArchNix |
|---|-------|---------|
| タイミング | Stage 0 で bootstrap-tools 展開時 + 毎パッケージの fixupPhase | Stage 2 |
| 変換方向 | FHS パス → `/nix/store/...` | `/nix/store/...` → FHS パス（`/usr/lib`） |
| 目的 | Nix store 内で自己完結させる | Nix store から脱出して FHS 環境で動作させる |

## 依存解決の仕組み

### NixOS: ビルドグラフによる構造的保証

各パッケージの ELF バイナリには `/nix/store/<hash>-glibc-2.38/lib/libc.so.6` のような
絶対パスがハードコードされる。ランタイム依存はビルド時に構造的に解決済みであり、
パスが壊れる＝store path が GC されたということを意味する。
依存が不足すればビルドが失敗するため、**原理的にランタイム依存の不整合は発生しない**。

### ArchNix: 二重の依存管理系統

- **ビルド時**: `buildInputs` で nixpkgs のライブラリを参照（例: `pkgs.readline`）
- **ランタイム**: patchelf で一律 `/usr/lib` に書き換え

対応するライブラリが rootfs に実際に存在するかは Nix レベルで保証されない。
新パッケージ追加時に、その依存ライブラリの archnix パッケージが未実装であれば、
コンテナ内で `error while loading shared libraries` が発生する。
（詳細は [Known Issues](known-issues.md) を参照）

## システム組み立て

### NixOS

1. モジュールシステムが `system.build.toplevel` を遅延評価
2. kernel, initrd, systemd units, `/etc` ツリー, 全パッケージを含む単一 closure を生成
3. `nixos-rebuild switch` で原子的に切り替え
4. 各世代へのロールバックが可能（プロファイルのシンボリックリンク切り替え）

`/etc` のファイルは `/etc/static → /nix/store/<hash>-etc/etc/` へのシンボリックリンクとして
宣言的に管理される。mutable なファイル（`/etc/passwd` 等）は別途管理。

### ArchNix

1. `mkRootfs` が全 Stage 2 tarball を `tar -xf` で展開・マージ
2. `mkRepo` で pacman リポジトリ DB を構築（repo-add）
3. `dockerTools.buildImage` でコンテナイメージ化

ロールバックの仕組みはコンテナ内には存在しない（Nix の store レベルでは可能）。

## まとめ

ArchNix は NixOS のブートストラップの**成果物の上に乗るビルドシステム**である。
NixOS が 5 段階かけて達成する「種バイナリからの信頼の連鎖の構築」を自ら行わず、
nixpkgs の stdenv をそのまま借用してソースビルドし、ELF バイナリを FHS に変換して
Arch 形式にパッケージングする。

この設計により、NixOS のブートストラップと比較して以下のトレードオフが生まれる:

- **利点**: ブートストラップの複雑さを回避、nixpkgs の膨大なビルドインフラを再利用可能
- **欠点**: ランタイム依存の整合性が構造的に保証されない、nixpkgs への完全な依存
