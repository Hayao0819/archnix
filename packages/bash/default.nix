{ pkgs, mkArchPackage }:

let
  version = "5.3";
  patchlevel = "009";
  fullVersion = "${version}.${patchlevel}";

  patches = map ({ num, hash }: pkgs.fetchurl {
    url = "https://ftp.gnu.org/gnu/bash/bash-${version}-patches/bash${builtins.replaceStrings ["."] [""] version}-${num}";
    inherit hash;
  }) [
    { num = "001"; hash = "sha256-H2CENDZK+GubRciw6j+zsWX7gw0naX5s38esF97jKH8="; }
    { num = "002"; hash = "sha256-44VUigATB2XseTilb73KUkR6tB+ryVol8ZreUn4oIAE="; }
    { num = "003"; hash = "sha256-8kXZx9w/WiDYS1PSSTNHR5QJNvCdyX4dy4n8OrN9YO0="; }
    { num = "004"; hash = "sha256-lZHSRQRVKfMvCBL5QYC52c6QI/WnZcA5uFLl38mXR9A="; }
    { num = "005"; hash = "sha256-zKHvUtu/QzvJjjMmm2SyyBQCjv4lOL4eLJo3fakLyZ0="; }
    { num = "006"; hash = "sha256-KRGa3e/tjv+Rrjf9UYIsMXgO4w1KKDdulgAnBsmV/xA="; }
    { num = "007"; hash = "sha256-wJdrv/+hRTx8/dYgWPIGoxhWj/LWkPXU+gSHk/o+spk="; }
    { num = "008"; hash = "sha256-CXzXI8v7iQdnSsMiFAY6P9hSgmV+xbTlRNLA9xllP7Q="; }
    { num = "009"; hash = "sha256-7uMP54pLDLL+IOAQ4AMIiZz8YT4HdOuzyFV6FVLyT4w="; }
  ];

  # Stage 1: Build bash from upstream source
  built = pkgs.stdenv.mkDerivation {
    pname = "bash";
    version = fullVersion;

    src = pkgs.fetchurl {
      url = "https://ftp.gnu.org/gnu/bash/bash-${version}.tar.gz";
      hash = "sha256-DVzYaWX4aaJs9k9Lcb57lvkKO6iz104n6OnZ1VUPMbo=";
    };

    nativeBuildInputs = with pkgs; [ bison ];
    buildInputs = with pkgs; [ readline ncurses ];

    dontFixup = true;
    enableParallelBuilding = true;

    postPatch = builtins.concatStringsSep "\n" (map (p: "patch -Np0 -i ${p}") patches);

    configureFlags = [
      "--prefix=/usr"
      "--with-curses"
      "--enable-readline"
      "--without-bash-malloc"
      "--with-installed-readline"
    ];

    env.NIX_CFLAGS_COMPILE = builtins.concatStringsSep " " [
      ''-DDEFAULT_PATH_VALUE="/usr/local/sbin:/usr/local/bin:/usr/bin"''
      ''-DSTANDARD_UTILS_PATH="/usr/bin"''
      ''-DSYS_BASHRC="/etc/bash.bashrc"''
      ''-DSYS_BASH_LOGOUT="/etc/bash.bash_logout"''
      "-DNON_INTERACTIVE_LOGIN_SHELLS"
      "-std=gnu17"
    ];

    installPhase = ''
      make install DESTDIR=$out

      # sh and rbash symlinks
      ln -s bash $out/usr/bin/sh
      ln -s bash $out/usr/bin/rbash

      # System-wide configuration files
      install -Dm644 ${./system.bashrc} $out/etc/bash.bashrc
      install -Dm644 ${./system.bash_logout} $out/etc/bash.bash_logout

      # User configuration file skeletons
      install -dm755 $out/etc/skel
      install -m644 ${./dot.bashrc} $out/etc/skel/.bashrc
      install -m644 ${./dot.bash_profile} $out/etc/skel/.bash_profile
      install -m644 ${./dot.bash_logout} $out/etc/skel/.bash_logout
    '';
  };

  tarball = mkArchPackage.mkTarball {
    inherit built;
    pname = "bash";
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
    pname = "bash";
    version = fullVersion;
    pkgrel = "1";
    pkgdesc = "The GNU Bourne Again shell";
    url = "https://www.gnu.org/software/bash/bash.html";
    license = [ "GPL-3.0-or-later" ];
    depends = [ "readline" "glibc" "ncurses" ];
    provides = [ "sh" ];
    backup = [
      "etc/bash.bashrc"
      "etc/bash.bash_logout"
      "etc/skel/.bashrc"
      "etc/skel/.bash_profile"
      "etc/skel/.bash_logout"
    ];
  };
}
