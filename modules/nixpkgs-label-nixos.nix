# SPDX-License-Identifier: MIT OR Apache-2.0
{ config, lib, ... }:

let
  inherit (import ../lib/nixpkgs-label.nix { inherit lib; }) nixpkgsVersionSuffix;

  cfg = config.nixhost.nixpkgsLabel;
  lock = if cfg.lockFile != null then builtins.fromJSON (builtins.readFile cfg.lockFile) else null;
  suffix =
    if lock != null then
      nixpkgsVersionSuffix {
        inherit lock;
        rev = config.system.nixos.revision;
      }
    else
      null;
in
{
  options.nixhost.nixpkgsLabel.lockFile = lib.mkOption {
    type = lib.types.nullOr lib.types.path;
    default = null;
    description = "Path to the consumer flake's flake.lock used to derive system.nixos.versionSuffix deterministically from the locked nixpkgs lastModified timestamp instead of builder fetch metadata.";
  };

  config = lib.mkIf (suffix != null) {
    system.nixos.versionSuffix = lib.mkForce suffix;
  };
}
