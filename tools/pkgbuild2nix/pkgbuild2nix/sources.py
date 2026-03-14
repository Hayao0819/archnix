"""Convert PKGBUILD source URLs to Nix fetcher expressions."""

import re
from urllib.parse import urlparse


def convert_source(url: str, hash_value: str, hash_type: str = "sha256") -> str:
    """Convert a source URL to a Nix fetcher expression.

    Args:
        url: The source URL from PKGBUILD.
        hash_value: The hash value for integrity checking.
        hash_type: The hash algorithm (sha256, sha512, b2).

    Returns:
        A Nix expression string for fetching the source.
    """
    # Skip local files
    if not url.startswith(("http://", "https://", "ftp://", "git+")):
        return f'# Local file: {url}'

    # Git sources
    if url.startswith("git+"):
        return _convert_git_source(url, hash_value)

    # GitHub release/archive URLs
    github_match = _parse_github_url(url)
    if github_match:
        owner, repo, rev = github_match
        return (
            f'pkgs.fetchFromGitHub {{\n'
            f'      owner = "{owner}";\n'
            f'      repo = "{repo}";\n'
            f'      rev = "{rev}";\n'
            f'      hash = "{hash_type}-{hash_value}";\n'
            f'    }}'
        )

    # Regular tarball/file download
    nix_hash = _format_hash(hash_value, hash_type)
    return (
        f'pkgs.fetchurl {{\n'
        f'      url = "{url}";\n'
        f'      hash = "{nix_hash}";\n'
        f'    }}'
    )


def _convert_git_source(url: str, hash_value: str) -> str:
    """Convert a git+ URL to a Nix fetchGit expression."""
    # git+https://example.com/repo.git#commit=abc123
    # git+https://example.com/repo.git?signed#tag=v1.0
    clean_url = url.removeprefix("git+")

    commit = None
    tag = None
    rev = None

    if "#commit=" in clean_url:
        clean_url, commit = clean_url.split("#commit=", 1)
        rev = commit
    elif "#tag=" in clean_url:
        clean_url, tag = clean_url.split("#tag=", 1)
        rev = tag
    elif "#branch=" in clean_url:
        clean_url, branch = clean_url.split("#branch=", 1)
        rev = branch

    # Remove query params like ?signed
    clean_url = clean_url.split("?")[0]

    if commit:
        return (
            f'builtins.fetchGit {{\n'
            f'      url = "{clean_url}";\n'
            f'      rev = "{commit}";\n'
            f'    }}'
        )
    elif tag:
        return (
            f'builtins.fetchGit {{\n'
            f'      url = "{clean_url}";\n'
            f'      ref = "refs/tags/{tag}";\n'
            f'    }}'
        )
    else:
        return (
            f'builtins.fetchGit {{\n'
            f'      url = "{clean_url}";\n'
            f'    }}'
        )


def _parse_github_url(url: str) -> tuple[str, str, str] | None:
    """Parse a GitHub URL to extract owner, repo, and revision.

    Returns:
        Tuple of (owner, repo, rev) or None if not a GitHub URL.
    """
    parsed = urlparse(url)
    if "github.com" not in parsed.hostname or "":
        return None

    path = parsed.path.strip("/")
    parts = path.split("/")

    if len(parts) < 2:
        return None

    owner = parts[0]
    repo = parts[1]

    # /owner/repo/archive/refs/tags/v1.0.tar.gz
    if len(parts) >= 5 and parts[2] == "archive":
        ref = parts[-1]
        # Strip .tar.gz, .zip etc
        ref = re.sub(r'\.(tar\.(gz|xz|bz2|zst)|zip)$', '', ref)
        return owner, repo, ref

    # /owner/repo/releases/download/v1.0/file.tar.gz
    if len(parts) >= 5 and parts[2] == "releases" and parts[3] == "download":
        return owner, repo, parts[4]

    return None


def _format_hash(hash_value: str, hash_type: str) -> str:
    """Format a hash value for Nix."""
    if hash_value in ("SKIP", ""):
        return ""

    # If already in SRI format
    if "-" in hash_value and "=" in hash_value:
        return hash_value

    return f"{hash_type}-{hash_value}"


def convert_sources(
    urls: list[str],
    hashes: list[str],
    hash_type: str = "sha256",
) -> list[str]:
    """Convert a list of source URLs to Nix fetcher expressions.

    Args:
        urls: Source URLs from PKGBUILD.
        hashes: Corresponding hash values.
        hash_type: The hash algorithm.

    Returns:
        List of Nix expressions.
    """
    results = []
    for i, url in enumerate(urls):
        hash_val = hashes[i] if i < len(hashes) else "SKIP"
        results.append(convert_source(url, hash_val, hash_type))
    return results
