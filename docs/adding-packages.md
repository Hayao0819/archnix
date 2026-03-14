# パッケージ追加ガイド

## 方法 1: 手動定義（推奨）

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

    # ビルドツール
    nativeBuildInputs = with pkgs; [ ];

    # ライブラリ依存（使用する場合は対応 archnix パッケージが必要）
    buildInputs = with pkgs; [ ];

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
    pkgdesc = "Package description";
    url = "https://example.com";
    license = [ "GPL-3.0-or-later" ];
    depends = [ "glibc" ];
  };
}
```

### 3. flake.nix に登録

`flake.nix` に以下を追加:

```nix
<pkgname> = import ./packages/<pkgname> { inherit pkgs mkArchPackage; };
```

`packageDefs` にも追加。

### 4. git add して ハッシュ修正

```bash
git add packages/<pkgname>/
nix build .#<pkgname>-built
# hash mismatch エラーから正しいハッシュをコピーして default.nix を更新
```

### 5. 動作確認

```bash
# 3ステージ全てビルド
nix build .#<pkgname>

# 中身確認
tar -tf result/*.pkg.tar.zst

# コンテナに含めてテスト
nix build .#container-image && docker load < result
docker run --rm archnix <pkgname> --version
```

## 方法 2: mkArchFromPKGBUILD（PKGBUILD ベース）

既存の PKGBUILD ファイルから直接パッケージをビルドする。
詳細は [mkArchFromPKGBUILD](pkgbuild2nix.md) を参照。

```nix
# flake.nix
<pkgname> = mkArchFromPKGBUILD { pkgbuild = ./packages/<pkgname>/PKGBUILD; };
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

## カスタムファイル配置

Stage 2 で特定のファイルのみ tarball に含める場合、`files` 引数を使用:

```nix
tarball = mkArchPackage.mkTarball {
  inherit built version;
  pname = "<pkgname>";
  files = ''
    if [ -d "${built}/usr" ]; then
      cp -a ${built}/usr staging/usr
    fi
    if [ -d "${built}/etc" ]; then
      cp -a ${built}/etc staging/etc
    fi
  '';
};
```

## チェックリスト

- [ ] `--prefix=/usr` を指定しているか
- [ ] `dontFixup = true` を設定しているか
- [ ] ハッシュが正しいか
- [ ] `mkArch` にメタデータ（pkgdesc, url, license, depends）を指定しているか
- [ ] `nix build .#<pkg>` で .pkg.tar.zst が生成されるか
- [ ] 生成された tarball 内のバイナリが `/usr/lib/ld-linux-x86-64.so.2` を参照しているか
- [ ] `buildInputs` で使用したライブラリの archnix パッケージが実装済みか
