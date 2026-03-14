{ pkgs, mkArchPackage }:

let
  version = "8.3";
  patchlevel = "003";
  fullVersion = "${version}.${patchlevel}";

  patches = map ({ num, hash }: pkgs.fetchurl {
    url = "https://ftp.gnu.org/gnu/readline/readline-${version}-patches/readline${builtins.replaceStrings ["."] [""] version}-${num}";
    inherit hash;
  }) [
    { num = "001"; hash = "sha256-IfCgMQbb5pczfNJccOsO26or221ZW0X4MoXN01ushN4="; }
    { num = "002"; hash = "sha256-4nNkOWup9t6/fLqvGmaeKyhUJBrgf37KdMqKi6DJdHI="; }
    { num = "003"; hash = "sha256-ct7hNgHOOPZ0brFSOZmafFb44f9eseyBU6HyE+Ss2yk="; }
  ];

  # Stage 1: Build readline from upstream source
  built = pkgs.stdenv.mkDerivation {
    pname = "readline";
    version = fullVersion;

    src = pkgs.fetchurl {
      url = "https://ftp.gnu.org/gnu/readline/readline-${version}.tar.gz";
      hash = "sha256-/lODIERngozUle6NHTwDen66E4nCK8agQfYnl2+QYcw=";
    };

    buildInputs = with pkgs; [ ncurses ];

    dontFixup = true;
    enableParallelBuilding = true;

    postPatch = ''
      ${builtins.concatStringsSep "\n" (map (p: "patch -Np0 -i ${p}") patches)}
      # remove RPATH from shared objects
      sed -i 's|-Wl,-rpath,$(libdir) ||g' support/shobj-conf
    '';

    configureFlags = [ "--prefix=/usr" ];

    buildFlags = [ "SHLIB_LIBS=-lncurses" ];

    installPhase = ''
      make install DESTDIR=$out

      # inputrc
      install -Dm644 ${./inputrc} $out/etc/inputrc
    '';
  };

  tarball = mkArchPackage.mkTarball {
    inherit built;
    pname = "readline";
    version = fullVersion;
    files = ''
      if [ -d "${built}/usr" ]; then
        cp -a ${built}/usr staging/usr
      fi
      if [ -d "${built}/etc" ]; then
        cp -a ${built}/etc staging/etc
      fi
    '';
  };

in {
  inherit built tarball;
  arch = mkArchPackage.mkArch {
    inherit tarball;
    pname = "readline";
    version = fullVersion;
    pkgrel = "1";
    pkgdesc = "GNU readline library";
    url = "https://tiswww.case.edu/php/chet/readline/rltop.html";
    license = [ "GPL-3.0-or-later" ];
    depends = [ "glibc" "ncurses" ];
    provides = [ "libhistory.so" "libreadline.so" ];
    backup = [ "etc/inputrc" ];
  };
}
