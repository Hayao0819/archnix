# パッケージ追加ガイド

## 手動追加

### 1. ディレクトリ作成

```bash
mkdir -p packages/<pkgname>
```

### 2. default.nix 作成

```nix
{ pkgs, mkArchPackage }:

let
  version = "1.0";

  # Stage 1: ソースからビルド
  built = pkgs.stdenv.mkDerivation {
    pname = "<pkgname>";
    inherit version;

    src = pkgs.fetchurl {
      url = "https://example.com/<pkgname>-${version}.tar.xz";
      hash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
    };

    # ビルドツールのみ（nixpkgs ライブラリは使わない）
    nativeBuildInputs = with pkgs; [ ];

    configureFlags = [
      "--prefix=/usr"
    ];

    dontFixup = true;

    installPhase = ''
      make install DESTDIR=$out
    '';
  };

  tarball = mkArchPackage.mkTarball {
    inherit built version;
    pname = "<pkgname>";
  };

in {
  inherit built tarball;
  arch = mkArchPackage.mkArch {
    inherit tarball version;
    pname = "<pkgname>";
    pkgrel = "1";
    pkgbuild = ./PKGBUILD;
  };
}
```

### 3. PKGBUILD 作成

```bash
pkgname=<pkgname>
pkgver=1.0
pkgrel=1
pkgdesc='Description'
arch=('x86_64')
url='https://example.com'
license=('GPL-3.0-or-later')
depends=('glibc')
```

### 4. flake.nix に登録

`flake.nix` に以下を追加:

```nix
<pkgname> = import ./packages/<pkgname> { inherit pkgs mkArchPackage; };
```

`packageDefs` にも追加。

### 5. ハッシュ修正

```bash
nix build .#<pkgname>-built
# hash mismatch エラーから正しいハッシュをコピーして default.nix を更新
```

### 6. 動作確認

```bash
# 3ステージ全てビルド
nix build .#<pkgname>

# 中身確認
tar -tf result/*.pkg.tar.zst
```

## pkgbuild2nix による自動生成

```bash
# Arch 公式リポから変換
python -m pkgbuild2nix --from-repo extra/<pkgname> -o packages/<pkgname>/

# 生成された default.nix を確認・調整
# - ハッシュ修正
# - nixpkgs ライブラリ依存の除去
# - 必要に応じて configure フラグ調整

# flake.nix に登録
# ビルド確認
nix build .#<pkgname>-built
```

## パッケージ間依存がある場合

他のパッケージのビルド出力を参照する場合（例: glibc → linux-api-headers）:

### default.nix で引数を追加

```nix
{ pkgs, mkArchPackage, some-dep-built }:
# ...
  configureFlags = [
    "--with-something=${some-dep-built}/usr/include"
  ];
```

### flake.nix で渡す

```nix
my-package = import ./packages/my-package {
  inherit pkgs mkArchPackage;
  some-dep-built = some-dep.built;
};
```

## チェックリスト

- [ ] `--prefix=/usr` を指定しているか
- [ ] `dontFixup = true` を設定しているか
- [ ] nixpkgs ライブラリを `buildInputs` に入れていないか
- [ ] ハッシュが正しいか
- [ ] PKGBUILD のメタデータ（depends, arch, license）が正しいか
- [ ] `nix build .#<pkg>` で .pkg.tar.zst が生成されるか
- [ ] 生成された tarball 内のバイナリが `/usr/lib/ld-linux-x86-64.so.2` を参照しているか
