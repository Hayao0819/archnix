# 現在の実装の制限事項と不足点

本ドキュメントでは、ArchNix の現在の実装において不足している機能・未解決の設計上の問題を
網羅的に列挙する。[既知の問題](known-issues.md) がバグや技術的問題を扱うのに対し、
本ドキュメントは「そもそも存在しない機能」を対象とする。

---

## 1. ブート不可能

現在の成果物は Docker コンテナイメージのみであり、ベアメタルや VM での起動はできない。

| 不足コンポーネント | 説明 |
|---|---|
| Linux カーネル | `linux-api-headers`（ヘッダのみ）は存在するが、コンパイル済みカーネル（`vmlinuz`）は未実装 |
| ブートローダー | GRUB, systemd-boot, syslinux 等のブートローダーが存在しない |
| initramfs | カーネルが rootfs をマウントするための初期 RAM ディスクが未実装 |
| カーネルモジュール | `/lib/modules/` 以下のモジュール群と `depmod` が存在しない |
| `/boot` ディレクトリ | カーネルイメージや initramfs を配置するディレクトリが未構成 |

コンテナ用途に限定する設計判断であれば問題ないが、「Arch Linux の再実装」を目指す場合は
これらの実装が必要になる。

---

## 2. テスト基盤が存在しない

自動テストが一切存在せず、品質保証は完全に手動で行われている。

### 不足しているテスト

- **Nix 関数のユニットテスト**: `mkTarball`, `mkArch`, `mkArchFromPKGBUILD` 等の入出力検証
- **パッケージ内容のインテグレーションテスト**: `.pkg.tar.zst` に期待するファイルが含まれているか
- **patchelf 変換の検証テスト**: ELF バイナリの interpreter/RPATH が正しく書き換えられているか
- **コンテナスモークテスト**: `docker run` で基本コマンドが実行可能か
- **ランタイム依存テスト**: `ldd` でリンク先ライブラリが rootfs に存在するか
- **回帰テスト**: 変更後に既存パッケージが壊れていないか

### 不足しているインフラ

- CI/CD パイプライン（GitHub Actions 等）が未構成
- 自動ハッシュ更新の仕組みがない
- Nix コードの lint（nixfmt, statix 等）が未導入
- アップストリームのバージョン更新検知がない

---

## 3. 依存関係の整合性を Nix で保証できない

本プロジェクトの根本的な設計上の制約。

### 二重の依存管理系統

```
[Nix のビルド依存]                  [Arch のランタイム依存]
buildInputs = [ pkgs.readline ]     depends = [ "readline" ]
         ↓                                    ↓
  ビルド時リンク解決                  .PKGINFO メタデータ記録のみ
  (nixpkgs の .so を参照)            (rootfs 上の存在は未検証)
```

- `buildInputs` でリンクしたライブラリの archnix パッケージが rootfs に存在しなければ、
  コンテナ内で `error while loading shared libraries` が発生する
- Nix のビルドグラフと Arch の `depends` リストは完全に独立しており、
  両者の整合性を型システムやビルドグラフで強制する仕組みがない
- 新パッケージ追加時は `ldd` による手動確認が必要

### glibc バージョンの追従

nixpkgs の stdenv でビルドされたバイナリは nixpkgs の glibc（現在 2.42）の
シンボルバージョンに依存する。rootfs の glibc バージョンが不一致の場合
`GLIBC_2.xx not found` エラーが発生するため、手動でバージョンを同期させる必要がある。

---

## 4. pacman が動作しない

pacman 自体がパッケージとして未実装であり、コンテナ内でのパッケージ管理ができない。

### pacman パッケージの不足

- `pacman` 本体が未実装（ビルドが複雑: libmakepkg, libalpm, gpgme 等の依存がある）
- `archlinux-keyring` が未実装（GPG 鍵管理）
- `pacman-mirrorlist` が未実装

### pacman 互換性の問題（パッケージ側）

| 不足機能 | 影響 |
|---|---|
| `.MTREE` ファイル未生成 | `pacman -Qk`（ファイル整合性検証）が不可 |
| パッケージ署名なし | `pacman -V` での検証不可、SigLevel 設定で Never が必要 |
| `.install` スクリプト未対応 | post_install/post_upgrade フックが動作しない |
| `optdepends` フィールド未対応 | オプショナル依存の情報が欠落 |
| `/etc/pacman.conf` 未生成 | pacman の設定ファイルが存在しない |
| `/etc/pacman.d/mirrorlist` 未生成 | リモートリポジトリの参照先がない |

---

## 5. リモートリポジトリの配信手段がない

`nix build .#repo` で pacman リポジトリ DB（`archnix.db.tar.zst` + `.pkg.tar.zst` 群）は
生成されるが、これを配信する仕組みが存在しない。

- HTTP サーバー（nginx, caddy 等）のセットアップがない
- リポジトリのリモート公開設定がない
- ミラー管理の仕組みがない
- 差分更新（delta packages）に非対応
- リポジトリ署名（`archnix.db.sig`）が未実装
- `pacman -Sy` でリポジトリを同期する手段がない

---

## 6. base グループのパッケージが大幅に不足

10 パッケージのみ実装済みで、Arch Linux の `base` グループ（約 30+ パッケージ）の
多くが欠落している。

### 実装済み（10）

filesystem, linux-api-headers, iana-etc, tzdata, glibc, gcc-libs,
ncurses, readline, coreutils, bash

### 未実装の主要パッケージ

| カテゴリ | パッケージ |
|---|---|
| テキスト処理 | file, findutils, grep, sed, gawk, diffutils, less |
| アーカイブ | tar, bzip2, gzip, xz |
| パッケージ管理 | pacman, archlinux-keyring |
| ユーザー管理 | shadow, util-linux |
| プロセス管理 | procps-ng, psmisc |
| ネットワーク | iproute2, iputils |
| init システム | systemd, systemd-sysvcompat |
| その他 | gettext, licenses, pciutils |

`grep`, `sed`, `find` すら存在しないため、シェルスクリプトの大半が動作しない。

---

## 7. セキュリティ機能の欠如

### パッケージ署名

- `.pkg.tar.zst` ファイルに GPG 署名がない
- リポジトリ DB にも署名がない
- `archlinux-keyring` に相当する鍵管理基盤がない
- ソース tarball の署名検証を行っていない（ハッシュ検証のみ）

### コンテナセキュリティ

- 全プロセスが root で実行される（非特権ユーザーの設定がない）
- seccomp プロファイルの設定がない
- capabilities の制限設定がない
- read-only rootfs の考慮がない

### ビルドセキュリティ

- `mkArchFromPKGBUILD` でハッシュが不明な場合 `lib.fakeHash` にフォールバックする
- ソース取得先の URL が HTTPS であることの強制がない

---

## 8. ビルド再現性の問題

### 非決定的な出力

- `.PKGINFO` の `builddate` が `date +%s` を使用しており、ビルドごとに異なる値になる
  （`$SOURCE_DATE_EPOCH` を使用すべき）
- 同一入力から同一の `.pkg.tar.zst` が生成されることが保証されない

### Nix store パスの残留

- patchelf は ELF ヘッダ（interpreter, RPATH）のみ書き換える
- バイナリのデータセクションに埋め込まれた nix store パス文字列
  （`__FILE__` マクロ由来のデバッグ情報等）は除去されない
- `strings` コマンドで nix store パスが検出可能（実行時影響はなし）

---

## 9. システム設定の不整合

### nsswitch.conf が未実装の systemd を参照

`/etc/nsswitch.conf` が以下のように設定されているが、参照先のモジュールが存在しない:

```
passwd: files systemd        ← systemd-nss が未実装
group: files [SUCCESS=merge] systemd
shadow: files systemd
hosts: mymachines resolve [!UNAVAIL=return] files myhostname dns
       ↑ systemd-machined  ↑ systemd-resolved        ↑ systemd-nss
```

`files` へのフォールバックにより致命的エラーにはならないが、
NSS 解決時に毎回 systemd モジュールのロード試行→失敗が発生する。

### その他の設定不備

| ファイル | 問題 |
|---|---|
| `/etc/resolv.conf` | 空（ネームサーバー未設定）。Docker は通常これを自動マウントするが、明示的でない |
| `/etc/group` | `systemd-journal` グループが定義されているが systemd は未実装 |
| `/etc/locale.conf` | 存在しない（`LANG=C.UTF-8` は Docker ENV のみ） |
| `/etc/localtime` | 未設定（tzdata パッケージは存在するがシンボリックリンク未作成） |
| `/etc/hostname` | 存在しない |
| `/etc/machine-id` | 存在しない（systemd が必要とする） |
| `/usr/lib/locale/` | ディレクトリのみ存在、ロケールデータ未生成（`locale-gen` 未実行） |
| `/etc/ld.so.cache` | 未生成（`ldconfig` 未実行）|

---

## 10. コンテナイメージの制限

### 設定の不足

- `HOME`, `USER`, `LOGNAME` 環境変数が未設定
- `ENTRYPOINT` ではなく `Cmd` を使用（`docker run archnix <cmd>` で bash が置換される）
- PID 1 が bash（シグナルハンドリングが不完全、ゾンビプロセスの reap が行われない）
- ヘルスチェック設定がない
- `EXPOSE`, `VOLUME`, `LABEL`, `STOPSIGNAL` が未設定

### init システムの不在

- systemd, OpenRC, runit 等の init システムが未実装
- サービス管理ができない
- `docker stop` 時の graceful shutdown が保証されない

---

## 11. アーキテクチャが x86_64 に限定

```nix
# flake.nix
system = "x86_64-linux";  # ハードコード
```

- aarch64（ARM, Apple Silicon）非対応
- i686（32bit）非対応
- riscv64, s390x 等の他アーキテクチャ非対応
- patchelf の interpreter パスが `/usr/lib/ld-linux-x86-64.so.2` にハードコードされている
- `arch = "x86_64"` がデフォルト値としてハードコードされている

マルチアーキテクチャ対応には、interpreter パスの動的決定と
`flake.nix` の `eachSystem` パターンへの移行が必要。

---

## 12. mkArchFromPKGBUILD の制限

- **IFD（Import From Derivation）を使用**: `nix flake show` や `nix flake check` で
  追加のビルドが必要になり、評価が遅い
- **split packages 未対応**: `pkgname` が配列の PKGBUILD（例: `qt5-base`）を処理できない
- **makepkg 関数の互換性が最小限**: `msg()`, `msg2()`, `warning()`, `error()` のスタブのみ提供。
  `check()` 関数は呼び出されない
- **b2sums のみの PKGBUILD**: ハッシュが `lib.fakeHash` にフォールバックし、
  初回ビルドは必ず失敗する
- **epoch 未処理**: PKGBUILD の `epoch` フィールドがバージョン文字列に反映されない
- **`.install` スクリプト未対応**: `post_install()` 等のフックが無視される

---

## 13. lib/ ヘルパーの不足機能

### mkArchPackage.nix

- `.MTREE` ファイルを生成しない
- split packages に非対応
- post-install / pre-remove スクリプトのサポートがない
- changelog の生成機能がない
- `pkgver()` 関数（動的バージョン決定）に非対応

### mkRootfs.nix

- パッケージ間のファイル競合を検出しない（後から展開されたパッケージが上書き）
- `ldconfig` を実行しない（`/etc/ld.so.cache` が生成されない）
- tarball 展開時のエラーが `2>/dev/null || true` で握り潰される
- パッケージの展開順序が依存関係を考慮していない

### mkRepo.nix

- リポジトリ署名（`repo-add --sign`）に非対応
- リポジトリ名が `archnix` にハードコードされている
- 複数リポジトリ（core, extra, multilib 等）の構成に非対応
- `repo-add --remove` によるパッケージ削除に非対応

### mkContainerImage.nix

- イメージ名・タグ以外のカスタマイズ性が低い
- マルチステージビルドに非対応
- レイヤー分割なし（全パッケージが単一レイヤー）
- `buildLayeredImage` への移行で改善可能だが未実施

---

## 14. パッケージ間の相互作用に関する問題

- **ファイル競合の検出がない**: 2つのパッケージが同じパスにファイルをインストールしても警告なし
- **仮想パッケージ**: `provides`/`conflicts` は `.PKGINFO` に記録されるが、
  ビルド時に検証されない
- **パッケージグループ**: `groups` メタデータは記録のみ、グループ単位の操作は不可
- **依存の循環検出がない**: 循環依存があっても警告なし
- **トポロジカルソートの検証がない**: `flake.nix` での手動順序付けに依存

---

## 15. gcc-libs のビルド効率

`gcc-libs` パッケージはランタイムライブラリ（`libstdc++.so`, `libgcc_s.so` 等）のみを
必要とするが、GCC 全体をソースからフルビルドしている（約 10-15 分）。
`--disable-bootstrap` で高速化しているものの、本質的に非効率。

nixpkgs の `pkgs.gcc.cc.lib` からランタイムライブラリを抽出する方式のほうが
遥かに高速だが、「ソースからビルド」の原則に反する。

---

## 16. バージョン管理の自動化がない

- アップストリームの新バージョンリリースを検知する仕組みがない
- ソースハッシュの自動更新がない
- nixpkgs の glibc バージョン変更に追従する自動化がない
- Renovate / Dependabot 等の依存更新ツールが未導入
- パッケージバージョンの一覧表示コマンドがない
