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

      # Patch all ELF binaries and shared libraries
      find staging -type f \( -executable -o -name '*.so*' \) 2>/dev/null | while read -r f; do
        if file "$f" | grep -q 'ELF.*dynamically linked'; then
          echo "Patching: $f"
          patchelf --set-interpreter /usr/lib/ld-linux-x86-64.so.2 "$f" 2>/dev/null || true
          patchelf --set-rpath /usr/lib "$f" 2>/dev/null || true
        elif file "$f" | grep -q 'ELF.*shared object'; then
          echo "Patching SO: $f"
          patchelf --set-rpath /usr/lib "$f" 2>/dev/null || true
        fi
      done

      mkdir -p $out
      tar -cf $out/${pname}-${version}.tar.zst --zstd -C staging .
    '';

  # Stage 3: Create .pkg.tar.zst using bsdtar
  mkArch = { tarball, pname, version, pkgrel ? "1", pkgbuild, arch ? "x86_64" }:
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

        # Create .PKGINFO
        cat > pkg/${pname}/.PKGINFO <<PKGINFO
pkgname = ${pname}
pkgbase = ${pname}
pkgver = ${version}-${pkgrel}
pkgdesc = ${pname} (built by archnix)
url = https://github.com/hayao/archnix
builddate = $(date +%s)
packager = ArchNix Build System
size = 0
arch = ${arch}
PKGINFO

        # Add depends from PKGBUILD if provided
        if [ -f "${pkgbuild}" ]; then
          (source "${pkgbuild}" 2>/dev/null && for d in "''${depends[@]}"; do echo "depend = $d"; done) >> pkg/${pname}/.PKGINFO || true
        fi

        # Build the package archive
        cd pkg/${pname}
        fakeroot -- bsdtar -cf ../../${pname}-${version}-${pkgrel}-${arch}.pkg.tar.zst --zstd .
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
  mkArchPackage = { built, pname, version, pkgrel ? "1", pkgbuild, arch ? "x86_64", files ? null }:
    let
      tb = mkTarball { inherit built pname version files; };
      ap = mkArch { tarball = tb; inherit pname version pkgrel pkgbuild arch; };
    in {
      inherit built;
      tarball = tb;
      arch = ap;
    };
}
