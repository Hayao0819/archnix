{ pkgs, mkArchPackage }:

let
  version = "6.13";

  # Stage 1: Build kernel headers from source
  built = pkgs.stdenv.mkDerivation {
    pname = "linux-api-headers";
    inherit version;

    src = pkgs.fetchurl {
      url = "https://www.kernel.org/pub/linux/kernel/v6.x/linux-${version}.tar.xz";
      hash = "sha256-553Mbrhmlca6v7B8KGGRK2NdUHXGzRzQVn0eoVX4DW4=";
    };

    nativeBuildInputs = with pkgs; [ rsync perl ];

    dontConfigure = true;
    dontFixup = true;

    buildPhase = ''
      make mrproper
    '';

    installPhase = ''
      make INSTALL_HDR_PATH=$out/usr headers_install

      # Remove unnecessary files
      find $out -name '..install.cmd' -delete
      find $out -name '.install' -delete
    '';
  };

  tarball = mkArchPackage.mkTarball {
    inherit built version;
    pname = "linux-api-headers";
  };

in {
  inherit built tarball;
  arch = mkArchPackage.mkArch {
    inherit tarball version;
    pname = "linux-api-headers";
    pkgrel = "1";
    pkgdesc = "Kernel headers sanitized for use in userspace";
    url = "https://www.kernel.org";
    license = [ "GPL-2.0-only" ];
  };
}
