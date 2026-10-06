# SPDX-License-Identifier: MIT OR Apache-2.0
# The consistency arithmetic: every derived budget, violation list and coherence predicate the
# assertions in `assertions.nix` read. A plain function over `{ cfg, options, lib }`
# (`cfg` = `config.nixhost`) -- never `_module.args`: `assertions.nix` calls it with the values
# it already holds as ordinary module arguments, so the walk is computed once per evaluation
# from the same inputs with no shared module-system state.
{
  cfg,
  options,
  lib,
}:

with lib;

let
  # ── Consistency arithmetic ──────────────────────────────────────────────────────────────────

  # ── The tree walk ───────────────────────────────────────────────────────────────────────────
  #
  # `environments` is recursive (see the submodule above), so none of this can be a single sum
  # over one level. Every check below walks the whole tree and compares each node against its
  # OWN parent's ceiling -- a container inside a VM capped at 8 GiB is over-committed at 16 GiB
  # regardless of how much the host has, and a flat sum against the host total would call that
  # fine.
  #
  # Paths are carried through the walk so a violation can name the offender as
  # `host.vm1.pod1` rather than just "some environment". At depth 3 in a tree of a dozen
  # environments, a message that cannot say WHERE is a message nobody can act on.

  # ONE traversal feeds every check below, host and children alike as nodes of a single list --
  # two traversals of the same tree would be two places for a depth bug to hide.

  # Every CONTAINER of environments, root first, then each environment that itself hosts more.
  # `ceilings` is what that container has to give out; `children` is what claims it.
  #
  # `ceilingIsMirrored` is the one field that is not about arithmetic: it records WHERE this
  # container's ceiling came from, because that decides what a `null` ceiling MEANS. On a nested
  # container the ceiling is an operator-declared limit and `null` is a real, final answer --
  # "unlimited", see `ram.limitMiB`'s own description. On the root it is a mirror of a domain fact,
  # and `null` means the fact never arrived, which is not a host with no limit but a check with
  # nothing to check against. Same value, opposite meanings; only the origin distinguishes them.
  envContainers =
    let
      walk =
        prefix: envs:
        concatMap (
          n:
          let
            node = envs.${n};
            here = "${prefix}.${n}";
          in
          [
            {
              path = here;
              children = node.environments;
              ram = node.resources.ram.limitMiB;
              cpu = node.resources.cpu.quotaCores;
              ceilingIsMirrored = false;
            }
          ]
          ++ walk here node.environments
        ) (attrNames envs);
    in
    [
      {
        path = "host";
        children = cfg.environments;
        ram = cfg.resources.ram.totalMiB;
        # Physical cores, never threads: SMT adds schedulable slots, not execution capacity.
        cpu = cfg.resources.cpu.cores;
        ceilingIsMirrored = true;
      }
    ]
    ++ walk "host" cfg.environments;

  # Every environment node, derived from the same walk rather than re-walking.
  allEnvNodes = concatMap (
    c:
    map (n: {
      path = "${c.path}.${n}";
      env = c.children.${n};
    }) (attrNames c.children)
  ) envContainers;

  # Children's claims summed against the ceiling of the container they actually stand in. `null`
  # is excluded rather than counted as zero, for the reason each option's own description gives:
  # an unlimited environment makes no bounded claim, and counting it as zero would let every
  # sibling run up to the full ceiling as though this one used nothing.
  #
  # BOTH questions asked below are answered from this ONE record, on purpose: "do the claims fit?"
  # is `claimed > ceiling`, and "is there a ceiling to fit them under at all?" is `claimed > 0`
  # beside a `null` ceiling. The second is the MIRROR + ASSERT-RESOLVED half (see this file's
  # header), and the reason it is derived from the same fold rather than written as its own
  # traversal of `cfg.environments` is that a separately-written "does anything depend on this
  # ceiling" test can drift out of step with the arithmetic it exists to protect -- and the failure
  # mode of that drift is the silent one, a guard that has quietly stopped guarding.
  budgetsFor =
    pick:
    map (c: {
      inherit (c) path ceilingIsMirrored;
      claimed = foldl' (
        acc: n:
        let
          v = pick c.children.${n};
        in
        if v == null then acc else acc + v
      ) 0 (attrNames c.children);
      ceiling = pick {
        resources = {
          ram.limitMiB = c.ram;
          cpu.quotaCores = c.cpu;
        };
      };
    }) envContainers;

  ramBudgets = budgetsFor (e: e.resources.ram.limitMiB);
  cpuBudgets = budgetsFor (e: e.resources.cpu.quotaCores);

  # `claimed > 0` comes FIRST in both functions below, and that is a statement about MEANING, not a
  # micro-optimisation: a container whose children claim nothing has no use for a ceiling, so its
  # ceiling must not be examined at all -- neither compared against, nor reported as missing. Nix's
  # `&&` short-circuits, so writing the condition in this order says exactly that and costs nothing.
  overcommitted =
    unit:
    concatMap (
      b:
      optional (b.claimed > 0 && b.ceiling != null && b.claimed > b.ceiling)
        "${b.path}: its environments claim ${toString b.claimed} ${unit}, but ${b.path} has ${toString b.ceiling} ${unit}"
    );

  # A ceiling that came from a MIRROR and did not resolve, while something depends on it. Only the
  # root container can be in this state (see `envContainers`' own note on `ceilingIsMirrored`), but
  # the test is written over the whole list rather than against the root by index: if a second
  # mirrored ceiling ever appears at another depth, this keeps covering it instead of silently
  # covering only the one case its author had in mind.
  ceilingUnresolved = any (b: b.claimed > 0 && b.ceilingIsMirrored && b.ceiling == null);

  # ── Hard reservations, summed against the same ceilings ─────────────────────────────────────
  #
  # Derived from `envContainers` -- the SAME walk the limit budgets use -- rather than from its own
  # traversal of `cfg.environments`. That is deliberate and is the whole reason this reads as a map
  # over an existing list instead of a second recursive function: a separately-written walk can
  # drift out of step at depth, and the failure mode of that drift is silent (a reservation three
  # levels down that stops being counted). One walk, three questions.
  #
  # `ceiling` is the container's RAM LIMIT, not its reservation: what bounds the floors a container
  # can hand out is how much that container has, and hard-reserving beyond it promises memory that
  # was never available at that level in the first place.
  hardReserveBudgets = map (c: {
    inherit (c) path ceilingIsMirrored;
    claimed = foldl' (
      acc: n:
      let
        v = c.children.${n}.resources.ram.hardReserveMiB;
      in
      if v == null then acc else acc + v
    ) 0 (attrNames c.children);
    ceiling = c.ram;
  }) envContainers;

  # Distinct from `overcommitted` because the failure MEANS something different and the operator
  # needs to be told which one they hit: exceeding a cap is over-allocation that the kernel will
  # throttle or reclaim its way out of, while over-promising `memory.min` is a guarantee that
  # cannot be partially honoured -- the kernel resolves it by killing something.
  hardReserveViolations = concatMap (
    b:
    optional (b.claimed > 0 && b.ceiling != null && b.claimed > b.ceiling)
      "${b.path}: its environments hard-reserve ${toString b.claimed} MiB between them, but ${b.path} has ${toString b.ceiling} MiB"
  ) hardReserveBudgets;

  # Per-environment coherence: a floor above your own cap, or a hard floor above your own soft one.
  # Neither is caught by the sums above (each is a single environment contradicting ITSELF, not its
  # siblings), and both are the shape a copy-paste between hosts produces.
  incoherentFloors = concatMap (
    node:
    let
      r = node.env.resources.ram;
      overCap = r.hardReserveMiB != null && r.limitMiB != null && r.hardReserveMiB > r.limitMiB;
      softOverCap = r.reserveMiB != null && r.limitMiB != null && r.reserveMiB > r.limitMiB;
      # A hard floor at or above the soft floor makes the soft one dead: `memory.min` already
      # protects that much unconditionally, so `memory.low` never gets a chance to mean anything.
      hardOverSoft = r.hardReserveMiB != null && r.reserveMiB != null && r.hardReserveMiB > r.reserveMiB;
    in
    optional overCap "${node.path}: hardReserveMiB ${toString r.hardReserveMiB} exceeds its own limitMiB ${toString r.limitMiB} -- it cannot be guaranteed memory it is capped below"
    ++ optional softOverCap "${node.path}: reserveMiB ${toString r.reserveMiB} exceeds its own limitMiB ${toString r.limitMiB} -- it cannot prefer to keep more than it may use"
    ++ optional hardOverSoft "${node.path}: hardReserveMiB ${toString r.hardReserveMiB} exceeds reserveMiB ${toString r.reserveMiB} -- the hard floor already protects that much unconditionally, so the soft floor can never take effect"
  ) allEnvNodes;

  ramViolations = overcommitted "MiB" ramBudgets;
  cpuViolations = overcommitted "cores" cpuBudgets;
  ramCeilingUnresolved = ceilingUnresolved ramBudgets;
  cpuCeilingUnresolved = ceilingUnresolved cpuBudgets;

  # Every non-"none" GPU claim in the ENTIRE tree, grouped by device name. Flattened across all
  # depths on purpose: a device name is host-scoped (see the gpu option's own description), so a
  # VM claiming a card exclusively and a container three levels down claiming it shared are
  # contending for one piece of silicon and must collide here.
  gpuClaimsByDevice = foldl' (
    acc: node:
    foldl' (
      acc2: gpuName:
      let
        access = node.env.resources.gpu.${gpuName}.access;
      in
      if access == "none" then
        acc2
      else
        acc2
        // {
          ${gpuName} = (acc2.${gpuName} or [ ]) ++ [
            {
              env = node.path;
              inherit access;
            }
          ];
        }
    ) acc (attrNames node.env.resources.gpu)
  ) { } allEnvNodes;

  # A device is in conflict when more than one environment claims it AND at least one of those
  # claims is "exclusive" -- any number of "shared" claimants alone is fine (that is the whole
  # point of "shared"); two "exclusive" claimants, or one "exclusive" beside any other claim,
  # both count. Not a precedence puzzle: exactly one of the two promises is false, and resolving
  # it by attribute ordering would silently pick a winner.
  gpuConflicts = filterAttrs (
    _: claims: length claims > 1 && any (c: c.access == "exclusive") claims
  ) gpuClaimsByDevice;

  # `x86_64-v1`..`-v4` are the real psABI microarchitecture levels CachyOS kernel package names
  # carry (`linux-cachyos-…-x86_64-v3`); an aarch64-family string here
  # (`armv8.2-a`, a bare `arm`/`aarch64` prefix) is the mirror-image mistake. Vendor-specific
  # names that classify as neither (`apple-m1`, `neoverse-n1`, `cortex-a76`, `bore` -- which is
  # a SCHEDULER, not a microarch, and belongs in `scheduler` instead) are deliberately left
  # unclassified rather than forced into either bucket: this check exists to catch the ONE
  # concrete, silent typo the spec names (an x86_64 psABI string surviving a copy-paste onto an
  # aarch64 host, or vice versa), not to police every microarch string the world might spell.
  looksLikeX86Microarch = s: builtins.match "x86_64(-v[1-4])?" s != null;
  looksLikeAarch64Microarch = s: builtins.match "(aarch64|arm|armv[0-9].*)(-.*)?" s != null;

  # ⚠ THIS CHECK IS NOT REDUNDANT WITH nixcpu's OWN arch/microarch ASSERTION, even though both
  # values are now mirrored out of nixcpu. nixcpu's version lives inside its `config = mkIf
  # cfg.enable`, so it runs only for a host that turns nixcpu's policy on -- while the FACTS
  # resolve regardless of `enable`, because nixcpu declares them outside that `mkIf`. A host that
  # states nixcpu facts for something else to read, without enabling nixcpu itself, is therefore a
  # host whose arch/microarch coherence nothing upstream ever looked at, and this is the only place
  # that still does.
  #
  # `microarch != null` FIRST, and `arch != null` before either classifier: both operands are
  # mirrors now, and each may be absent independently (a host with nixcpu imported but only some
  # fields set, or no nixcpu at all). Forcing `arch` when no microarch was declared would turn a
  # perfectly ordinary host -- nixhost imported, nixcpu not -- into a build failure over a fact
  # nothing on it uses.
  microarchMismatch =
    cfg.resources.cpu.microarch != null
    && cfg.resources.cpu.arch != null
    && (
      (cfg.resources.cpu.arch != "x86_64" && looksLikeX86Microarch cfg.resources.cpu.microarch)
      || (cfg.resources.cpu.arch != "aarch64" && looksLikeAarch64Microarch cfg.resources.cpu.microarch)
    );

  # The ASSERT-RESOLVED companion to the check above, and the same reasoning as the RAM/CPU
  # ceilings: `microarch` is compared against `arch`, so an unresolved `arch` does not relax that
  # comparison, it deletes it -- `microarchMismatch` would sit at `false` forever and report a
  # clean bill of health for a host whose two CPU facts were never compared at all.
  #
  # Reachable precisely BECAUSE the mirrors resolve through `lib.probeFact`: nixcpu declares `arch`
  # with no default, so without that collapse an unstated `arch` would abort evaluation with the
  # module system's own message instead of arriving here as `null`, and this assertion would be
  # unreachable. A host with a microarch and no arch is a host nixcpu itself only refuses when
  # `nixcpu.enable` is true, so this is the check that covers the fact-only case.
  archUnresolved = cfg.resources.cpu.microarch != null && cfg.resources.cpu.arch == null;

  # ── A mirror with a SECOND definition, caught where it was typed ─────────────────────────────
  #
  # `readOnly` already refuses a host's own definition on any of these options: the option's default
  # counts as a definition, so a single external one is already "set multiple times". But it refuses
  # it at READ time, and this module reads its own mirrors lazily on purpose (see the operand-order
  # note above -- forcing a ceiling nothing depends on would fail a host that has no use for it).
  # The gap that leaves is narrow but exactly the wrong shape: a stray
  # `nixhost.resources.cpu.cores = 8` on a host that claims no CPU is never read, therefore never
  # rejected, and reads to whoever wrote it as accepted. It could never mislead a CONSUMER -- any
  # read of that option throws instead of returning 8 -- but a second copy of a fact should fail at
  # the spot where it was typed, not at whoever happens to read it next, and this repo's entire
  # claim is that there is no such second spot.
  #
  # So the check below asks a different question: how many definitions does the option have? One (its
  # own default) is right; a second means a host declared a fact it can only mirror. `tryEval` is how
  # that question gets asked, because the module system reports a readOnly violation by throwing
  # from the option itself rather than by returning anything inspectable.
  #
  # ⚠ THIS ONLY WORKS BECAUSE THE DEFAULTS GO THROUGH `lib.probeFact`. Reading `opt.definitions` is
  # not the cheap structural question it looks like: the module system discharges `mkIf`/`mkMerge`
  # properties while building the definition list, which FORCES every definition's value --
  # including the option's own default. With a default that throws (a domain imported without the
  # fact stated), this check would report a phantom "you declared this twice" on a host that had
  # declared nothing at all. `probeFact` makes every default resolve to a value instead of a throw,
  # which leaves the readOnly violation as the only thing left in here that can throw.
  mirrorOverridden = opt: !(builtins.tryEval (length opt.definitions)).success;

  overriddenMirrors = filter (m: mirrorOverridden m.opt) (
    let
      r = options.nixhost.resources;
    in
    [
      {
        path = "resources.cpu.arch";
        owner = "nixcpu.arch";
        opt = r.cpu.arch;
      }
      {
        path = "resources.cpu.microarch";
        owner = "nixcpu.microarch";
        opt = r.cpu.microarch;
      }
      {
        path = "resources.cpu.cores";
        owner = "nixcpu.cores";
        opt = r.cpu.cores;
      }
      {
        path = "resources.cpu.threads";
        owner = "nixcpu.threads";
        opt = r.cpu.threads;
      }
      {
        path = "resources.cpu.coreTypes";
        owner = "nixcpu.coreTypes";
        opt = r.cpu.coreTypes;
      }
      {
        path = "resources.cpu.scheduler";
        owner = "nixcpu.scheduler";
        opt = r.cpu.scheduler;
      }
      {
        path = "resources.ram.totalMiB";
        owner = "nixram.hardware.totalMiB";
        opt = r.ram.totalMiB;
      }
      {
        path = "resources.gpu";
        owner = "nixgpu.stableDevicePaths.devices";
        opt = r.gpu;
      }
      {
        path = "resources.audio";
        owner = "nixaudio.fabric.catalogue";
        opt = r.audio;
      }
      {
        path = "resources.storage.disks";
        owner = "nixstorage.disks";
        opt = r.storage.disks;
      }
      {
        path = "resources.net";
        owner = "nixnet.interfaces";
        opt = r.net;
      }
    ]
  );
in
{
  inherit
    ramViolations
    cpuViolations
    ramCeilingUnresolved
    cpuCeilingUnresolved
    hardReserveViolations
    incoherentFloors
    gpuConflicts
    microarchMismatch
    archUnresolved
    overriddenMirrors
    ;
}
