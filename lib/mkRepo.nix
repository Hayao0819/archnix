# Build a local pacman repository from Stage 3 .pkg.tar.zst packages.
# Runs repo-add to generate the database files.
{ pkgs }:

{ archPackages, name ? "archnix-repo" }:

pkgs.runCommand name {
  nativeBuildInputs = with pkgs; [ pacman ];
} ''
  mkdir -p $out

  # Collect all .pkg.tar.zst files
  ${builtins.concatStringsSep "\n" (map (ap:
    ''
      for f in ${ap}/*.pkg.tar.zst; do
        cp "$f" $out/
      done
    ''
  ) archPackages)}

  # Create repository database
  cd $out
  repo-add archnix.db.tar.zst *.pkg.tar.zst
''
