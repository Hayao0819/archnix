# mkArchFromPKGBUILD

## 概要

PKGBUILD ファイルから直接 Arch パッケージをビルドする純 Nix 関数。
IFD (Import From Derivation) で PKGBUILD を bash+jq でパースし、
既存の 3 ステージパイプライン（mkTarball/mkArch）を駆動する。

以前の Python 製 `pkgbuild2nix` コードジェネレータを置き換えたもの。
コード生成ではなくランタイム関数として動作するため、PKGBUILD の変更が即座に反映される。

## 使い方

### 基本

```nix
# flake.nix から
mkArchFromPKGBUILD = import ./lib/mkArchFromPKGBUILD.nix {
  inherit pkgs lib mkArchPackage;
};

newpkg = mkArchFromPKGBUILD { pkgbuild = ./packages/newpkg/PKGBUILD; };
# → { built, tarball, arch }
```

### カスタマイズ付き

```nix
newpkg = mkArchFromPKGBUILD {
  pkgbuild = ./PKGBUILD;
  extraNativeBuildInputs = with pkgs; [ cmake ];
  extraBuildInputs = with pkgs; [ openssl ];
  depends = [ "glibc" "openssl" ];  # メタデータオーバーライド
};
```

### flake.nix での登録

```nix
newpkg = mkArchFromPKGBUILD { pkgbuild = ./packages/newpkg/PKGBUILD; };

# packageDefs に追加
packageDefs = {
  inherit ... newpkg;
};
```

## API

```nix
{
  pkgbuild,                      # Path: PKGBUILD ファイルパス（必須）
  extraNativeBuildInputs ? [],   # 追加ビルドツール
  extraBuildInputs ? [],         # 追加ビルドライブラリ
  files ? null,                  # Stage 2 カスタムファイル配置スクリプト

  # メタデータオーバーライド（null = PKGBUILD から自動取得）
  pname ? null,
  version ? null,
  pkgdesc ? null,
  url ? null,
  license ? null,
  arch ? null,
  depends ? null,
  makedepends ? null,
  provides ? null,
  conflicts ? null,
  replaces ? null,
  backup ? null,
  groups ? null,
}
```

戻り値: `{ built, tarball, arch }` — 既存パッケージと同じ形式。

## 内部構成

### parsePKGBUILD (IFD)

PKGBUILD を bash で `source` し、jq で JSON に変換、`builtins.fromJSON` で Nix attrset に読み込む。

```
PKGBUILD → [bash source + jq] → JSON → builtins.fromJSON → Nix attrset
```

抽出するフィールド: pkgname, pkgver, pkgrel, epoch, pkgdesc, url, source, sha256sums,
sha512sums, b2sums, md5sums, depends, makedepends, provides, conflicts, replaces,
backup, groups, license, arch, options

### fetchSource

PKGBUILD の `source=()` エントリを Nix の fetcher に変換する。

| PKGBUILD 形式 | Nix 変換先 |
|---|---|
| `https://...file.tar.gz` | `pkgs.fetchurl { url; sha256; }` |
| `name::https://...` | `pkgs.fetchurl { url; sha256; }` (name:: 除去) |
| `git+https://...#tag=v1.0` | `pkgs.fetchgit { url; rev; hash; }` |
| `local-file.patch` | `${builtins.dirOf pkgbuild}/filename` |

sha256sums/sha512sums/md5sums 対応。b2sums のみの場合は `lib.fakeHash`。

### resolveDep (depmap.nix)

Arch パッケージ名を nixpkgs の属性に解決する。`lib/depmap.nix` に約 130 エントリのマッピングを持つ。

```
"gcc-libs" → pkgs.gcc.cc.lib
"pkg-config" → pkgs.pkg-config
"python" → pkgs.python3
```

バージョン制約（`glibc>=2.27`）は自動的に除去される。
ドットパス（`gcc.cc.lib`）にも対応。

## 制限事項

- IFD を使用するため、`nix flake check` や `nix flake show` で事前評価が必要
- split packages（`pkgname` が配列）は未対応
- 複雑な `prepare()` / `build()` ロジックは手動調整が必要な場合あり
- PKGBUILD 内で `makepkg` 固有関数を使用している場合、最小限のスタブのみ提供される
