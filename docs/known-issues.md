# 既知の問題

本ドキュメントでは、ArchNix の3つの設計要件に対する現状の問題点を記録する。

## 1. Arch Linux 互換性

### 1.1 `.MTREE` が未生成

pacman はパッケージインストール時に `.MTREE` ファイルを使用してファイルの整合性を検証する（`pacman -Qk`）。
現在の `mkArch`（`lib/mkArchPackage.nix`）は `.PKGINFO` のみ生成し、`.MTREE` を含めていない。

**影響:** `pacman -Qk` によるファイル検証が不可。

**修正方針:** `bsdtar` でアーカイブ作成前に `LANG=C bsdtar -czf .MTREE --format=mtree ...` で生成する。

### 1.2 `.PKGINFO` の `size` が常に 0

```
size = 0
```

インストール済みサイズが常に 0 と記録される。pacman はこの値をディスク使用量の計算に使用する。

**修正方針:** tarball 内の全ファイルサイズを `du -sb` 等で合算し、`size` に設定する。

### 1.3 `.PKGINFO` フィールドの不足

現在の `.PKGINFO` に含まれないフィールド:

- `license` — ライセンス情報
- `group` — パッケージグループ（`base`, `base-devel` 等）
- `provides` — 提供する仮想パッケージ
- `conflict` — 競合パッケージ
- `replaces` — 置き換えるパッケージ
- `backup` — pacman が保護する設定ファイル

### 1.4 depends メタデータとビルド実態の不一致

coreutils の PKGBUILD は `depends=(acl attr glibc gmp libcap openssl)` を宣言するが、
ビルド時は `--without-openssl --without-gmp` で無効化している。

```
# PKGBUILD declares:
depend = acl
depend = gmp
depend = openssl

# But build uses:
configureFlags = [ "--without-openssl" "--without-gmp" ];
```

**影響:** pacman が不要な依存パッケージのインストールを要求する。

**修正方針:** PKGBUILD の `depends` をビルド実態に合わせて修正する（`glibc` のみにする等）。

## 2. ビルド成果物の Nix 依存除去

### 2.1 patchelf がELFバイナリの書き換えに失敗している（致命的）

**現象:** Stage 2 (`mkTarball`) で patchelf が実行されるが、実際にはバイナリが書き換えられていない。

```
# coreutils: interpreter が nix store のまま
$ readelf -l usr/bin/ls | grep interpreter
  [Requesting program interpreter: /nix/store/...-glibc-2.42-51/lib/ld-linux-x86-64.so.2]

# coreutils: RUNPATH も nix store のまま
$ readelf -d usr/bin/ls | grep RUNPATH
  RUNPATH: [/nix/store/...-coreutils-9.6/lib:/nix/store/...-glibc-2.42-51/lib:...]

# gcc-libs: libstdc++.so.6 の RUNPATH も nix store のまま
$ readelf -d usr/lib/libstdc++.so.6 | grep RUNPATH
  RUNPATH: [/nix/store/...-gcc-libs-14.2.0/lib:/nix/store/...-glibc-2.42-51/lib]
```

**根本原因:** `cp -a` が nix store の読み取り専用パーミッションを保持するため、
patchelf がファイルを書き換えられずにエラーとなる。`|| true` でエラーが握り潰されている。

```nix
# lib/mkArchPackage.nix の問題箇所
patchelf --set-interpreter /usr/lib/ld-linux-x86-64.so.2 "$f" 2>/dev/null || true
patchelf --set-rpath /usr/lib "$f" 2>/dev/null || true
```

**影響を受けるパッケージ:**

| パッケージ | interpreter | RUNPATH | 原因 |
|-----------|-------------|---------|------|
| glibc | ✅ FHS | ✅ FHS | ソースビルドのため影響なし |
| gcc-libs | N/A (共有ライブラリ) | ❌ nix store | patchelf 失敗 |
| coreutils | ❌ nix store | ❌ nix store | patchelf 失敗 |
| filesystem, iana-etc, tzdata, linux-api-headers | N/A | N/A | ELF バイナリなし |

**修正方針:** `mkTarball` でファイルコピー後、patchelf 前に `chmod -R u+w staging` を追加する。

### 2.2 ELF バイナリに埋め込まれた nix store パス文字列

patchelf は ELF ヘッダ（interpreter, RPATH/RUNPATH）のみを書き換える。
バイナリのデータセクションに埋め込まれた nix store パス文字列（`__FILE__` マクロ由来のデバッグ情報、
assert メッセージ等）は patchelf では除去できない。

```
$ strings usr/bin/ls | grep /nix/store
/nix/store/...-glibc-2.42-51-dev/include/bits
/nix/store/...-glibc-2.42-51-dev/include/sys
/nix/store/...-gcc-15.2.0/lib/gcc/x86_64-unknown-linux-gnu/15.2.0/include
```

**影響:** 実行時の動作には影響しない（参照先はヘッダファイルのパスであり、ランタイム依存ではない）。
ただし `strings` で検査すると nix store パスが検出される。

**修正方針（任意）:**
- ビルド時に `-g0`（デバッグ情報なし）を指定する
- `strip` でデバッグセクションを除去する
- または許容する（実行時影響なし）

## 3. Nix による純粋性保証

### 3.1 `.PKGINFO` の `builddate` が非再現的

```nix
builddate = $(date +%s)
```

`date +%s` は実行時の現在時刻を返すため、ビルドごとに異なる値が生成される。
Nix はデリベーションの出力内容を検証しない（content-addressed ではない）ため
キャッシュ破壊は起きないが、同一入力からのビルドがビット再現可能ではない。

**修正方針:** `$SOURCE_DATE_EPOCH` を使用する（Nix サンドボックスで自動設定される）。

```nix
builddate = ''${SOURCE_DATE_EPOCH:-0}
```

### 3.2 PKGBUILD の `source` コマンドによる depends 抽出が脆弱

```bash
(source "${pkgbuild}" 2>/dev/null && for d in "''${depends[@]}"; do echo "depend = $d"; done) >> .PKGINFO || true
```

この方法は以下のケースで失敗する:

- PKGBUILD 内で未定義の変数を参照している場合
- `depends` が条件分岐で動的に決定される場合
- PKGBUILD が外部コマンド（`pacman`, `makepkg` 等）に依存している場合

**影響:** depends の抽出が不完全になるか、サイレントに失敗する可能性がある。

**修正方針:** Nix 側で depends リストを直接定義し、PKGBUILD からの抽出に頼らない。
