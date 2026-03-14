# Assemble a unified rootfs from Stage 2 tarballs.
# Extracts all FHS-patched tarballs into a single merged directory tree.
{ pkgs }:

{ tarballs, name ? "archnix-rootfs" }:

pkgs.runCommand name {
  nativeBuildInputs = with pkgs; [ zstd gnutar ];
} ''
  mkdir -p $out

  # Pre-create pacman-specific directories (not provided by any package)
  # Must be created before extraction so parent dirs are writable
  mkdir -p $out/var/cache/pacman/pkg
  mkdir -p $out/var/lib/pacman
  mkdir -p $out/etc/pacman.d

  ${builtins.concatStringsSep "\n" (map (tb:
    ''
      echo "Extracting: ${tb.name}"
      for f in ${tb}/*.tar.zst; do
        tar -xf "$f" --no-overwrite-dir -C $out 2>/dev/null || true
      done
    ''
  ) tarballs)}
''
