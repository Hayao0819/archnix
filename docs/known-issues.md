# 既知の問題

本ドキュメントでは、ArchNix の設計上の問題点と修正済みの問題を記録する。

## 未解決の問題

### 1. Stage 1 ビルドでのライブラリ依存がコンテナに反映されない

各パッケージの Stage 1 ビルドは nixpkgs の `buildInputs` でライブラリを解決している
（例: bash は `pkgs.readline` と `pkgs.ncurses` をリンク）。
しかし Stage 2 の patchelf は RPATH を `/usr/lib` に書き換えるだけであり、
対応するライブラリがコンテナの rootfs に存在するかどうかは Nix レベルでは検証されない。

**影響:** あるパッケージが依存するライブラリの archnix パッケージが未実装の場合、
コンテナ内で `error while loading shared libraries: libXXX.so` が発生する。
bash の `libreadline.so.8` 欠落（ncurses/readline パッケージ未実装時）がこの典型例。

**根本原因:** Nix のビルド依存（`buildInputs`）と Arch のランタイム依存（`depends`）が
別系統で管理されており、両者の整合性を Nix の型システムやビルドグラフで保証する仕組みがない。

**現在の回避策:** 新パッケージ追加時は、`ldd` 等でリンク先の共有ライブラリを確認し、
対応する archnix パッケージが実装済みであることを手動で確認する。

### 2. glibc バージョンの nixpkgs 追従が必要

Stage 1 で nixpkgs の stdenv を使ってビルドされたバイナリは、nixpkgs の glibc
（現在 2.42）のシンボルバージョンに依存する。rootfs に含まれる glibc のバージョンが
これより古いと `GLIBC_2.xx not found` エラーが発生する。

**回避策:** `packages/glibc/default.nix` のバージョンを nixpkgs の glibc と一致させる。

### 3. `.MTREE` が未生成

pacman はパッケージインストール時に `.MTREE` ファイルを使用してファイルの整合性を検証する（`pacman -Qk`）。
現在の `mkArch`（`lib/mkArchPackage.nix`）は `.PKGINFO` のみ生成し、`.MTREE` を含めていない。

**影響:** `pacman -Qk` によるファイル検証が不可。

**修正方針:** `bsdtar` でアーカイブ作成前に `LANG=C bsdtar -czf .MTREE --format=mtree ...` で生成する。

### 4. ELF バイナリに埋め込まれた nix store パス文字列

patchelf は ELF ヘッダ（interpreter, RPATH/RUNPATH）のみを書き換える。
バイナリのデータセクションに埋め込まれた nix store パス文字列（`__FILE__` マクロ由来のデバッグ情報等）
は patchelf では除去できない。

**影響:** 実行時の動作には影響しない（参照先はヘッダファイルのパスであり、ランタイム依存ではない）。
ただし `strings` で検査すると nix store パスが検出される。

**修正方針（任意）:** ビルド時に `-g0` を指定するか、`strip` でデバッグセクションを除去する。

### 5. `.PKGINFO` の `builddate` が非再現的

`date +%s` は実行時の現在時刻を返すため、ビルドごとに異なる値が生成される。
同一入力からのビルドがビット再現可能ではない。

**修正方針:** `$SOURCE_DATE_EPOCH` を使用する。

## 修正済みの問題

### [FIXED] patchelf がファイル書き換えに失敗する

`cp -a` が nix store の読み取り専用パーミッションを保持するため、
patchelf がファイルを書き換えられずにエラーとなっていた。`|| true` でエラーが握り潰されていた。

**修正:** `mkTarball` で patchelf 実行前に `chmod -R u+w staging` を追加。

### [FIXED] ld-linux の RUNPATH アサーション失敗

patchelf が `ld-linux-x86-64.so.2` に対して `--set-rpath /usr/lib` を設定すると、
glibc ブートストラップ時に `Assertion 'info[DT_RUNPATH] == NULL' failed!` が発生していた。

**修正:** `ld-linux-*` ファイルに対しては `--remove-rpath` を使用するよう分岐を追加。

### [FIXED] glibc ランタイム .so が lib64/ に残留

glibc の `make install` は x86_64 ではランタイム .so ファイルを `$DESTDIR/lib64/` に配置する。
以前はこのディレクトリの処理が不完全で、`ld-linux-x86-64.so.2` がシンボリックリンクで上書きされていた。

**修正:** `installPhase` で `lib64/` 内の実ファイルを `usr/lib/` に移動してから互換シンボリックリンクを作成。

### [FIXED] `.PKGINFO` の `size` が常に 0

**修正:** `du -sb` でインストール済みサイズを計算するように変更。

### [FIXED] `.PKGINFO` フィールドの不足

license, provides, conflict, replaces, backup, group フィールドが欠落していた。

**修正:** `mkArch` が Nix 引数として全メタデータを受け取り、`.PKGINFO` に出力するように変更。

### [FIXED] PKGBUILD の `source` コマンドによる depends 抽出が脆弱

PKGBUILD を bash で `source` して depends を動的に抽出する方法は不安定だった。

**修正:** パッケージメタデータを Nix 側で直接定義する方式に変更。PKGBUILD ファイルは不要になった。
