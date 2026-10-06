# SPDX-License-Identifier: MIT OR Apache-2.0
# Fact wiring: `lib.probeFact` proven THROUGH the real module, not just abstractly.
# `checks/facts.nix` proves it at the function level and `checks/facts-integration.nix`
# against small stand-in fixtures -- neither composes the real `modules/nixhost.nix`, so
# neither proves the eleven probe call sites or the `config.warnings` splice are right.
# These decoys close that gap: a domain whose real option surface renamed the exact path
# a mirror reads, composed through the REAL module.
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
  mirrorsFx =
    (import ./mirrors.nix {
      inherit
        pkgs
        lib
        nixpkgs
        system
        nixhostModule
        systemManagerLib
        ;
    }).fixtures;
  ceilingsFx =
    (import ./ceilings.nix {
      inherit
        pkgs
        lib
        nixpkgs
        system
        nixhostModule
        systemManagerLib
        ;
    }).fixtures;
in
with h;
rec {
  # ── Fact-wiring fixtures: `lib.probeFact` proven THROUGH the real module, not just abstractly ──
  #
  # `checks/facts.nix` proves `lib.probeFact` at the function level, and `checks/facts-integration.nix`
  # proves it against a real NixOS eval of its OWN small stand-in fixtures. Neither ever composes the
  # real `modules/nixhost.nix` -- the eleven actual probe call sites (`archProbe` through
  # `audioProbe`) and the `config.warnings = extraFactWarnings;` line that splices their result into
  # this host's own build -- so neither proves the WIRING is right. A caller could get any one of
  # those eleven calls backwards (wrong `namespace`, wrong `path`, a probe left out of
  # `extraFactWarnings` entirely) and every test above this line would stay green. These fixtures
  # close that gap, reusing whatever is already defined above and adding the decoys nothing above
  # provides: a domain whose real option surface renamed the exact path a mirror reads.
  #
  # `nixgpu` genuinely composed (`inventory` exists, and resolves cleanly on its own), but
  # `stableDevicePaths.devices` -- the path `gpuProbe` still asks for -- is gone: the real shape
  # `nixstorage.layout`'s own rename produced, reproduced here against `nixgpu` specifically because
  # its mirror's fallback is an attrset (`{ }`), proving requirement 5 end-to-end as well as the
  # scalar case `nixcpu.threads` below already covers.
  nixgpuRenamedStub = { lib, ... }: {
    options.nixgpu.inventory = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      default = { };
      description = "Stand-in for nixgpu having renamed `stableDevicePaths.devices` to `inventory`.";
    };
  };

  nixgpuRenamedHost = {
    nixhost = {
      name = "test-host";
      stance.backend = "nixos";
    };
  };

  # Deliberately through `evalNixosWith` directly, never `evalNixos`/`evalNixosBare`: this fixture
  # composes its OWN, deliberately-renamed nixgpu surface, not `domainStubs`' faithful one.
  nixgpuRenamedEval = evalNixosWith [
    nixgpuRenamedStub
    nixgpuRenamedHost
  ];

  # The same decoy, one repo over: `nixaudio` genuinely composed (`fabric.sinks` exists, and
  # resolves cleanly on its own), but `fabric.catalogue` -- the path `audioProbe` still asks for --
  # is gone. `audioProbe` is this repo's newest attrset-fallback mirror, so it gets the identical
  # proof `gpuProbe` already has, not a weaker one: a rename this module cannot see is exactly the
  # failure mode `lib.probeFact` exists to turn loud, and "the mirror is new" is no exemption from
  # that.
  nixaudioRenamedStub = { lib, ... }: {
    options.nixaudio.fabric.sinks = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      default = { };
      description = "Stand-in for nixaudio having renamed `fabric.catalogue` to `fabric.sinks`.";
    };
  };

  nixaudioRenamedHost = {
    nixhost = {
      name = "test-host";
      stance.backend = "nixos";
    };
  };

  # Deliberately through `evalNixosWith` directly, same reasoning as `nixgpuRenamedEval` above:
  # this fixture composes its OWN, deliberately-renamed nixaudio surface, not `domainStubs`' one.
  nixaudioRenamedEval = evalNixosWith [
    nixaudioRenamedStub
    nixaudioRenamedHost
  ];
  fixtures = {
    inherit
      nixgpuRenamedStub
      nixgpuRenamedHost
      nixgpuRenamedEval
      nixaudioRenamedStub
      nixaudioRenamedHost
      nixaudioRenamedEval
      ;
  };

  results = [
    (check "fact-wiring/fully-populated-host-has-no-warnings"
      ((evalNixos mirrorsFx.everyMirrorPopulated).warnings == [ ])
      "a host with every level-1 fact genuinely stated at its owner must produce zero warnings through the real module's own wiring -- any warning here is a false positive in `extraFactWarnings`, not a real defect"
    )

    (check "fact-wiring/no-domains-at-all-has-no-warnings"
      ((evalNixosBare mirrorsFx.noDomainsAtAll).warnings == [ ])
      "state (a), wired through the real module: a host importing none of the six domains must report zero warnings -- absence is silent, not merely non-fatal"
    )

    (check "fact-wiring/domain-composed-nothing-stated-warns-once-for-the-one-mandatory-extra-field"
      (
        let
          w = (evalNixos ceilingsFx.domainsImportedNothingStated).warnings;
        in
        lib.length w == 1 && lib.hasInfix "nixcpu.threads" (lib.head w)
      )
      "nixcpu composed and nothing stated: arch/cores are ceilings (silent here, since nothing claims RAM/CPU -- see the ceiling group above) and microarch/coreTypes/scheduler resolve cleanly through their own real defaults, but threads has no default upstream either and carries no ceiling to gate an assertion on -- it must be the one and only warning produced, not zero and not more than one"
    )

    (check "fact-wiring/real-rename-of-a-non-ceiling-mirror-warns-through-the-real-module"
      (
        let
          w = nixgpuRenamedEval.warnings;
        in
        lib.length w == 1
        && lib.hasInfix "nixgpu.stableDevicePaths.devices" (lib.head w)
        && lib.hasInfix "nixgpu" (lib.head w)
        && lib.hasInfix "{ }" (lib.head w)
      )
      "the decoy that matters most: nixgpu genuinely composed (as `inventory`, not `stableDevicePaths.devices`) through the REAL nixhostModule -- if `gpuProbe`'s call site ever gets its namespace or path wrong, or drops out of `extraFactWarnings`, this is what stops reporting it. The one warning must name the option path, the namespace, and the fallback (`{ }`) actually in use, per requirement 2"
    )

    (check "fact-wiring/real-rename-of-a-non-ceiling-mirror-does-not-fail-the-build"
      (!(buildFails nixgpuRenamedEval))
      "requirement 3: warn is the default. A renamed non-ceiling mirror must never fail the build on its own through the real module's wiring -- only mode = \"assert\" (which this module does not use for these eight) would do that"
    )

    # The audio slot's own decoy, identical shape to nixgpu's above and reusing the same
    # reasoning: `resources.audio` is brand new in this module, and "just added" is exactly the
    # state in which a wrong `namespace`/`path` at the call site is most likely and least likely
    # to have been noticed yet -- this proves the wiring, not just `lib.probeFact` in the
    # abstract.
    (check "fact-wiring/real-rename-of-the-audio-catalogue-warns-through-the-real-module"
      (
        let
          w = nixaudioRenamedEval.warnings;
        in
        lib.length w == 1
        && lib.hasInfix "nixaudio.fabric.catalogue" (lib.head w)
        && lib.hasInfix "nixaudio" (lib.head w)
        && lib.hasInfix "{ }" (lib.head w)
      )
      "nixaudio genuinely composed (as `fabric.sinks`, not `fabric.catalogue`) through the REAL nixhostModule -- if `audioProbe`'s call site ever gets its namespace or path wrong, or drops out of `extraFactWarnings`, this is what stops reporting it. The one warning must name the option path, the namespace, and the fallback (`{ }`) actually in use, per requirement 2"
    )

    (check "fact-wiring/real-rename-of-the-audio-catalogue-does-not-fail-the-build"
      (!(buildFails nixaudioRenamedEval))
      "requirement 3, audio slot: a renamed non-ceiling mirror must never fail the build on its own through the real module's wiring -- `resources.audio` carries no ceiling and no assert-resolved companion, same as `resources.gpu`"
    )
  ];
}
