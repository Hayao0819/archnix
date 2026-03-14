{ pkgs, mkArchPackage }:

let
  version = "2025.10.12";

  # Stage 1: Create FHS directory skeleton
  built = pkgs.runCommand "filesystem-${version}" {} ''
    mkdir -p $out

    # Core FHS directories
    for d in boot dev etc home mnt opt proc root run srv sys tmp usr var; do
      mkdir -p $out/$d
    done

    # /usr hierarchy
    mkdir -p $out/usr/{bin,include,lib,share,src}
    mkdir -p $out/usr/share/{man,doc,info,locale,misc}
    mkdir -p $out/usr/lib/modules

    # /var hierarchy
    mkdir -p $out/var/{cache,lib,local,log,opt,spool,tmp}
    mkdir -p $out/var/lib/misc

    # Compatibility symlinks (usr-merge)
    ln -s usr/bin $out/bin
    ln -s usr/bin $out/sbin
    ln -s usr/lib $out/lib
    ln -s usr/lib $out/lib64
    ln -s bin $out/usr/sbin
    ln -s ../lib $out/usr/lib64

    # /var/lock -> /run/lock, /var/run -> /run
    ln -s ../run/lock $out/var/lock
    ln -s ../run $out/var/run

    # Basic /etc files
    cat > $out/etc/fstab <<'EOF'
    # Static information about the filesystems.
    # See fstab(5) for details.

    # <file system> <dir> <type> <options> <dump> <pass>
    EOF

    cat > $out/etc/hosts <<'EOF'
    # Static table lookup for hostnames.
    # See hosts(5) for details.

    127.0.0.1  localhost
    ::1        localhost
    EOF

    cat > $out/etc/passwd <<'EOF'
    root:x:0:0::/root:/bin/bash
    nobody:x:65534:65534:Nobody:/:/usr/bin/nologin
    EOF

    cat > $out/etc/group <<'EOF'
    root:x:0:root
    sys:x:3:bin
    mem:x:8:
    ftp:x:11:
    mail:x:12:
    log:x:19:
    smmsp:x:25:
    proc:x:26:
    games:x:50:
    lock:x:54:
    network:x:90:
    floppy:x:94:
    scanner:x:96:
    power:x:98:
    adm:x:999:
    wheel:x:998:
    utmp:x:997:
    audio:x:996:
    disk:x:995:
    input:x:994:
    kmem:x:993:
    kvm:x:992:
    lp:x:991:
    optical:x:990:
    render:x:989:
    sgx:x:988:
    storage:x:987:
    tty:x:5:
    uucp:x:986:
    video:x:985:
    users:x:984:
    systemd-journal:x:983:
    rfkill:x:982:
    nobody:x:65534:
    EOF

    cat > $out/etc/shadow <<'EOF'
    root:::::::
    nobody:!!:::::::
    EOF

    cat > $out/etc/gshadow <<'EOF'
    root:::root
    nobody:!!::
    EOF

    cat > $out/etc/shells <<'EOF'
    /bin/sh
    /bin/bash
    /usr/bin/sh
    /usr/bin/bash
    EOF

    cat > $out/etc/host.conf <<'EOF'
    multi on
    EOF

    cat > $out/etc/securetty <<'EOF'
    console
    tty1
    tty2
    tty3
    tty4
    tty5
    tty6
    EOF

    cat > $out/etc/resolv.conf <<'EOF'
    # Resolver configuration file.
    # See resolv.conf(5) for details.
    EOF

    echo "Arch Linux" > $out/etc/arch-release

    cat > $out/etc/os-release <<'EOF'
    NAME="ArchNix Linux"
    PRETTY_NAME="ArchNix Linux"
    ID=arch
    BUILD_ID=rolling
    ANSI_COLOR="38;2;23;147;209"
    HOME_URL="https://archlinux.org/"
    DOCUMENTATION_URL="https://wiki.archlinux.org/"
    SUPPORT_URL="https://bbs.archlinux.org/"
    BUG_REPORT_URL="https://gitlab.archlinux.org/groups/archlinux/-/issues"
    PRIVACY_POLICY_URL="https://terms.archlinux.org/docs/privacy-policy/"
    LOGO=archlinux-logo
    EOF

    cat > $out/etc/nsswitch.conf <<'EOF'
    # Name Service Switch configuration file.
    # See nsswitch.conf(5) for details.

    passwd: files systemd
    group: files [SUCCESS=merge] systemd
    shadow: files systemd
    gshadow: files systemd

    publickey: files

    hosts: mymachines resolve [!UNAVAIL=return] files myhostname dns
    networks: files

    protocols: files
    services: files
    ethers: files
    rpc: files

    netgroup: files
    EOF

    cat > $out/etc/ld.so.conf <<'EOF'
    # ld.so.conf
    include /etc/ld.so.conf.d/*.conf
    EOF
    mkdir -p $out/etc/ld.so.conf.d

    cat > $out/etc/profile <<'PROFILE'
    # /etc/profile

    # Append "$1" to $PATH when not already in.
    append_path () {
        case ":$PATH:" in
            *:"$1":*)
                ;;
            *)
                PATH="''${PATH:+$PATH:}$1"
        esac
    }

    # Append our default paths
    append_path '/usr/local/sbin'
    append_path '/usr/local/bin'
    append_path '/usr/bin'

    unset -f append_path

    export PATH

    # Load profiles from /etc/profile.d
    if test -d /etc/profile.d/; then
      for profile in /etc/profile.d/*.sh; do
        test -r "$profile" && . "$profile"
      done
      unset profile
    fi
    PROFILE

    mkdir -p $out/etc/profile.d

    cat > $out/etc/crypttab <<'EOF'
    # Encrypted volumes configuration file.
    # See crypttab(5) for details.
    EOF

    # Set permissions info via a script (actual perms set in package)
    chmod 0750 $out/root
    chmod 1777 $out/tmp
    chmod 1777 $out/var/tmp
  '';

  tarball = mkArchPackage.mkTarball {
    inherit built version;
    pname = "filesystem";
    files = ''
      cp -a ${built}/* staging/
    '';
  };

in {
  inherit built tarball;
  arch = mkArchPackage.mkArch {
    inherit tarball version;
    pname = "filesystem";
    pkgrel = "1";
    arch = "any";
    pkgdesc = "Base ArchNix Linux files";
    url = "https://archlinux.org";
    license = [ "GPL-3.0-or-later" ];
    depends = [ "iana-etc" ];
  };
}
