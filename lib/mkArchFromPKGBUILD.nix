# Pure Nix function that builds an Arch package directly from a PKGBUILD file.
# Replaces the Python-based pkgbuild2nix code generator with a runtime function.
#
# Uses IFD (Import From Derivation) to parse PKGBUILD via bash+jq,
# then drives the existing 3-stage pipeline (mkTarball/mkArch).
{ pkgs, lib, mkArchPackage }:

let
  depmap = import ./depmap.nix;

  # ---------------------------------------------------------------------------
  # PKGBUILD parser (IFD)
  # ---------------------------------------------------------------------------
  parsePKGBUILD = pkgbuild:
    let
      jsonFile = pkgs.runCommand "parse-pkgbuild" {
        nativeBuildInputs = [ pkgs.jq ];
      } ''
        # Makepkg-compatible environment
        export CARCH="x86_64"
        export CHOST="x86_64-pc-linux-gnu"

        # Convert a bash array to a JSON array
        array_to_json() {
          if [ $# -eq 0 ]; then
            echo '[]'
          else
            printf '%s\n' "$@" | jq -R . | jq -s .
          fi
        }

        # Source the PKGBUILD (sets variables and defines functions)
        source ${pkgbuild}

        jq -n \
          --arg pkgname "$pkgname" \
          --arg pkgver "$pkgver" \
          --arg pkgrel "''${pkgrel:-1}" \
          --arg epoch "''${epoch:-}" \
          --arg pkgdesc "''${pkgdesc:-}" \
          --arg url "''${url:-}" \
          --argjson source "$(array_to_json "''${source[@]}")" \
          --argjson sha256sums "$(array_to_json "''${sha256sums[@]}")" \
          --argjson sha512sums "$(array_to_json "''${sha512sums[@]}")" \
          --argjson b2sums "$(array_to_json "''${b2sums[@]}")" \
          --argjson md5sums "$(array_to_json "''${md5sums[@]}")" \
          --argjson depends "$(array_to_json "''${depends[@]}")" \
          --argjson makedepends "$(array_to_json "''${makedepends[@]}")" \
          --argjson provides "$(array_to_json "''${provides[@]}")" \
          --argjson conflicts "$(array_to_json "''${conflicts[@]}")" \
          --argjson replaces "$(array_to_json "''${replaces[@]}")" \
          --argjson backup "$(array_to_json "''${backup[@]}")" \
          --argjson groups "$(array_to_json "''${groups[@]}")" \
          --argjson license "$(array_to_json "''${license[@]}")" \
          --argjson arch "$(array_to_json "''${arch[@]}")" \
          --argjson options "$(array_to_json "''${options[@]}")" \
          '{
            pkgname: $pkgname,
            pkgver: $pkgver,
            pkgrel: $pkgrel,
            epoch: $epoch,
            pkgdesc: $pkgdesc,
            url: $url,
            source: $source,
            sha256sums: $sha256sums,
            sha512sums: $sha512sums,
            b2sums: $b2sums,
            md5sums: $md5sums,
            depends: $depends,
            makedepends: $makedepends,
            provides: $provides,
            conflicts: $conflicts,
            replaces: $replaces,
            backup: $backup,
            groups: $groups,
            license: $license,
            arch: $arch,
            options: $options
          }' > $out
      '';
    in
    builtins.fromJSON (builtins.readFile jsonFile);

  # ---------------------------------------------------------------------------
  # Dependency resolution
  # ---------------------------------------------------------------------------

  # Strip version constraints: "glibc>=2.27" -> "glibc"
  stripVersion = name:
    builtins.head (builtins.split "[><=]" name);

  # Resolve a dotted nixpkgs path: "gcc.cc.lib" -> pkgs.gcc.cc.lib
  resolveAttrPath = obj: path:
    if path == [] then obj
    else resolveAttrPath (obj.${builtins.head path}) (builtins.tail path);

  # Resolve an Arch package name to a nixpkgs derivation.
  # Returns a singleton list on success, empty list on failure (unknown pkg).
  tryResolveDep = name:
    let
      clean = stripVersion name;
      nixName = depmap.${clean} or clean;
      parts = lib.splitString "." nixName;
      topLevel = builtins.head parts;
    in
    if builtins.hasAttr topLevel pkgs
    then [ (resolveAttrPath pkgs parts) ]
    else [];

  # ---------------------------------------------------------------------------
  # Source fetching
  # ---------------------------------------------------------------------------

  # Pick the best available hash for source entry at `index`.
  getHash = { index, parsed }:
    let
      pick = arr: if arr != [] && index < builtins.length arr
                  then builtins.elemAt arr index else null;
      sha256 = pick parsed.sha256sums;
      sha512 = pick parsed.sha512sums;
      md5    = pick parsed.md5sums;
    in
    if sha256 != null && sha256 != "SKIP" then { sha256 = sha256; }
    else if sha512 != null && sha512 != "SKIP" then { sha512 = sha512; }
    else if md5 != null && md5 != "SKIP" then { md5 = md5; }
    else { hash = lib.fakeHash; };

  # Parse a PKGBUILD source entry to extract clean URL and type info.
  parseSourceEntry = entry:
    let
      parts = lib.splitString "::" entry;
      # "name::https://..." → hasName=true if first part isn't a URL scheme
      hasName = builtins.length parts > 1
                && !(lib.hasPrefix "http" (builtins.head parts))
                && !(lib.hasPrefix "ftp" (builtins.head parts))
                && !(lib.hasPrefix "git+" (builtins.head parts));
      cleanUrl = if hasName
                 then lib.concatStringsSep "::" (builtins.tail parts)
                 else entry;
      isGit   = lib.hasPrefix "git+" cleanUrl;
      isLocal = !(lib.hasPrefix "http" cleanUrl)
                && !(lib.hasPrefix "ftp" cleanUrl)
                && !isGit;
    in { inherit cleanUrl isGit isLocal; };

  # Fetch a single source entry.
  fetchSource = { sourceEntry, hashAttrs, pkgbuildDir }:
    let
      info = parseSourceEntry sourceEntry;
    in
    if info.isLocal then
      pkgbuildDir + "/${sourceEntry}"
    else if info.isGit then
      let
        withoutPrefix = lib.removePrefix "git+" info.cleanUrl;
        urlParts = lib.splitString "#" withoutPrefix;
        gitUrl   = builtins.head urlParts;
        fragment = if builtins.length urlParts > 1
                   then builtins.elemAt urlParts 1 else "";
        rev = if lib.hasPrefix "tag=" fragment then lib.removePrefix "tag=" fragment
              else if lib.hasPrefix "commit=" fragment then lib.removePrefix "commit=" fragment
              else if lib.hasPrefix "branch=" fragment then lib.removePrefix "branch=" fragment
              else if fragment != "" then fragment
              else "HEAD";
      in
      pkgs.fetchgit ({ url = gitUrl; inherit rev; } // hashAttrs)
    else
      pkgs.fetchurl ({ url = info.cleanUrl; } // hashAttrs);

in

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------
{
  pkgbuild,                      # Path to the PKGBUILD file
  extraNativeBuildInputs ? [],   # Additional build-time tools
  extraBuildInputs ? [],         # Additional build-time libraries
  files ? null,                  # Custom Stage 2 file placement script
  # Metadata overrides (null = auto-detect from PKGBUILD)
  pname ? null,
  version ? null,
  pkgdesc ? null,
  url ? null,
  license ? null,
  arch ? null,
  depends ? null,
  makedepends ? null,
  provides ? null,
  conflicts ? null,
  replaces ? null,
  backup ? null,
  groups ? null,
}:

let
  parsed = parsePKGBUILD pkgbuild;
  pkgbuildDir = builtins.dirOf pkgbuild;

  # Merge parsed values with overrides
  meta = {
    pname   = if pname != null then pname else parsed.pkgname;
    version = if version != null then version else parsed.pkgver;
    pkgrel  = parsed.pkgrel;
    pkgdesc = if pkgdesc != null then pkgdesc
              else if parsed.pkgdesc != "" then parsed.pkgdesc
              else "${meta.pname} (built by archnix)";
    url     = if url != null then url
              else if parsed.url != "" then parsed.url
              else "https://github.com/hayao/archnix";
    license   = if license != null then license else parsed.license;
    arch      = if arch != null then arch
                else if parsed.arch != [] then builtins.head parsed.arch
                else "x86_64";
    depends     = if depends != null then depends else parsed.depends;
    makedepends = if makedepends != null then makedepends else parsed.makedepends;
    provides  = if provides != null then provides else parsed.provides;
    conflicts = if conflicts != null then conflicts else parsed.conflicts;
    replaces  = if replaces != null then replaces else parsed.replaces;
    backup    = if backup != null then backup else parsed.backup;
    groups    = if groups != null then groups else parsed.groups;
  };

  # Fetch all sources
  sources = parsed.source;
  fetchedSources = builtins.genList (i:
    fetchSource {
      sourceEntry = builtins.elemAt sources i;
      hashAttrs   = getHash { index = i; inherit parsed; };
      inherit pkgbuildDir;
    }
  ) (builtins.length sources);

  mainSource   = if fetchedSources != [] then builtins.head fetchedSources else null;
  extraSources = if builtins.length fetchedSources > 1
                 then builtins.tail fetchedSources
                 else [];

  # Resolve dependencies to nixpkgs packages (best-effort)
  resolvedMakedeps = builtins.concatLists (map tryResolveDep meta.makedepends);
  resolvedBuildDeps = builtins.concatLists (map tryResolveDep meta.depends);

  # -------------------------------------------------------------------------
  # Stage 1: Build from source using PKGBUILD functions
  # -------------------------------------------------------------------------
  built = pkgs.stdenv.mkDerivation ({
    pname = meta.pname;
    version = meta.version;

    nativeBuildInputs = resolvedMakedeps ++ extraNativeBuildInputs;
    buildInputs = resolvedBuildDeps ++ extraBuildInputs;

    dontFixup = true;
    dontConfigure = true;

    # Copy additional sources (patches, data files) next to the main source
    postUnpack = lib.optionalString (extraSources != []) (
      builtins.concatStringsSep "\n" (map (s:
        "cp -a ${s} $NIX_BUILD_TOP/$(stripHash ${s})"
      ) extraSources)
    );

    buildPhase = ''
      runHook preBuild

      # Makepkg-compatible environment
      export srcdir=$NIX_BUILD_TOP
      export pkgdir=$out
      export startdir=$NIX_BUILD_TOP
      export pkgname=${lib.escapeShellArg meta.pname}
      export pkgver=${lib.escapeShellArg meta.version}
      export pkgrel=${lib.escapeShellArg meta.pkgrel}
      export CARCH="x86_64"
      export CHOST="x86_64-pc-linux-gnu"

      # Minimal makepkg function stubs
      msg()     { echo "==> $*"; }
      msg2()    { echo "  -> $*"; }
      warning() { echo "WARNING: $*"; }
      error()   { echo "ERROR: $*"; }

      cd "$srcdir"
      source ${pkgbuild}

      if type prepare &>/dev/null; then
        echo "==> Running prepare()..."
        cd "$srcdir"
        prepare
      fi

      if type build &>/dev/null; then
        echo "==> Running build()..."
        cd "$srcdir"
        build
      fi

      runHook postBuild
    '';

    installPhase = ''
      runHook preInstall

      mkdir -p $out
      export pkgdir=$out
      cd "$srcdir"
      source ${pkgbuild}

      if type package &>/dev/null; then
        echo "==> Running package()..."
        cd "$srcdir"
        package
      fi

      runHook postInstall
    '';
  } // (if mainSource != null then { src = mainSource; } else {
    dontUnpack = true;
  }));

  # -------------------------------------------------------------------------
  # Stage 2 & 3: existing pipeline
  # -------------------------------------------------------------------------
  tarball = mkArchPackage.mkTarball {
    inherit built files;
    pname = meta.pname;
    version = meta.version;
  };

  archPkg = mkArchPackage.mkArch {
    inherit tarball;
    pname     = meta.pname;
    version   = meta.version;
    pkgrel    = meta.pkgrel;
    arch      = meta.arch;
    pkgdesc   = meta.pkgdesc;
    url       = meta.url;
    license   = meta.license;
    depends   = meta.depends;
    provides  = meta.provides;
    conflicts = meta.conflicts;
    replaces  = meta.replaces;
    backup    = meta.backup;
    groups    = meta.groups;
  };

in {
  inherit built tarball;
  arch = archPkg;
}
