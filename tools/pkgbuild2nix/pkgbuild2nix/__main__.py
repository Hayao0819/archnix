"""CLI entry point for pkgbuild2nix."""

import argparse
import subprocess
import sys
import tempfile
from pathlib import Path

from .parser import parse_pkgbuild
from .generator import generate_flake, generate_pkgbuild


def fetch_from_repo(pkg_spec: str, tmpdir: Path) -> Path:
    """Fetch a PKGBUILD from an Arch Linux official repository.

    Args:
        pkg_spec: Package spec like "core/glibc" or just "glibc".
        tmpdir: Temporary directory for downloads.

    Returns:
        Path to the downloaded PKGBUILD.
    """
    # Parse repo/pkgname format
    if "/" in pkg_spec:
        _, pkgname = pkg_spec.split("/", 1)
    else:
        pkgname = pkg_spec

    url = f"https://gitlab.archlinux.org/archlinux/packaging/packages/{pkgname}/-/raw/main/PKGBUILD"
    dest = tmpdir / "PKGBUILD"

    result = subprocess.run(
        ["curl", "-fsSL", "-o", str(dest), url],
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        print(f"Error: Failed to fetch PKGBUILD for '{pkgname}'", file=sys.stderr)
        print(f"URL: {url}", file=sys.stderr)
        print(f"curl: {result.stderr}", file=sys.stderr)
        sys.exit(1)

    return dest


def fetch_from_aur(pkgname: str, tmpdir: Path) -> Path:
    """Fetch a PKGBUILD from the AUR.

    Args:
        pkgname: AUR package name.
        tmpdir: Temporary directory for downloads.

    Returns:
        Path to the downloaded PKGBUILD.
    """
    url = f"https://aur.archlinux.org/cgit/aur.git/plain/PKGBUILD?h={pkgname}"
    dest = tmpdir / "PKGBUILD"

    result = subprocess.run(
        ["curl", "-fsSL", "-o", str(dest), url],
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        print(f"Error: Failed to fetch PKGBUILD for AUR package '{pkgname}'", file=sys.stderr)
        sys.exit(1)

    return dest


def main() -> None:
    parser = argparse.ArgumentParser(
        prog="pkgbuild2nix",
        description="Convert Arch Linux PKGBUILDs to Nix flakes (Tony Finn method)",
    )
    parser.add_argument(
        "pkgbuild",
        nargs="?",
        help="Path to a PKGBUILD file",
    )
    parser.add_argument(
        "-o", "--output",
        help="Output directory (default: packages/<pkgname>/)",
    )
    parser.add_argument(
        "--from-repo",
        metavar="[REPO/]PKGNAME",
        help="Fetch PKGBUILD from Arch official repos",
    )
    parser.add_argument(
        "--from-aur",
        metavar="PKGNAME",
        help="Fetch PKGBUILD from AUR",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Print generated files to stdout instead of writing",
    )

    args = parser.parse_args()

    # Determine PKGBUILD source
    if args.from_repo:
        with tempfile.TemporaryDirectory() as tmpdir:
            pkgbuild_path = fetch_from_repo(args.from_repo, Path(tmpdir))
            _process(pkgbuild_path, args)
    elif args.from_aur:
        with tempfile.TemporaryDirectory() as tmpdir:
            pkgbuild_path = fetch_from_aur(args.from_aur, Path(tmpdir))
            _process(pkgbuild_path, args)
    elif args.pkgbuild:
        pkgbuild_path = Path(args.pkgbuild)
        if not pkgbuild_path.exists():
            print(f"Error: PKGBUILD not found: {pkgbuild_path}", file=sys.stderr)
            sys.exit(1)
        _process(pkgbuild_path, args)
    else:
        parser.print_help()
        sys.exit(1)


def _process(pkgbuild_path: Path, args: argparse.Namespace) -> None:
    """Parse a PKGBUILD and generate output files."""
    print(f"Parsing: {pkgbuild_path}", file=sys.stderr)
    meta = parse_pkgbuild(str(pkgbuild_path))

    pkgname = meta.get("pkgname", "unknown")
    print(f"Package: {pkgname} {meta.get('pkgver', '?')}-{meta.get('pkgrel', '?')}", file=sys.stderr)
    print(f"Depends: {' '.join(meta.get('depends', []))}", file=sys.stderr)
    print(f"Makedepends: {' '.join(meta.get('makedepends', []))}", file=sys.stderr)

    flake_content = generate_flake(meta)
    pkgbuild_content = generate_pkgbuild(meta)

    if args.dry_run:
        print("=" * 60)
        print("=== flake.nix ===")
        print("=" * 60)
        print(flake_content)
        print()
        print("=" * 60)
        print("=== PKGBUILD ===")
        print("=" * 60)
        print(pkgbuild_content)
        return

    # Determine output directory
    if args.output:
        outdir = Path(args.output)
    else:
        outdir = Path("packages") / pkgname

    outdir.mkdir(parents=True, exist_ok=True)

    flake_path = outdir / "flake.nix"
    pkgbuild_out = outdir / "PKGBUILD"

    flake_path.write_text(flake_content)
    pkgbuild_out.write_text(pkgbuild_content)

    print(f"Generated: {flake_path}", file=sys.stderr)
    print(f"Generated: {pkgbuild_out}", file=sys.stderr)


if __name__ == "__main__":
    main()
