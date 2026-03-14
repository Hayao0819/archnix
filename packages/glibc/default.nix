{ pkgs, mkArchPackage, linux-api-headers-built }:

let
  version = "2.41";

  # Stage 1: Build glibc from upstream source
  built = pkgs.stdenv.mkDerivation {
    pname = "glibc";
    inherit version;

    src = pkgs.fetchurl {
      url = "https://ftp.gnu.org/gnu/glibc/glibc-${version}.tar.xz";
      hash = "sha256-paJrIvVF1rfXs92CjhHkKPJPT6xDyTT7BxtqfQgo6QE=";
    };

    dontFixup = true;

    nativeBuildInputs = with pkgs; [ bison python3 perl texinfo ];
    # No nixpkgs packages in buildInputs - use our own linux-api-headers

    configureScript = "../configure";

    preConfigure = ''
      mkdir -p build
      cd build
    '';

    configureFlags = [
      "--prefix=/usr"
      "--libdir=/usr/lib"
      "--libexecdir=/usr/lib"
      "--with-headers=${linux-api-headers-built}/usr/include"
      "--enable-bind-now"
      "--enable-fortify-source"
      "--enable-kernel=4.4"
      "--enable-multi-arch"
      "--enable-stack-protector=strong"
      "--disable-nscd"
      "--disable-profile"
      "--disable-werror"
    ];

    hardeningDisable = [ "fortify" "stackprotector" ];
    env.NIX_CFLAGS_COMPILE = "-O2 -pipe";

    installPhase = ''
      make install DESTDIR=$out

      # Install config files
      install -Dm644 ../nscd/nscd.conf $out/etc/nscd.conf 2>/dev/null || true
      install -Dm644 ../posix/gai.conf $out/etc/gai.conf 2>/dev/null || true
      mkdir -p $out/etc/ld.so.conf.d
      mkdir -p $out/usr/lib/locale

      # glibc installs runtime .so files to lib64/ (slibdir).
      # Move them to usr/lib/ for Arch-style usr-merge.
      if [ -d "$out/lib64" ]; then
        mkdir -p $out/usr/lib
        for f in $out/lib64/*; do
          # Skip if it's a symlink (e.g., ld-linux -> /usr/lib/...)
          if [ -L "$f" ]; then
            continue
          fi
          mv "$f" $out/usr/lib/
        done
        rm -rf $out/lib64
      fi

      # Compat symlink: /lib64/ld-linux-x86-64.so.2 -> /usr/lib/...
      mkdir -p $out/lib64
      ln -sf /usr/lib/ld-linux-x86-64.so.2 $out/lib64/ld-linux-x86-64.so.2
    '';
  };

  tarball = mkArchPackage.mkTarball {
    inherit built version;
    pname = "glibc";
    files = ''
      if [ -d "${built}/usr" ]; then
        cp -a ${built}/usr staging/usr
      fi
      if [ -d "${built}/etc" ]; then
        cp -a ${built}/etc staging/etc
      fi
      # /lib64/ld-linux-x86-64.so.2 compat symlink
      mkdir -p staging/lib64
      ln -sf /usr/lib/ld-linux-x86-64.so.2 staging/lib64/ld-linux-x86-64.so.2
    '';
  };

in {
  inherit built tarball;
  arch = mkArchPackage.mkArch {
    inherit tarball version;
    pname = "glibc";
    pkgrel = "1";
    pkgdesc = "GNU C Library";
    url = "https://www.gnu.org/software/libc";
    license = [ "GPL-2.0-or-later" "LGPL-2.1-or-later" ];
    depends = [ "linux-api-headers>=4.10" "tzdata" "filesystem" ];
  };
}
