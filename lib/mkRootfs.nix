# Assemble a unified rootfs from Stage 2 tarballs.
# Extracts all FHS-patched tarballs into a single merged directory tree.
{ pkgs }:

{ tarballs, name ? "archnix-rootfs" }:

pkgs.runCommand name {
  nativeBuildInputs = with pkgs; [ zstd gnutar ];
} ''
  mkdir -p $out

  # Pre-create directories that might get restrictive permissions from tarballs
  mkdir -p $out/{dev,proc,sys,run,tmp}
  mkdir -p $out/var/{cache/pacman/pkg,lib/pacman,log,tmp}
  mkdir -p $out/etc/pacman.d

  ${builtins.concatStringsSep "\n" (map (tb:
    ''
      echo "Extracting: ${tb.name}"
      for f in ${tb}/*.tar.zst; do
        tar -xf "$f" --no-overwrite-dir -C $out 2>/dev/null || true
      done
    ''
  ) tarballs)}

  # Fix permissions that may have been set by filesystem package
  chmod 1777 $out/tmp 2>/dev/null || true
  chmod 1777 $out/var/tmp 2>/dev/null || true
  chmod 0755 $out/var 2>/dev/null || true

  # Ensure usr-merge symlinks
  for d in bin sbin lib lib64; do
    if [ ! -e "$out/$d" ] && [ -d "$out/usr/$d" ]; then
      ln -sf "usr/$d" "$out/$d"
    fi
  done
''
