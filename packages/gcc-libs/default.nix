{ pkgs, mkArchPackage }:

let
  version = "14.2.0";

  gmpSrc = pkgs.fetchurl {
    url = "https://ftp.gnu.org/gnu/gmp/gmp-6.3.0.tar.xz";
    hash = "sha256-o8K4AgG4nmhhb0rTC8Zq7kknw85Q4zkpyoGdXENTiJg=";
  };
  mpfrSrc = pkgs.fetchurl {
    url = "https://ftp.gnu.org/gnu/mpfr/mpfr-4.2.1.tar.xz";
    hash = "sha256-J3gHNTpnJpeJlpRa8T5Sgp46vXqaW3+yeTiU4Y8fy7I=";
  };
  mpcSrc = pkgs.fetchurl {
    url = "https://ftp.gnu.org/gnu/mpc/mpc-1.3.1.tar.gz";
    hash = "sha256-q2QkkvXPiCt0qgy3MM1BCoHtzb7IlRg86TDnBsHHWbg=";
  };

  glibcDev = pkgs.stdenv.cc.libc.dev;
  glibcLib = pkgs.stdenv.cc.libc;

  # Stage 1: Build GCC from source, extract runtime libraries only
  built = pkgs.stdenv.mkDerivation {
    pname = "gcc-libs";
    inherit version;

    src = pkgs.fetchurl {
      url = "https://ftp.gnu.org/gnu/gcc/gcc-${version}/gcc-${version}.tar.xz";
      hash = "sha256-p7Obxpy/niWCbFpgqyZHcAH3wI2FzsBLwOKcq+1vPMk=";
    };

    nativeBuildInputs = with pkgs; [ texinfo perl ];

    dontFixup = true;
    dontConfigure = true;
    hardeningDisable = [ "format" ];

    postUnpack = ''
      cd gcc-${version}
      tar -xf ${gmpSrc} && mv gmp-* gmp
      tar -xf ${mpfrSrc} && mv mpfr-* mpfr
      tar -xf ${mpcSrc} && mv mpc-* mpc
      cd ..
    '';

    buildPhase = ''
      runHook preBuild

      # Create a sysroot that xgcc can find headers in
      sysroot=$TMPDIR/sysroot
      mkdir -p $sysroot/usr/include $sysroot/usr/lib
      cp -a ${glibcDev}/include/* $sysroot/usr/include/
      cp -a ${glibcLib}/lib/* $sysroot/usr/lib/ 2>/dev/null || true

      mkdir -p build && cd build

      ../configure \
        --prefix=/usr \
        --libdir=/usr/lib \
        --enable-languages=c,c++ \
        --enable-shared \
        --enable-threads=posix \
        --enable-__cxa_atexit \
        --enable-clocale=gnu \
        --enable-gnu-unique-object \
        --enable-linker-build-id \
        --enable-plugin \
        --enable-default-pie \
        --enable-default-ssp \
        --disable-multilib \
        --disable-bootstrap \
        --disable-libsanitizer \
        --disable-libssp \
        --disable-werror \
        --disable-fixincludes \
        --with-sysroot=$sysroot

      make -j$NIX_BUILD_CORES

      runHook postBuild
    '';

    installPhase = ''
      make install DESTDIR=$TMPDIR/install

      # Extract only runtime libraries
      mkdir -p $out/usr/lib
      find $TMPDIR/install -name 'libgcc_s.so*' -exec cp -a {} $out/usr/lib/ \;
      find $TMPDIR/install -name 'libstdc++.so*' -exec cp -a {} $out/usr/lib/ \;
      find $TMPDIR/install -name 'libgomp.so*' -exec cp -a {} $out/usr/lib/ \;
      find $TMPDIR/install -name 'libatomic.so*' -exec cp -a {} $out/usr/lib/ \;
      find $TMPDIR/install -name 'libitm.so*' -exec cp -a {} $out/usr/lib/ \;
      find $TMPDIR/install -name 'libquadmath.so*' -exec cp -a {} $out/usr/lib/ \;
    '';
  };

  tarball = mkArchPackage.mkTarball {
    inherit built version;
    pname = "gcc-libs";
  };

in {
  inherit built tarball;
  arch = mkArchPackage.mkArch {
    inherit tarball version;
    pname = "gcc-libs";
    pkgrel = "1";
    pkgdesc = "Runtime libraries shipped by GCC";
    url = "https://gcc.gnu.org";
    license = [ "GPL-3.0-or-later" "GFDL-1.3-or-later" "custom" ];
    depends = [ "glibc>=2.27" ];
    provides = [ "libatomic.so" "libgcc_s.so" "libgomp.so" "libitm.so" "libquadmath.so" "libstdc++.so" ];
  };
}
