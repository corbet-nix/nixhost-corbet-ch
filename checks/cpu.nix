# SPDX-License-Identifier: MIT OR Apache-2.0
# CPU oversubscription: checked against `resources.cpu.cores`, deliberately never
# `resources.cpu.threads` -- a claim fitting under threads but exceeding cores still fails.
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
  cpuWithinBudget = hostWith baseFacts {
    environments = {
      a = {
        kind = "k3s";
        resources.cpu.quotaCores = 16;
      }; # exactly cores
    };
  };

  # 24 fits comfortably under `threads` (32) but must still fail against `cores` (16) -- the
  # test that proves the sum is checked against cores, never the larger threads figure.
  cpuOverCoresButUnderThreads = hostWith baseFacts {
    environments = {
      a = {
        kind = "k3s";
        resources.cpu.quotaCores = 24;
      };
    };
  };
  fixtures = {
    inherit cpuWithinBudget;
    inherit cpuOverCoresButUnderThreads;
  };

  results = [
    (check "module/cpu-claim-exactly-at-cores-builds-fine" (
      !(nixosBuildFails cpuWithinBudget)
    ) "a CPU claim summing to exactly resources.cpu.cores must not fail")

    (check "module/cpu-claim-over-cores-but-under-threads-fails-the-build"
      (nixosBuildFails cpuOverCoresButUnderThreads)
      "a CPU claim (24) that fits under threads (32) but exceeds cores (16) must still fail -- proves the sum is checked against cores, never threads"
    )
  ];
}
