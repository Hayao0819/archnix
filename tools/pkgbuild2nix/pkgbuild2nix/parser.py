"""Parse PKGBUILD files by sourcing them with bash."""

import subprocess
import re
from pathlib import Path


def parse_pkgbuild(path: str) -> dict:
    """Parse a PKGBUILD by sourcing it with bash and extracting variables.

    Args:
        path: Path to the PKGBUILD file.

    Returns:
        Dictionary with parsed PKGBUILD metadata.
    """
    path = str(Path(path).resolve())

    # Script to source PKGBUILD and extract variables
    script = f'''
set -e
source "{path}"

# Print scalar variables
echo "@@pkgname@@$pkgname"
echo "@@pkgver@@$pkgver"
echo "@@pkgrel@@$pkgrel"
echo "@@pkgdesc@@$pkgdesc"
echo "@@url@@$url"
echo "@@epoch@@${{epoch:-}}"

# Print array variables
echo "@@arch@@${{arch[*]}}"
echo "@@license@@${{license[*]}}"
echo "@@depends@@${{depends[*]}}"
echo "@@makedepends@@${{makedepends[*]}}"
echo "@@checkdepends@@${{checkdepends[*]}}"
echo "@@optdepends@@${{optdepends[*]}}"
echo "@@provides@@${{provides[*]}}"
echo "@@conflicts@@${{conflicts[*]}}"
echo "@@replaces@@${{replaces[*]}}"
echo "@@source@@${{source[*]}}"
echo "@@sha256sums@@${{sha256sums[*]}}"
echo "@@sha512sums@@${{sha512sums[*]}}"
echo "@@b2sums@@${{b2sums[*]}}"
echo "@@options@@${{options[*]}}"
echo "@@backup@@${{backup[*]}}"

# Extract function bodies
echo "@@BUILD_FUNC_START@@"
declare -f build 2>/dev/null || echo "# no build function"
echo "@@BUILD_FUNC_END@@"

echo "@@PACKAGE_FUNC_START@@"
declare -f package 2>/dev/null || echo "# no package function"
echo "@@PACKAGE_FUNC_END@@"

echo "@@PREPARE_FUNC_START@@"
declare -f prepare 2>/dev/null || echo "# no prepare function"
echo "@@PREPARE_FUNC_END@@"
'''

    result = subprocess.run(
        ["bash", "-c", script],
        capture_output=True,
        text=True,
        timeout=30,
    )

    if result.returncode != 0:
        raise RuntimeError(
            f"Failed to parse PKGBUILD: {result.stderr}"
        )

    return _parse_output(result.stdout)


def _parse_output(output: str) -> dict:
    """Parse the structured output from the bash script."""
    meta = {}

    # Extract scalar and array variables
    for line in output.splitlines():
        for field in [
            "pkgname", "pkgver", "pkgrel", "pkgdesc", "url", "epoch",
        ]:
            prefix = f"@@{field}@@"
            if line.startswith(prefix):
                meta[field] = line[len(prefix):]
                break

        for field in [
            "arch", "license", "depends", "makedepends", "checkdepends",
            "optdepends", "provides", "conflicts", "replaces",
            "source", "sha256sums", "sha512sums", "b2sums",
            "options", "backup",
        ]:
            prefix = f"@@{field}@@"
            if line.startswith(prefix):
                value = line[len(prefix):].strip()
                meta[field] = value.split() if value else []
                break

    # Extract function bodies
    for func_name in ["build", "package", "prepare"]:
        start_marker = f"@@{func_name.upper()}_FUNC_START@@"
        end_marker = f"@@{func_name.upper()}_FUNC_END@@"

        start_idx = output.find(start_marker)
        end_idx = output.find(end_marker)

        if start_idx != -1 and end_idx != -1:
            body = output[start_idx + len(start_marker):end_idx].strip()
            if body and not body.startswith("# no "):
                # Extract just the body (between { and })
                match = re.search(
                    rf'{func_name}\s*\(\)\s*\{{\s*\n(.*?)\n\}}',
                    body,
                    re.DOTALL,
                )
                if match:
                    meta[f"{func_name}_body"] = match.group(1).strip()
                else:
                    meta[f"{func_name}_body"] = body

    # Set defaults
    meta.setdefault("pkgname", "")
    meta.setdefault("pkgver", "")
    meta.setdefault("pkgrel", "1")
    meta.setdefault("pkgdesc", "")
    meta.setdefault("url", "")
    meta.setdefault("epoch", "")
    meta.setdefault("arch", ["x86_64"])
    meta.setdefault("license", [])
    meta.setdefault("depends", [])
    meta.setdefault("makedepends", [])
    meta.setdefault("source", [])
    meta.setdefault("sha256sums", [])

    return meta
