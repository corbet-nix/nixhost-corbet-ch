# SPDX-License-Identifier: MIT OR Apache-2.0
# The ceilings: MIRROR + ASSERT-RESOLVED. An environment claiming RAM or CPU on a host
# whose total/core-count did not resolve FAILS -- the regression this group exists for is a
# green build in which the check compared against nothing -- while a host with no such claim
# builds fine with no facts at all.
#
# THE REGRESSION THIS GROUP EXISTS FOR: `cores` and `totalMiB` stopped being required options
# when they became mirrors, and a mirror resolves to `null` on a host that does not own the
# domain. Every oversubscription check is a comparison against those numbers, so a null one does
# not loosen a check, it deletes it -- silently, with a green build. Each fixture below pairs a
# claim with a missing ceiling and must FAIL; the last one pairs no claim with a missing ceiling
# and must PASS, because a guard that fires when nothing depends on the fact is a guard nobody
# can adopt.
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
  # ── Ceiling fixtures: MIRROR + ASSERT-RESOLVED ────────────────────────────────────────────────

  # A RAM claim on a host with no nixram anywhere. Before the assert-resolved half existed, this
  # was the silent case: `totalMiB` null, the oversubscription comparison skipped, build green.
  ramClaimNoDomains = {
    nixhost = {
      name = "test-host";
      stance.backend = "nixos";
      environments.a = {
        kind = "k3s";
        resources.ram.limitMiB = 4096;
      };
    };
  };

  cpuClaimNoDomains = {
    nixhost = {
      name = "test-host";
      stance.backend = "nixos";
      environments.a = {
        kind = "k3s";
        resources.cpu.quotaCores = 4;
      };
    };
  };

  # The other shape of absence: the domains ARE imported, the facts were simply never stated. The
  # two reach the mirror differently -- nixram's own default is `null`, while nixcpu's `cores` has no
  # default at all and would abort evaluation if its mirror did not go through `lib.probeFact` --
  # and both must come out as the same loud assertion. Neither may pass.
  ramClaimFactUnstated = {
    nixhost = {
      name = "test-host";
      stance.backend = "nixos";
      environments.a = {
        kind = "k3s";
        resources.ram.limitMiB = 4096;
      };
    };
  };
  cpuClaimFactUnstated = {
    nixhost = {
      name = "test-host";
      stance.backend = "nixos";
      environments.a = {
        kind = "k3s";
        resources.cpu.quotaCores = 4;
      };
    };
  };

  # NEAREST NON-VIOLATION for the mirror design as a whole: the domains are imported and NOTHING is
  # stated. `nixcpu.arch`/`cores`/`threads` have no default upstream, so each of those mirrors reads
  # a value the module system would abort on -- and this host must still build, because nothing on
  # it depends on any of them. Guards the exact bug class where `overriddenMirrors`' own
  # `opt.definitions` read (which forces every definition's value) tells a host that declared
  # nothing that it declared a fact twice.
  domainsImportedNothingStated = {
    nixhost = {
      name = "test-host";
      stance.backend = "nixos";
    };
  };

  # NEAREST NON-VIOLATION, and the property that keeps this module adoptable: environments may
  # exist, and may claim a GPU, on a host that owns none of the mirrored domains -- as long as
  # nothing asks for a comparison against a ceiling. An unlimited environment makes no claim.
  environmentsWithoutClaimsNoDomains = {
    nixhost = {
      name = "test-host";
      stance.backend = "nixos";
      environments = {
        a = {
          kind = "k3s";
          resources.gpu.gpu0.access = "shared";
        };
        b = {
          kind = "podman";
        };
      };
    };
  };

  # A microarch mirrored in while `arch` never resolved. The microarch/arch cross-check compares
  # the two, so this must never pass quietly -- see `ceiling/`'s own note on which mechanism
  # actually catches it today.
  microarchWithoutArch =
    (facts [
      ram128g
      {
        nixcpu = {
          microarch = "x86_64-v3";
          cores = 16;
          threads = 32;
        };
      }
    ])
    // {
      nixhost = {
        name = "test-host";
        stance.backend = "nixos";
      };
    };
  fixtures = {
    inherit
      ramClaimNoDomains
      cpuClaimNoDomains
      ramClaimFactUnstated
      cpuClaimFactUnstated
      domainsImportedNothingStated
      environmentsWithoutClaimsNoDomains
      microarchWithoutArch
      ;
  };

  results = [
    (check "ceiling/ram-claim-with-no-nixram-fails-the-build" (nixosBuildFailsBare ramClaimNoDomains)
      "an environment claiming RAM on a host whose totalMiB never resolved must FAIL -- passing here means the oversubscription check compared against nothing and reported success"
    )

    (check "ceiling/cpu-claim-with-no-nixcpu-fails-the-build" (nixosBuildFailsBare cpuClaimNoDomains)
      "an environment claiming CPU on a host whose core count never resolved must FAIL, for the same reason"
    )

    (check "ceiling/ram-claim-with-the-fact-unstated-fails-the-build"
      (nixosBuildFails ramClaimFactUnstated)
      "nixram imported but hardware.totalMiB never set must fail just as loudly as nixram not being imported at all -- from this module's side the two are the same absence"
    )

    (check "ceiling/cpu-claim-with-the-fact-unstated-fails-the-build"
      (nixosBuildFails cpuClaimFactUnstated)
      "nixcpu imported but cores never set must also fail -- and reach nixhost's own assertion rather than aborting out of the option default, which is what `lib.probeFact` exists to guarantee"
    )

    # nixcpu declares `arch` with no default, so this fixture is also the one that proves
    # `lib.probeFact` turns that into a `null` this module can reason about: without it the failure
    # would be an abort from inside an option default, and `archUnresolved` would be unreachable code.
    (check "ceiling/microarch-without-a-resolved-arch-fails-the-build"
      (nixosBuildFails microarchWithoutArch)
      "a microarch with no arch to check it against must never pass quietly -- the cross-check compares the two, so an unresolved arch would leave it vacuously true"
    )

    (check "ceiling/domains-imported-but-nothing-stated-builds-fine"
      (!(nixosBuildFails domainsImportedNothingStated))
      "a host with the domains imported and no fact stated must build: nixcpu's arch/cores/threads have no default upstream, so this fails the moment anything reads a mirror it does not need -- including the readOnly-override check, which forces every definition's value"
    )

    (check "ceiling/environments-that-claim-nothing-need-no-ceiling"
      (!(nixosBuildFailsBare environmentsWithoutClaimsNoDomains))
      "environments may exist, and may claim a GPU, on a host that owns none of the mirrored domains: the assert-resolved guards must fire only when something actually divides against a missing ceiling"
    )
  ];
}
