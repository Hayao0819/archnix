"""Generate Nix flake files from parsed PKGBUILD metadata."""

from .depmap import resolve_dep, resolve_deps
from .sources import convert_source, convert_sources


FLAKE_TEMPLATE = '''\
{{
  description = "{description}";

  inputs = {{
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  }};

  outputs = {{ self, nixpkgs }}:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${{system}};
      mkArchPackage = import ../../lib/mkArchPackage.nix {{ inherit pkgs; }};
    in
    {{
      packages.${{system}} = rec {{
        # Stage 1: Build from source
        built = pkgs.stdenv.mkDerivation {{
          pname = "{pname}";
          version = "{version}";

          src = {src_expr};

          nativeBuildInputs = with pkgs; [ {make_deps} ];
          buildInputs = with pkgs; [ {build_inputs} ];

          configureFlags = [
            "--prefix=/usr"
{configure_flags}
          ];

          dontFixup = true;

          installPhase = ''
            make install DESTDIR=$out
          '';
        }};

        # Stage 2: Create FHS-patched tarball
        tarball = mkArchPackage.mkTarball {{
          inherit built;
          pname = "{pname}";
          version = "{version}";
          files = \'\'
            if [ -d "${{built}}/usr" ]; then
              cp -a ${{built}}/usr staging/usr
            else
              mkdir -p staging/usr
              cp -a ${{built}}/* staging/usr/ 2>/dev/null || true
            fi
          \'\';
        }};

        # Stage 3: Create .pkg.tar.zst
        arch = mkArchPackage.mkArch {{
          inherit tarball;
          pname = "{pname}";
          version = "{version}";
          pkgrel = "{pkgrel}";
          pkgbuild = ./PKGBUILD;
        }};

        default = arch;
      }};
    }};
}}
'''

PKGBUILD_TEMPLATE = '''\
pkgname={pkgname}
pkgver={pkgver}
pkgrel={pkgrel}
pkgdesc='{pkgdesc}'
arch=({arch})
url='{url}'
license=({license})
depends=({depends})
'''


def generate_flake(meta: dict) -> str:
    """Generate a flake.nix from parsed PKGBUILD metadata.

    Args:
        meta: Dictionary from parser.parse_pkgbuild().

    Returns:
        Content of the generated flake.nix.
    """
    # Resolve source
    src_expr = "# No source defined"
    if meta.get("source"):
        url = meta["source"][0]
        hash_val = meta["sha256sums"][0] if meta.get("sha256sums") else "SKIP"
        src_expr = convert_source(url, hash_val)

    # Resolve dependencies
    make_deps = " ".join(resolve_deps(meta.get("makedepends", [])))
    build_inputs = " ".join(resolve_deps(meta.get("depends", [])))

    # Extract configure flags from build body
    configure_flags = _extract_configure_flags(meta.get("build_body", ""))

    return FLAKE_TEMPLATE.format(
        description=_escape_nix_string(meta.get("pkgdesc", "")),
        pname=meta.get("pkgname", "unknown"),
        version=meta.get("pkgver", "0.0.0"),
        src_expr=src_expr,
        make_deps=make_deps,
        build_inputs=build_inputs,
        configure_flags=configure_flags,
        pkgrel=meta.get("pkgrel", "1"),
    )


def generate_pkgbuild(meta: dict) -> str:
    """Generate a simplified PKGBUILD for Stage 3.

    Args:
        meta: Dictionary from parser.parse_pkgbuild().

    Returns:
        Content of the simplified PKGBUILD.
    """
    arch_str = " ".join(f"'{a}'" for a in meta.get("arch", ["x86_64"]))
    license_str = " ".join(f"'{l}'" for l in meta.get("license", []))
    depends_str = " ".join(f"'{d}'" for d in meta.get("depends", []))

    return PKGBUILD_TEMPLATE.format(
        pkgname=meta.get("pkgname", "unknown"),
        pkgver=meta.get("pkgver", "0.0.0"),
        pkgrel=meta.get("pkgrel", "1"),
        pkgdesc=_escape_bash_string(meta.get("pkgdesc", "")),
        arch=arch_str,
        url=meta.get("url", ""),
        license=license_str,
        depends=depends_str,
    )


def _extract_configure_flags(build_body: str) -> str:
    """Extract configure flags from the build() function body."""
    import re

    flags = []
    # Match lines like: --enable-foo, --disable-bar, --with-baz=qux
    for match in re.finditer(r'(--(?:enable|disable|with|without)-[^\s\\"\'"]+(?:=[^\s\\"\'"]*)?)', build_body):
        flag = match.group(1)
        if flag != "--prefix=/usr":  # Already included in template
            flags.append(f'            "{flag}"')

    return "\n".join(flags)


def _escape_nix_string(s: str) -> str:
    """Escape a string for use in a Nix expression."""
    return s.replace("\\", "\\\\").replace('"', '\\"')


def _escape_bash_string(s: str) -> str:
    """Escape a string for use in a bash single-quoted string."""
    return s.replace("'", "'\\''")
