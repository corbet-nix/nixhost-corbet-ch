# SPDX-License-Identifier: MIT OR Apache-2.0
# Shared evaluation harness and base fragments for every check file in this directory.
#
# EVAL-TIME tests only -- no VM, no build -- the same posture as the sibling nixluks/nixvault
# projects: each test composes `modules/nixhost.nix` with a small fixture through a
# real NixOS (or system-manager) evaluation and checks whether `system.build.toplevel` (or
# `makeSystemConfig`'s own gate) forces the module's assertions to throw.
#
# Two eval entry points exist, and the difference between them is itself under test:
#
#   `nixosBuildFails`     -- the domains' option surfaces ARE present (the ordinary host).
#   `nixosBuildFailsBare` -- nixhost alone, no domain module anywhere. This is the state every
#                            mirror must survive by resolving to `null`/`{ }`, and the state in
#                            which a ceiling-dependent check must FAIL LOUDLY rather than pass
#                            vacuously.
#
# Both eval paths matter because the two absences reach the mirror by different routes -- a missing
# attribute path versus a declared option with no definition -- even though `lib.probeFact`
# deliberately gives them the same answer. Testing only the bare path would leave the route that
# goes through a throwing default entirely unexercised.
#
# A plain function over its six inputs -- never `_module.args`: each file in this directory
# calls it with the arguments `checks/default.nix` already received, so every property shares
# one harness with no shared module-system state.
{
  pkgs,
  lib,
  nixpkgs,
  system,
  nixhostModule,
  systemManagerLib,
}:

let
  domainStubs = import ./domain-stubs.nix { inherit lib; };

  nixosBase = [
    {
      boot.loader.grub.enable = false;
      fileSystems."/" = {
        device = "none";
        fsType = "tmpfs";
      };
      system.stateVersion = "25.05";
    }
  ];

  evalNixosWith =
    modules:
    (import (nixpkgs + "/nixos/lib/eval-config.nix") {
      inherit system;
      modules = [ nixhostModule ] ++ modules ++ nixosBase;
    }).config;

  evalNixos =
    extraConfig:
    evalNixosWith [
      domainStubs
      extraConfig
    ];

  # nixhost with NO domain module anywhere -- the adoption case, and the only state in which a
  # defensive `config.<domain>.<path> or <empty>` read actually takes its fallback.
  evalNixosBare = extraConfig: evalNixosWith [ extraConfig ];

  # NixOS enforces assertions when `system.build.toplevel` is forced, not on a bare read of
  # `config.assertions` (a passive list); forcing toplevel is also what makes an UNSET required
  # option (no `default`, e.g. `nixhost.name`, or a domain's own `nixcpu.cores`) actually error,
  # since nothing else would force it. `seq` reaches the wrapping throw without deep-forcing the
  # whole system closure.
  buildFails = config: !(builtins.tryEval (builtins.seq config.system.build.toplevel.drvPath true)).success;

  nixosBuildFails = extraConfig: buildFails (evalNixos extraConfig);
  nixosBuildFailsBare = extraConfig: buildFails (evalNixosBare extraConfig);

  # system-manager's makeSystemConfig gates its entire return value on assertions passing, so a
  # bare `.config` access already throws when one fails -- the same shape nixluks/nixvault's own
  # backend-parity tests rely on.
  evalSm =
    extraConfig:
    (systemManagerLib.makeSystemConfig {
      modules = [
        nixhostModule
        domainStubs
        extraConfig
        { nixpkgs.hostPlatform = system; }
      ];
    }).config;

  smBuildFails = extraConfig: !(builtins.tryEval (builtins.seq (evalSm extraConfig) true)).success;

  check = name: ok: detail: { inherit name ok detail; };

  # ══ Fixtures ═══════════════════════════════════════════════════════════════════════════════

  # `//` is shallow, and these fragments share namespaces (`nixcpu.microarch` beside
  # `nixcpu.cores`), so composing them with `//` would silently delete an earlier fragment's
  # siblings -- a fixture that then tests something other than what it reads as.
  facts = lib.foldl' lib.recursiveUpdate { };

  cpu16c32t = {
    nixcpu = {
      arch = "x86_64";
      cores = 16;
      threads = 32;
    };
  };
  ram128g = {
    nixram.hardware.totalMiB = 131072;
  };
  ram64g = {
    nixram.hardware.totalMiB = 65536;
  };
  oneAmdCard = {
    nixgpu.stableDevicePaths.devices.gpu0 = {
      vendor = "amd";
      pciId = "0x1002";
      vramMiB = 16384;
    };
  };

  # One catalogued sink, mirroring `oneAmdCard`'s shape one field family over -- the fabric's
  # opinion of what exists, not what this host itself claims (there is no claim shape for audio;
  # see `resources.audio`'s own description for why).
  oneAudioSink = {
    nixaudio.fabric.catalogue.headset0 = {
      origin = "laptop1";
      peer = "laptop1";
      device = "alsa_output.usb-headset";
      description = "USB headset";
      known = true;
    };
  };

  # A fixture is domain-owned FACTS plus this repo's own `nixhost` block. The two never share a
  # top-level key, so `//` is safe at that seam -- and it is what lets a fixture restate `name` or
  # `stance` to override the common default without two definitions colliding.
  hostWith =
    factFragments: nixhostBlock:
    (facts factFragments)
    // {
      nixhost = {
        name = "test-host";
        stance.backend = "nixos";
      }
      // nixhostBlock;
    };

  baseFacts = [
    cpu16c32t
    ram128g
  ];

  validMinimal = hostWith baseFacts { };
in
{
  inherit
    check
    domainStubs
    evalNixosWith
    evalNixos
    evalNixosBare
    evalSm
    buildFails
    nixosBuildFails
    nixosBuildFailsBare
    smBuildFails
    facts
    cpu16c32t
    ram128g
    ram64g
    oneAmdCard
    oneAudioSink
    hostWith
    baseFacts
    validMinimal
    ;
}
