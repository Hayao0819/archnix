{ pkgs, mkArchPackage }:

let
  version = "6.6";

  # Stage 1: Build ncurses from upstream source
  built = pkgs.stdenv.mkDerivation {
    pname = "ncurses";
    inherit version;

    src = pkgs.fetchurl {
      url = "https://invisible-mirror.net/archives/ncurses/ncurses-${version}.tar.gz";
      hash = "sha256-NVtMu+2ICwOBoExGYXt2VuNiWF1S6c+Epn4gCbdJ/xE=";
    };

    dontFixup = true;
    enableParallelBuilding = true;

    configureFlags = [
      "--prefix=/usr"
      "--disable-root-access"
      "--disable-root-environ"
      "--disable-setuid-environ"
      "--enable-widec"
      "--enable-pc-files"
      "--mandir=/usr/share/man"
      "--with-cxx-binding"
      "--with-cxx-shared"
      "--with-manpage-format=normal"
      "--with-pkg-config-libdir=/usr/lib/pkgconfig"
      "--with-shared"
      "--with-versioned-syms"
      "--with-xterm-kbs=del"
      "--without-ada"
    ];

    env.NIX_CFLAGS_COMPILE = "-std=gnu17";

    installPhase = ''
      make install DESTDIR=$out

      # Compatibility symlinks for non-wide-character ncurses
      for lib in ncurses ncurses++ form panel menu; do
        printf "INPUT(-l%sw)\n" "$lib" > "$out/usr/lib/lib$lib.so"
        ln -sv ''${lib}w.pc "$out/usr/lib/pkgconfig/$lib.pc"
      done

      # some packages look for -lcurses during build
      printf 'INPUT(-lncursesw)\n' > "$out/usr/lib/libcursesw.so"
      ln -sv libncurses.so "$out/usr/lib/libcurses.so"

      # tic/tinfo compatibility
      for lib in tic tinfo; do
        printf "INPUT(libncursesw.so.%s)\n" "${builtins.substring 0 1 version}" > "$out/usr/lib/lib$lib.so"
        ln -sv libncursesw.so.${builtins.substring 0 1 version} "$out/usr/lib/lib$lib.so.${builtins.substring 0 1 version}"
        ln -sv ncursesw.pc "$out/usr/lib/pkgconfig/$lib.pc"
      done
    '';
  };

  tarball = mkArchPackage.mkTarball {
    inherit built version;
    pname = "ncurses";
    files = ''
      if [ -d "${built}/usr" ]; then
        cp -a ${built}/usr staging/usr
      fi
    '';
  };

in {
  inherit built tarball;
  arch = mkArchPackage.mkArch {
    inherit tarball version;
    pname = "ncurses";
    pkgrel = "1";
    pkgdesc = "System V Release 4.0 curses emulation library";
    url = "https://invisible-island.net/ncurses/ncurses.html";
    license = [ "MIT-open-group" ];
    depends = [ "glibc" "gcc-libs" ];
    provides = [
      "libncursesw.so"
      "libncurses++w.so"
      "libformw.so"
      "libmenuw.so"
      "libpanelw.so"
    ];
  };
}
