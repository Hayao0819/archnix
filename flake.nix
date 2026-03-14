{
  description = "ArchNix - Arch Linux packages built with Nix";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  };

  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      lib = pkgs.lib;
      mkArchPackage = import ./lib/mkArchPackage.nix { inherit pkgs; };
      mkArchFromPKGBUILD = import ./lib/mkArchFromPKGBUILD.nix {
        inherit pkgs lib mkArchPackage;
      };
      mkRootfs = import ./lib/mkRootfs.nix { inherit pkgs; };
      mkRepo = import ./lib/mkRepo.nix { inherit pkgs; };
      mkContainerImage = import ./lib/mkContainerImage.nix { inherit pkgs; };

      # Build packages in dependency order
      # Each returns { built, tarball, arch }
      filesystem = import ./packages/filesystem { inherit pkgs mkArchPackage; };
      linux-api-headers = import ./packages/linux-api-headers { inherit pkgs mkArchPackage; };
      iana-etc = import ./packages/iana-etc { inherit pkgs mkArchPackage; };
      tzdata = import ./packages/tzdata { inherit pkgs mkArchPackage; };

      # glibc depends on our linux-api-headers
      glibc = import ./packages/glibc {
        inherit pkgs mkArchPackage;
        linux-api-headers-built = linux-api-headers.built;
      };

      gcc-libs = import ./packages/gcc-libs { inherit pkgs mkArchPackage; };
      ncurses = import ./packages/ncurses { inherit pkgs mkArchPackage; };
      readline = import ./packages/readline { inherit pkgs mkArchPackage; };
      coreutils = import ./packages/coreutils { inherit pkgs mkArchPackage; };
      bash = import ./packages/bash { inherit pkgs mkArchPackage; };

      packageDefs = {
        inherit filesystem linux-api-headers iana-etc tzdata glibc gcc-libs
                ncurses readline coreutils bash;
      };

      packageNames = builtins.attrNames packageDefs;

      # Flatten: <pkg> = arch, <pkg>-built = Stage1, <pkg>-tarball = Stage2
      flatPackages = builtins.foldl' (acc: name:
        let pkg = packageDefs.${name}; in
        acc // {
          "${name}" = pkg.arch;
          "${name}-built" = pkg.built;
          "${name}-tarball" = pkg.tarball;
        }
      ) {} packageNames;

      allArchPackages = map (name: packageDefs.${name}.arch) packageNames;
      allTarballs = map (name: packageDefs.${name}.tarball) packageNames;

      allPackages = pkgs.symlinkJoin {
        name = "archnix-all-packages";
        paths = allArchPackages;
      };

      repo = mkRepo { archPackages = allArchPackages; };
      rootfs = mkRootfs { tarballs = allTarballs; };
      containerImage = mkContainerImage { inherit rootfs; };
    in
    {
      packages.${system} = flatPackages // {
        inherit repo rootfs;
        all-packages = allPackages;
        container-image = containerImage;
        default = containerImage;
      };

      lib.${system} = { inherit mkArchFromPKGBUILD; };
    };
}
