# SPDX-License-Identifier: MIT OR Apache-2.0
# RAM oversubscription: environment claims summed against `resources.ram.totalMiB`.
# Summing to EXACTLY the total is fine; an environment with no limit is excluded.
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
  ramWithinBudget = hostWith baseFacts {
    environments = {
      a = {
        kind = "podman";
        resources.ram.limitMiB = 65536;
      };
      b = {
        kind = "podman";
        resources.ram.limitMiB = 65536;
      }; # sums to exactly totalMiB
    };
  };

  ramOverBudget = hostWith baseFacts {
    environments = {
      a = {
        kind = "podman";
        resources.ram.limitMiB = 65536;
      };
      b = {
        kind = "podman";
        resources.ram.limitMiB = 65537;
      }; # one MiB over
    };
  };

  ramUnlimitedEnvironmentExcluded = hostWith baseFacts {
    environments = {
      capped = {
        kind = "podman";
        resources.ram.limitMiB = 131072;
      }; # exactly the total alone
      uncapped = {
        kind = "vm";
      }; # no limitMiB at all -- must not push the sum over
    };
  };
  fixtures = {
    inherit ramWithinBudget;
    inherit ramOverBudget;
    inherit ramUnlimitedEnvironmentExcluded;
  };

  results = [
    (check "module/ram-claims-summing-to-exactly-the-total-builds-fine"
      (!(nixosBuildFails ramWithinBudget))
      "RAM claims summing to EXACTLY the host total must not fail -- this is a boundary, not an off-by-one"
    )

    (check "module/ram-claims-over-the-total-fails-the-build" (nixosBuildFails ramOverBudget)
      "RAM claims summing to one MiB over the host total must fail the build"
    )

    (check "module/unlimited-environment-excluded-from-ram-sum"
      (!(nixosBuildFails ramUnlimitedEnvironmentExcluded))
      "an environment with no declared ram.limitMiB must not be treated as claiming zero and must not push another environment's exact-total claim over the edge"
    )
  ];
}
