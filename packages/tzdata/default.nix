{ pkgs, mkArchPackage }:

let
  version = "2025a";

  # Stage 1: Build timezone data
  built = pkgs.stdenv.mkDerivation {
    pname = "tzdata";
    inherit version;

    srcs = [
      (pkgs.fetchurl {
        url = "https://www.iana.org/time-zones/repository/releases/tzcode${version}.tar.gz";
        hash = "sha256-EZZ51Z92SB614D09KkfXhw1ZLzmZVJrxidvTHy6/UGE=";
      })
      (pkgs.fetchurl {
        url = "https://www.iana.org/time-zones/repository/releases/tzdata${version}.tar.gz";
        hash = "sha256-TV/Lxyx8RQ6/4LZZvQ8cAvv1L9f1F6nqE/5xwh618NA=";
      })
    ];

    sourceRoot = ".";
    dontFixup = true;

    buildPhase = ''
      make CFLAGS="$CFLAGS -DHAVE_GETTEXT=0"
    '';

    installPhase = ''
      mkdir -p $out/usr/share/zoneinfo/{posix,right}
      mkdir -p $out/usr/bin
      mkdir -p $out/usr/lib
      mkdir -p $out/usr/share/man/man{3,5,8}

      # Install POSIX zone info (default)
      ./zic -b fat -d $out/usr/share/zoneinfo tzdata.zi
      ./zic -b fat -d $out/usr/share/zoneinfo/posix tzdata.zi

      # Install right/ (leap-second aware)
      ./zic -b fat -d $out/usr/share/zoneinfo/right -L leapseconds tzdata.zi

      # Set posixrules
      ./zic -b fat -d $out/usr/share/zoneinfo -p America/New_York

      # Install supplementary data files
      install -m 644 iso3166.tab zone1970.tab zone.tab zonenow.tab leapseconds tzdata.zi $out/usr/share/zoneinfo/
      install -m 644 leap-seconds.list $out/usr/share/zoneinfo/

      # Install binaries
      install -m 755 zdump tzselect $out/usr/bin/

      # Install man pages
      install -m 644 newctime.3 newtzset.3 $out/usr/share/man/man3/
      install -m 644 tzfile.5 $out/usr/share/man/man5/
      install -m 644 tzselect.8 zdump.8 zic.8 $out/usr/share/man/man8/

      # Default timezone symlink
      mkdir -p $out/etc
      ln -s /usr/share/zoneinfo/UTC $out/etc/localtime
    '';
  };

  tarball = mkArchPackage.mkTarball {
    inherit built version;
    pname = "tzdata";
  };

in {
  inherit built tarball;
  arch = mkArchPackage.mkArch {
    inherit tarball version;
    pname = "tzdata";
    pkgrel = "1";
    pkgdesc = "Sources for time zone and daylight saving time data";
    url = "https://www.iana.org/time-zones";
    license = [ "custom: public domain" ];
  };
}
