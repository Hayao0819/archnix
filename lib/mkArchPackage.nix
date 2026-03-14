{ pkgs }:

rec {
  # Stage 2: Patch ELF binaries for FHS compliance and create tarball
  mkTarball = { built, pname, version, files ? null }:
    pkgs.runCommand "${pname}-${version}-tarball" {
      nativeBuildInputs = with pkgs; [ patchelf findutils file zstd ];
    } ''
      mkdir -p staging
      ${if files != null then files else ''
        cp -a ${built}/* staging/ || true
      ''}

      # Make files writable so patchelf can modify them
      # (nix store files are read-only after copy)
      chmod -R u+w staging

      # Patch all ELF binaries and shared libraries
      find staging -type f \( -executable -o -name '*.so*' \) 2>/dev/null | while read -r f; do
        if file "$f" | grep -q 'ELF.*dynamically linked'; then
          echo "Patching: $f"
          patchelf --set-interpreter /usr/lib/ld-linux-x86-64.so.2 "$f" 2>/dev/null || true
          patchelf --set-rpath /usr/lib "$f" 2>/dev/null || true
        elif file "$f" | grep -q 'ELF.*shared object'; then
          case "$(basename "$f")" in
            ld-linux-*)
              # Dynamic linker must not have RPATH/RUNPATH (glibc asserts this)
              echo "Clearing RUNPATH on dynamic linker: $f"
              patchelf --remove-rpath "$f" 2>/dev/null || true
              ;;
            *)
              echo "Patching SO: $f"
              patchelf --set-rpath /usr/lib "$f" 2>/dev/null || true
              ;;
          esac
        fi
      done

      mkdir -p $out
      tar -cf $out/${pname}-${version}.tar.zst --zstd -C staging .
    '';

  # Stage 3: Create .pkg.tar.zst using bsdtar
  mkArch = {
    tarball, pname, version, pkgrel ? "1", arch ? "x86_64",
    pkgdesc ? "${pname} (built by archnix)",
    url ? "https://github.com/hayao/archnix",
    license ? [],
    depends ? [],
    provides ? [],
    conflicts ? [],
    replaces ? [],
    backup ? [],
    groups ? [],
  }:
    pkgs.stdenv.mkDerivation {
      pname = "${pname}-arch";
      inherit version;
      src = tarball;

      nativeBuildInputs = with pkgs; [ libarchive zstd fakeroot ];

      dontUnpack = true;
      dontConfigure = true;
      dontFixup = true;

      buildPhase = ''
        runHook preBuild

        mkdir -p pkg/${pname}
        tar -xf ${tarball}/${pname}-${version}.tar.zst -C pkg/${pname}

        # Calculate installed size
        pkg_size=$(du -sb pkg/${pname} | cut -f1)

        # Create .PKGINFO
        cat > pkg/${pname}/.PKGINFO <<PKGINFO
pkgname = ${pname}
pkgbase = ${pname}
pkgver = ${version}-${pkgrel}
pkgdesc = ${pkgdesc}
url = ${url}
builddate = $(date +%s)
packager = ArchNix Build System
size = $pkg_size
arch = ${arch}
PKGINFO

        # Add license entries
        ${builtins.concatStringsSep "\n" (map (l: ''echo "license = ${l}" >> pkg/${pname}/.PKGINFO'') license)}

        # Add dependency entries
        ${builtins.concatStringsSep "\n" (map (d: ''echo "depend = ${d}" >> pkg/${pname}/.PKGINFO'') depends)}

        # Add provides entries
        ${builtins.concatStringsSep "\n" (map (p: ''echo "provides = ${p}" >> pkg/${pname}/.PKGINFO'') provides)}

        # Add conflicts entries
        ${builtins.concatStringsSep "\n" (map (c: ''echo "conflict = ${c}" >> pkg/${pname}/.PKGINFO'') conflicts)}

        # Add replaces entries
        ${builtins.concatStringsSep "\n" (map (r: ''echo "replaces = ${r}" >> pkg/${pname}/.PKGINFO'') replaces)}

        # Add backup entries
        ${builtins.concatStringsSep "\n" (map (b: ''echo "backup = ${b}" >> pkg/${pname}/.PKGINFO'') backup)}

        # Add group entries
        ${builtins.concatStringsSep "\n" (map (g: ''echo "group = ${g}" >> pkg/${pname}/.PKGINFO'') groups)}

        # Build the package archive
        # .PKGINFO must be listed first without ./ prefix (pacman requires this)
        cd pkg/${pname}
        fakeroot -- bsdtar --no-fflags -cf ../../${pname}-${version}-${pkgrel}-${arch}.pkg.tar.zst --zstd \
          .PKGINFO \
          $(find . -maxdepth 1 -mindepth 1 -not -name '.PKGINFO' -printf '%P\n' | LC_ALL=C sort)
        cd ../..

        runHook postBuild
      '';

      installPhase = ''
        runHook preInstall
        mkdir -p $out
        cp *.pkg.tar.zst $out/
        runHook postInstall
      '';
    };

  # Convenience: run all 3 stages
  mkArchPackage = {
    built, pname, version, pkgrel ? "1", arch ? "x86_64", files ? null,
    pkgdesc ? "${pname} (built by archnix)",
    url ? "https://github.com/hayao/archnix",
    license ? [],
    depends ? [],
    provides ? [],
    conflicts ? [],
    replaces ? [],
    backup ? [],
    groups ? [],
  }:
    let
      tb = mkTarball { inherit built pname version files; };
      ap = mkArch {
        tarball = tb;
        inherit pname version pkgrel arch
                pkgdesc url license depends provides conflicts replaces backup groups;
      };
    in {
      inherit built;
      tarball = tb;
      arch = ap;
    };
}
