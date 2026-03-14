# Build a Docker/OCI container image from the assembled rootfs.
# Uses nixpkgs dockerTools - no Docker daemon required.
{ pkgs }:

{ rootfs
, name ? "archnix"
, tag ? "latest"
}:

pkgs.dockerTools.buildImage {
  inherit name tag;

  copyToRoot = rootfs;

  config = {
    Cmd = [ "/usr/bin/bash" ];
    Env = [
      "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
      "LANG=C.UTF-8"
      "TERM=xterm-256color"
    ];
    WorkingDir = "/";
  };

  # Use zstd for smaller image
  compressor = "zstd";
}
