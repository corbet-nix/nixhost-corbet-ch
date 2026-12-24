# SPDX-License-Identifier: MIT OR Apache-2.0
# The shipped example: the complete, self-contained stub host in `examples/host`
# evaluates cleanly on its own. Composed with the same domain stubs as everything above,
# because the example states its facts where they are owned.
{
  pkgs,
  lib,
  nixpkgs,
  system,
  nixhostModule,
  systemManagerLib,
}:

let
  h = import ./helpers.nix {
    inherit
      pkgs
      lib
      nixpkgs
      system
      nixhostModule
      systemManagerLib
      ;
  };
in
with h;
rec {
  fixtures = { };

  exampleHost = lib.nixosSystem {
    inherit system;
    modules = [
      nixhostModule
      domainStubs
      ../examples/host/configuration.nix
    ];
  };

  results = [
    (check "example/modules-evaluate"
      (builtins.tryEval (builtins.seq exampleHost.config.system.build.toplevel.drvPath true)).success
      "the shipped generic example (examples/host) failed to evaluate -- it is meant to be internally consistent by construction"
    )
  ];
}
