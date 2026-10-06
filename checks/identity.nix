# SPDX-License-Identifier: MIT OR Apache-2.0
# Identity: `nixhost.name` has no default and rejects the empty string, and the
# `stance.class`/`stance.role` facts reject `""` while accepting a real value or `null`.
# Each proven to FIRE when violated and stay SILENT when satisfied.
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
  nameMissing = (facts baseFacts) // {
    nixhost.stance.backend = "nixos";
  };

  nameEmpty = hostWith baseFacts { name = ""; };

  # `class`/`role` are nullOr str, so "" type-checks. The assertion exists because "" reads as
  # SET to a null-check and UNSET to any comparison -- see the module's own assertion message.
  classEmpty = hostWith baseFacts {
    stance = {
      backend = "nixos";
      class = "";
    };
  };

  roleEmpty = hostWith baseFacts {
    stance = {
      backend = "nixos";
      role = "";
    };
  };

  # The nearest NON-violations, and the ones that matter: a real value must pass, and so must the
  # default of not declaring these at all -- an assertion that fired on every host which simply
  # does not track a class would make the option unadoptable.
  classAndRoleSet = hostWith baseFacts {
    stance = {
      backend = "nixos";
      class = "standard";
      role = "proxy";
    };
  };

  classAndRoleUnset = hostWith baseFacts { };
  fixtures = {
    inherit nameMissing;
    inherit nameEmpty;
    inherit classEmpty;
    inherit roleEmpty;
    inherit classAndRoleSet;
    inherit classAndRoleUnset;
  };

  results = [
    (check "module/valid-minimal-host-builds-fine" (
      !(nixosBuildFails validMinimal)
    ) "a minimal, fully-stated host should never fail the build")

    (check "module/missing-name-fails-the-build" (nixosBuildFails nameMissing)
      "nixhost.name has no default -- omitting it must fail the build"
    )

    (check "module/empty-name-fails-the-build" (nixosBuildFails nameEmpty)
      "nixhost.name = \"\" must fail the build, same as omitting it entirely"
    )

    (check "module/empty-class-fails-the-build" (nixosBuildFails classEmpty)
      "stance.class = \"\" must fail the build -- it reads as declared to a null-check and as absent to any comparison, so two consumers of the same fact disagree silently"
    )

    (check "module/empty-role-fails-the-build" (nixosBuildFails roleEmpty)
      "stance.role = \"\" must fail the build, same reasoning as class"
    )

    (check "module/real-class-and-role-build-fine" (!(nixosBuildFails classAndRoleSet))
      "a genuine class and role must never fail the build -- the assertion is about the empty string, not about declaring these at all"
    )

    (check "module/omitting-class-and-role-builds-fine" (!(nixosBuildFails classAndRoleUnset))
      "leaving class and role unset must build: null means `not tracked for this host`, and an assertion firing on every host that does not track them would make the options unadoptable"
    )
  ];
}
