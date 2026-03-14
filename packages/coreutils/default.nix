{ pkgs, mkArchPackage }:

let
  version = "9.6";

  # Stage 1: Build coreutils from upstream source (no nixpkgs library deps)
  built = pkgs.stdenv.mkDerivation {
    pname = "coreutils";
    inherit version;

    src = pkgs.fetchurl {
      url = "https://ftp.gnu.org/gnu/coreutils/coreutils-${version}.tar.xz";
      hash = "sha256-egEkMns5j9nrGmq95YM4mCFCLHRP+hBzSyT1V2ENMoM=";
    };

    nativeBuildInputs = with pkgs; [ perl ];
    # No nixpkgs library buildInputs - build with minimal features

    configureFlags = [
      "--prefix=/usr"
      "--libexecdir=/usr/lib"
      "--without-openssl"
      "--without-gmp"
      "--enable-no-install-program=groups,hostname,kill,uptime"
    ];

    dontFixup = true;
    enableParallelBuilding = true;

    installPhase = ''
      make install DESTDIR=$out
      # Flatten DESTDIR layout
      if [ -d "$out/usr" ]; then
        : # already correct
      elif [ -d "$out$out" ]; then
        mkdir -p $out-tmp
        cp -a $out$out/* $out-tmp/
        rm -rf $out/nix
        cp -a $out-tmp/* $out/
        rm -rf $out-tmp
      fi
    '';
  };

  tarball = mkArchPackage.mkTarball {
    inherit built version;
    pname = "coreutils";
    files = ''
      if [ -d "${built}/usr" ]; then
        cp -a ${built}/usr staging/usr
      else
        mkdir -p staging/usr/bin
        cp -a ${built}/bin/* staging/usr/bin/ 2>/dev/null || true
        if [ -d "${built}/share" ]; then
          mkdir -p staging/usr/share
          cp -a ${built}/share/* staging/usr/share/ 2>/dev/null || true
        fi
      fi
    '';
  };

in {
  inherit built tarball;
  arch = mkArchPackage.mkArch {
    inherit tarball version;
    pname = "coreutils";
    pkgrel = "1";
    pkgdesc = "The basic file, shell and text manipulation utilities of the GNU operating system";
    url = "https://www.gnu.org/software/coreutils/";
    license = [ "GPL-3.0-or-later" ];
    depends = [ "acl" "attr" "glibc" "gmp" "libcap" "openssl" ];
  };
}
