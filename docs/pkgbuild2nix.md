# pkgbuild2nix

## 概要

任意の Arch Linux PKGBUILD を読み取り、Tony Finn 方式の 3ステージパイプライン
（`default.nix` + 簡略 `PKGBUILD`）を自動生成する Python CLI ツール。

## 使い方

```bash
# ローカル PKGBUILD から変換
python -m pkgbuild2nix /path/to/PKGBUILD -o packages/mypackage/

# Arch 公式リポジトリから取得して変換
python -m pkgbuild2nix --from-repo core/glibc -o packages/glibc/

# AUR から取得して変換
python -m pkgbuild2nix --from-aur yay -o packages/yay/

# ドライラン（stdout に出力、ファイル書き込みなし）
python -m pkgbuild2nix /path/to/PKGBUILD --dry-run
```

## CLI オプション

| オプション | 説明 |
|------------|------|
| `PKGBUILD` | パスを指定（位置引数） |
| `-o`, `--output DIR` | 出力ディレクトリ（デフォルト: `packages/<pkgname>/`） |
| `--from-repo [REPO/]PKGNAME` | Arch 公式リポからフェッチ |
| `--from-aur PKGNAME` | AUR からフェッチ |
| `--dry-run` | 生成内容を stdout に表示 |

## モジュール構成

```
tools/pkgbuild2nix/pkgbuild2nix/
├── __init__.py       # バージョン定義
├── __main__.py       # CLI エントリーポイント
├── parser.py         # PKGBUILD パーサー
├── depmap.py         # Arch→nixpkgs 依存マッピング
├── sources.py        # ソース URL → Nix fetcher 変換
└── generator.py      # flake.nix / PKGBUILD テンプレート生成
```

### parser.py

bash を subprocess で呼び出し、PKGBUILD を `source` して変数を動的に抽出する。

抽出する情報:
- スカラ変数: `pkgname`, `pkgver`, `pkgrel`, `pkgdesc`, `url`, `epoch`
- 配列変数: `arch`, `license`, `depends`, `makedepends`, `source`, `sha256sums` 等
- 関数ボディ: `build()`, `package()`, `prepare()` — `declare -f` で取得

```python
meta = parse_pkgbuild("/path/to/PKGBUILD")
# meta["pkgname"] = "coreutils"
# meta["depends"] = ["glibc", "acl", "attr"]
# meta["build_body"] = "cd build\n../configure ..."
```

### depmap.py

Arch パッケージ名から nixpkgs 属性名へのマッピング。
90 以上の手動マッピングとヒューリスティックを提供する。

```python
resolve_dep("gcc-libs")   # → "gcc.cc.lib"
resolve_dep("python")     # → "python3"
resolve_dep("pkg-config") # → "pkg-config"
resolve_dep("zlib")       # → "zlib"
```

バージョン制約（`glibc>=2.27`）は自動的に除去される。
JSON ファイルからの追加マッピング読み込みにも対応。

### sources.py

PKGBUILD の `source=()` URL を Nix の fetcher 式に変換する。

| 入力 URL パターン | 出力 Nix 式 |
|-------------------|-------------|
| `https://.../*.tar.{gz,xz,...}` | `pkgs.fetchurl { ... }` |
| `https://github.com/owner/repo/archive/...` | `pkgs.fetchFromGitHub { ... }` |
| `git+https://...#commit=abc` | `builtins.fetchGit { rev = "abc"; ... }` |
| `git+https://...#tag=v1.0` | `builtins.fetchGit { ref = "refs/tags/v1.0"; ... }` |

### generator.py

パース結果から 3ステージパイプラインの `flake.nix` テンプレートと
簡略化された `PKGBUILD` を生成する。

`build()` 関数のボディから `--enable-*`, `--disable-*`, `--with-*` 等の
configure フラグを自動抽出する。

## 制限事項

- PKGBUILD は bash スクリプトであるため、完全な静的解析は不可能
  → bash で `source` して動的に変数を抽出
- split packages（`pkgname` が配列）は未対応
- 複雑な `prepare()` / `build()` ロジックは手動調整が必要な場合あり
- 全ての Arch 依存が nixpkgs に存在するとは限らない
  → 未解決の依存は警告を出力
