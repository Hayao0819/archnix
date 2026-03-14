"""Map Arch Linux package names to nixpkgs attribute names."""

import json
from pathlib import Path

# Static mapping of common Arch package names to nixpkgs attributes
ARCH_TO_NIX = {
    # Core libraries
    "glibc": "glibc",
    "gcc-libs": "gcc.cc.lib",
    "gcc": "gcc",
    "binutils": "binutils",

    # Compression
    "bzip2": "bzip2",
    "gzip": "gzip",
    "xz": "xz",
    "zlib": "zlib",
    "zstd": "zstd",
    "lz4": "lz4",
    "lzo": "lzo",

    # Core utilities
    "coreutils": "coreutils",
    "findutils": "findutils",
    "grep": "gnugrep",
    "sed": "gnused",
    "gawk": "gawk",
    "tar": "gnutar",
    "file": "file",
    "which": "which",
    "diffutils": "diffutils",
    "patch": "patch",
    "less": "less",

    # Shell
    "bash": "bash",
    "dash": "dash",

    # Build tools
    "make": "gnumake",
    "cmake": "cmake",
    "meson": "meson",
    "ninja": "ninja",
    "autoconf": "autoconf",
    "automake": "automake",
    "libtool": "libtool",
    "m4": "m4",
    "bison": "bison",
    "flex": "flex",
    "pkgconf": "pkg-config",
    "pkg-config": "pkg-config",

    # Text processing
    "groff": "groff",
    "texinfo": "texinfo",

    # Crypto / SSL
    "openssl": "openssl",
    "ca-certificates": "cacert",
    "gnupg": "gnupg",

    # Networking
    "curl": "curl",
    "wget": "wget",
    "iproute2": "iproute2",
    "iputils": "iputils",
    "net-tools": "nettools",

    # Libraries
    "ncurses": "ncurses",
    "readline": "readline",
    "gmp": "gmp",
    "mpfr": "mpfr",
    "libmpc": "libmpc",
    "acl": "acl",
    "attr": "attr",
    "libcap": "libcap",
    "pcre": "pcre",
    "pcre2": "pcre2",
    "expat": "expat",
    "libffi": "libffi",
    "libxml2": "libxml2",
    "sqlite": "sqlite",
    "icu": "icu",
    "libidn2": "libidn2",
    "libunistring": "libunistring",
    "libpsl": "libpsl",
    "libtasn1": "libtasn1",
    "p11-kit": "p11-kit",
    "gnutls": "gnutls",
    "nettle": "nettle",
    "libarchive": "libarchive",
    "json-c": "json_c",
    "e2fsprogs": "e2fsprogs",
    "keyutils": "keyutils",
    "krb5": "krb5",
    "libssh2": "libssh2",
    "libedit": "libedit",
    "libevent": "libevent",
    "libnghttp2": "nghttp2",
    "libisl": "isl",

    # Python
    "python": "python3",
    "python2": "python2",

    # Perl
    "perl": "perl",

    # System
    "systemd": "systemd",
    "systemd-libs": "systemd.lib",
    "dbus": "dbus",
    "util-linux": "util-linux",
    "util-linux-libs": "util-linux.lib",
    "shadow": "shadow",
    "pam": "pam",
    "procps-ng": "procps",
    "psmisc": "psmisc",
    "pciutils": "pciutils",
    "usbutils": "usbutils",
    "hwdata": "hwdata",
    "kmod": "kmod",

    # Misc
    "gettext": "gettext",
    "glib2": "glib",
    "fakeroot": "fakeroot",
    "sudo": "sudo",
    "git": "git",
    "debugedit": "debugedit",
    "gdb": "gdb",

    # Linux
    "linux-api-headers": "linuxHeaders",
    "linux-headers": "linuxHeaders",
}


def resolve_dep(arch_name: str) -> str:
    """Resolve an Arch Linux package name to a nixpkgs attribute name.

    Args:
        arch_name: The Arch Linux package name.

    Returns:
        The nixpkgs attribute name, or the original name if no mapping found.
    """
    # Strip version constraints (e.g., "glibc>=2.27" -> "glibc")
    clean_name = arch_name.split(">=")[0].split("<=")[0].split("=")[0].split(">")[0].split("<")[0]

    if clean_name in ARCH_TO_NIX:
        return ARCH_TO_NIX[clean_name]

    # Heuristic: lib* packages often map directly
    if clean_name.startswith("lib"):
        return clean_name

    return clean_name


def resolve_deps(arch_names: list[str]) -> list[str]:
    """Resolve a list of Arch package names to nixpkgs attributes.

    Args:
        arch_names: List of Arch Linux package names.

    Returns:
        List of nixpkgs attribute names (deduplicated).
    """
    seen = set()
    result = []
    for name in arch_names:
        nix_name = resolve_dep(name)
        if nix_name not in seen:
            seen.add(nix_name)
            result.append(nix_name)
    return result


def load_custom_mappings(path: str) -> None:
    """Load additional mappings from a JSON file.

    Args:
        path: Path to a JSON file with arch_name -> nix_attr mappings.
    """
    with open(path) as f:
        custom = json.load(f)
    ARCH_TO_NIX.update(custom)
