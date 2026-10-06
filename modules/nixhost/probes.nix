# SPDX-License-Identifier: MIT OR Apache-2.0
# The level-1 mirror probes: one `lib.probeFact` call site per fact this module mirrors out of
# the domain repo that owns it, plus the `extraFactWarnings` fold over the eight non-ceiling
# mirrors. A plain function over `{ config, lib }` -- the same plain-closure shape as
# `lib.probeFact` itself, deliberately never `_module.args`: each module fragment below calls
# it with the `config`/`lib` it already has, so every default and assertion reads the same
# probe values without sharing module-system state.
{ config, lib }:

let
  probeFact = (import ../../lib/facts.nix { inherit lib; }).probeFact;
  collectProbes = (import ../../lib/facts.nix { inherit lib; }).collectProbes;

  # Every level-1 mirror's default goes through `lib.probeFact` (`../../lib/facts.nix`): it tells
  # apart "the domain is not imported" from "the domain is imported but the fact was renamed or
  # rejected", which a bare `tryEval`-and-fall-back read cannot -- both collapse to the same `null`
  # otherwise, and for the eight non-ceiling mirrors (where an empty table is *also* a legitimate
  # answer) that gap means a rename in `nixgpu`/`nixnet`/`nixstorage`/`nixaudio` looks identical to
  # a host that simply never adopted the domain. It forces to WHNF only, so a throw nested inside a
  # mirrored attrset (`gpu`, `storage.disks`, `net`, `audio`) still surfaces at whoever reads that
  # far in, and a genuine TYPE error at the owner still arrives here as "unresolved" rather than
  # "rejected" --
  # every assert-resolved message below names all three possible causes and tells the operator to
  # evaluate the owner's option directly to tell them apart.
  # One probe per level-1 fact. `arch`/`cores`/`ram.totalMiB` are the three CEILINGS this module's
  # own arithmetic divides against (see the ASSERT-RESOLVED assertions in `assertions.nix`,
  # which read `.value`)
  # -- deliberately NOT folded into `extraFactWarnings` below, because those three already get a
  # louder, conditional report (an assertion, gated on something actually depending on the
  # ceiling) and an unconditional warning beside it would be noise on top of a build failure.
  archProbe = probeFact {
    inherit config;
    namespace = "nixcpu";
    path = [ "arch" ];
    fallback = null;
  };
  microarchProbe = probeFact {
    inherit config;
    namespace = "nixcpu";
    path = [ "microarch" ];
    fallback = null;
  };
  coresProbe = probeFact {
    inherit config;
    namespace = "nixcpu";
    path = [ "cores" ];
    fallback = null;
  };
  threadsProbe = probeFact {
    inherit config;
    namespace = "nixcpu";
    path = [ "threads" ];
    fallback = null;
  };
  coreTypesProbe = probeFact {
    inherit config;
    namespace = "nixcpu";
    path = [ "coreTypes" ];
    fallback = null;
  };
  schedulerProbe = probeFact {
    inherit config;
    namespace = "nixcpu";
    path = [ "scheduler" ];
    fallback = null;
  };
  ramTotalProbe = probeFact {
    inherit config;
    namespace = "nixram";
    path = [
      "hardware"
      "totalMiB"
    ];
    fallback = null;
  };
  # `nixgpu`, NOT `nixgpu.stableDevicePaths`, and deliberately so -- this one is the exception to the
  # owner-at-the-module-boundary rule the other probes follow. Pushing the owner deeper buys accuracy
  # about "not composed here" and gives up detection of a rename AT that depth, and for nixgpu that
  # trade goes the wrong way: its only other module (`kernel`) is documented as not yet extracted, so
  # composing nixgpu today IS composing stableDevicePaths and the partial-composition case does not
  # exist -- while a rename of `stableDevicePaths.devices` is real, has a decoy in checks/, and would
  # go silent under the deeper owner. Revisit if `kernel` ever ships as a separately-composable module.
  gpuProbe = probeFact {
    inherit config;
    namespace = "nixgpu";
    path = [
      "stableDevicePaths"
      "devices"
    ];
    fallback = { };
  };
  disksProbe = probeFact {
    inherit config;
    namespace = "nixstorage.disks";
    path = [ ];
    fallback = { };
  };
  netProbe = probeFact {
    inherit config;
    namespace = "nixnet.interfaces";
    path = [ ];
    fallback = { };
  };
  # `nixaudio.fabric.catalogue`, following the DEFAULT owner-subtree convention `disksProbe`/
  # `netProbe` already use above, NOT `gpuProbe`'s exception: nixaudio is not one flat option
  # surface the way nixgpu currently is (see the workstation story's own split table --
  # catalogue/permissions/priorities are already three distinct concerns nixaudio owns), so there
  # is no basis here for assuming "composing nixaudio at all IS composing the fabric catalogue" the
  # way `gpuProbe`'s comment argues for nixgpu today. Naming the subtree that actually owns
  # `catalogue` keeps this probe's reported option path honest about where the fact lives.
  #
  # Mirrors `nixaudio.fabric.catalogue` ONLY -- see `resources.audio`'s own description for why
  # `nixaudio.resolvedDevices` (a real, separate, existing option) is deliberately NOT mirrored
  # here: it answers a permissions question, not an existence one, and is nixaudio's alone to read.
  audioProbe = probeFact {
    inherit config;
    namespace = "nixaudio.fabric.catalogue";
    path = [ ];
    fallback = { };
  };

  # The eight mirrors with no ceiling arithmetic behind them -- an empty result is ALSO their
  # legitimate, common answer (most hosts have no GPU; plenty never set a scheduler), so they warn
  # unconditionally rather than assert, for two different reasons:
  #
  #   `microarch`/`coreTypes`/`scheduler`/`gpu`/`disks`/`net`/`audio` each have a real default
  #   upstream (`nixgpu.stableDevicePaths.devices = { }`, `nixaudio.fabric.catalogue = { }`,
  #   `nixcpu.microarch = null`, ... -- see `checks/domain-stubs.nix`), so "composed, never stated"
  #   already resolves CLEANLY through that default and never reaches `probeFact`'s unresolved
  #   branch; only a genuine rename or a rejected value does.
  #
  #   `threads` shares `cores`/`arch`'s OWN trait instead -- no default upstream, required whenever
  #   `nixcpu.enable` is true -- so "composed, never stated" reaches the unresolved branch for
  #   `threads` exactly as it would for a rename. Unlike `cores`/`arch`, nothing here ever divides
  #   against `threads` (the CPU oversubscription check below is against `cores`, never `threads`),
  #   so there is no ceiling to gate an assertion on -- warning unconditionally is the only way an
  #   operator learns their `nixhost.resources.cpu.threads` mirror resolved to `null` instead of
  #   the thread count nixcpu requires them to state.
  extraFactWarnings =
    (collectProbes [
      microarchProbe
      threadsProbe
      coreTypesProbe
      schedulerProbe
      gpuProbe
      disksProbe
      netProbe
      audioProbe
    ]).warnings;
in
{
  inherit
    archProbe
    microarchProbe
    coresProbe
    threadsProbe
    coreTypesProbe
    schedulerProbe
    ramTotalProbe
    gpuProbe
    disksProbe
    netProbe
    audioProbe
    extraFactWarnings
    ;
}
