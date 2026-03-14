{ pkgs, mkArchPackage }:

let
  version = "20250306";

  # Stage 1: Create /etc/protocols and /etc/services from embedded data
  built = pkgs.runCommand "iana-etc-${version}" {} ''
    mkdir -p $out/etc
    cp ${./protocols} $out/etc/protocols
    cp ${./services} $out/etc/services
  '';

  tarball = mkArchPackage.mkTarball {
    inherit built version;
    pname = "iana-etc";
  };

in {
  inherit built tarball;
  arch = mkArchPackage.mkArch {
    inherit tarball version;
    pname = "iana-etc";
    pkgrel = "1";
    arch = "any";
    pkgdesc = "IANA protocol and port number assignments (/etc/protocols and /etc/services)";
    url = "https://www.iana.org/protocols";
    license = [ "custom:none" ];
  };
}
