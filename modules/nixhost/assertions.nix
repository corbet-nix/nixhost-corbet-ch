# SPDX-License-Identifier: MIT OR Apache-2.0
# The build refusals: `config.warnings` plus every `config.assertions` entry. Reads the
# probes from `./probes.nix` and the arithmetic from `./budgets.nix`, recomputed here from
# this fragment's own `config`/`options` -- the same inputs, so the same values.
{
  config,
  options,
  lib,
  ...
}:

with lib;

let
  cfg = config.nixhost;
  probes = import ./probes.nix { inherit config lib; };
  budgets = import ./budgets.nix { inherit cfg options lib; };
in
{
  # The eight non-ceiling mirrors' own report, from `extraFactWarnings` (`probes.nix`): a rename or a
  # rejected value inside `nixcpu.threads`/`microarch`/`coreTypes`/`scheduler` or `nixgpu`/
  # `nixstorage`/`nixnet`/`nixaudio`'s own tables, on a host where that domain genuinely IS
  # composed. Warnings, deliberately, never assertions -- these eight have no ceiling arithmetic
  # behind them (see its own comment in `probes.nix`), so nothing here has enough at stake
  # to fail a build over; the point is only that an operator who never watches for it now has
  # something to see.
  config.warnings = probes.extraFactWarnings;

  config.assertions = [
    # Forces `name` to actually be read (see its own option description for why a default
    # would defeat the point), and rejects the one value that would still type-check as `str`
    # while being exactly as useless as leaving it unset: the empty string.
    {
      assertion = cfg.name != "";
      message = ''
        nixhost.name is unset (or empty). This is the namespace root every fact about this
        host hangs off -- see this module's own header. There is no safe default: state the
        real hostname explicitly.
      '';
    }

    # `stance.class` and `stance.role` are `nullOr str`, so `""` type-checks -- and `""` is
    # strictly WORSE than `null` here, which is why it gets its own assertion rather than being
    # left to the type. A consumer asking `class != null` sees a host that HAS a class; a
    # consumer asking `class == "tiny"` sees one that does not match. So an empty string reads
    # as "declared" to one branch and "absent" to the other, and the two disagree silently and
    # permanently. `null` at least means the same thing to every reader.
    {
      assertion = cfg.stance.class != "";
      message = ''
        nixhost.stance.class is the empty string. Use `null` to mean "not tracked for this
        host" -- `""` is not a weaker version of that, it is a value that reads as SET to a
        null-check and as UNSET to any comparison, so two consumers of the same fact will
        disagree about it and neither will error.
      '';
    }

    {
      assertion = cfg.stance.role != "";
      message = ''
        nixhost.stance.role is the empty string. Use `null` to mean "not tracked for this
        host" -- see `stance.class`'s own assertion for why `""` is worse than absent rather
        than equivalent to it.
      '';
    }

    # Silent whenever `microarch` is null, whenever `arch` is null (the assertion below covers
    # that case with a message that can actually say what to do about it), and whenever the two
    # genuinely belong to the same family.
    {
      assertion = !budgets.microarchMismatch;
      message = ''
        nixhost.resources.cpu.microarch = "${toString cfg.resources.cpu.microarch}" does not
        match nixhost.resources.cpu.arch = "${toString cfg.resources.cpu.arch}". An x86_64 psABI
        level declared on an aarch64 host (or the reverse) is a typo surviving a copy-paste
        between two hosts' configs, not a real configuration -- both fields still type-check as
        plain strings, which is exactly why nothing but this check would ever catch it. Both
        values are mirrors of nixcpu's own `arch`/`microarch`, so the fix belongs there.
      '';
    }

    # ── MIRROR + ASSERT-RESOLVED: the three checks that refuse to guard nothing ─────────────
    #
    # Each of the three fires ONLY when something on this host actually depends on the missing
    # fact, and that condition is the entire design. It is what keeps nixhost adoptable by a host
    # that owns none of the domains it mirrors -- every mirror resolves to `null`/`{ }` there and
    # nothing errors -- while making it impossible for that same host to ASK for a check and be
    # handed silence instead.
    #
    # ALL THREE WAYS A FACT CAN FAIL TO ARRIVE end up here as one message, because `probeFact`'s
    # own `state == "unresolved"` collapses them (see `lib/facts.nix`'s header): the domain is
    # not imported, the domain is imported but the fact was never stated, or the owner rejected
    # the value it was given. Each message below therefore names all three and says how to tell
    # them apart -- evaluate the owner's own option -- rather than asserting the most likely one
    # and misdiagnosing the other two.
    {
      assertion = !budgets.ramCeilingUnresolved;
      message = ''
        nixhost: an environment on this host declares `resources.ram.limitMiB`, but
        nixhost.resources.ram.totalMiB did not resolve. That option is a read-only MIRROR of
        `config.nixram.hardware.totalMiB`, so one of three things is true: nixram is not imported
        on this host, it is imported and `hardware.totalMiB` was never set, or the value it was
        given was rejected by nixram's own type. Evaluate `config.nixram.hardware.totalMiB`
        directly to see which.

        This is not a relaxed check, it is an absent one: the RAM oversubscription assertion is a
        comparison against that total, so with no total every claim "fits" and the check passes
        while checking nothing. Set `nixram.hardware.totalMiB`, or drop the environment's RAM
        claim -- an environment with no `ram.limitMiB` makes no bounded claim and needs no
        ceiling.
      '';
    }

    {
      assertion = !budgets.cpuCeilingUnresolved;
      message = ''
        nixhost: an environment on this host declares `resources.cpu.quotaCores`, but
        nixhost.resources.cpu.cores did not resolve. That option is a read-only MIRROR of
        `config.nixcpu.cores` -- nixcpu not imported, imported with `cores` never set, or set to a
        value nixcpu's own type rejected; evaluate `config.nixcpu.cores` to see which.

        Same consequence as the RAM case above: the CPU oversubscription assertion divides
        against physical cores, so with no core count every quota "fits". Set `nixcpu.cores`, or
        drop the environment's CPU quota.
      '';
    }

    {
      assertion = !budgets.archUnresolved;
      message = ''
        nixhost.resources.cpu.microarch = "${toString cfg.resources.cpu.microarch}" is declared,
        but nixhost.resources.cpu.arch did not resolve -- and the microarch check above is a
        comparison of the two, so it has nothing to compare and would report a clean result for a
        host whose CPU facts were never cross-checked at all.

        Both are mirrors of nixcpu, so this state means nixcpu carries a microarch without an arch
        -- something nixcpu itself only refuses when `nixcpu.enable` is true, which is exactly why
        the fact-only host needs this check. Set `nixcpu.arch`.
      '';
    }

    # ── THE OTHER HALF OF "EXACTLY ONE SPOT": a mirror declared on the host ─────────────────
    #
    # Not an assert-resolved check -- the opposite. Above, a fact that never arrived; here, a fact
    # that arrived twice. See `budgets.overriddenMirrors` above for why this is asked eagerly rather than
    # left to the read-time `readOnly` failure the module system would produce on its own.
    {
      assertion = budgets.overriddenMirrors == [ ];
      message = ''
        nixhost: ${toString (length budgets.overriddenMirrors)} level-1 resource(s) are declared on this
        host, but every one of them is a read-only MIRROR of the domain that owns the fact:

        ${concatStringsSep "\n          " (
          map (m: "nixhost.${m.path} -> declare it at `${m.owner}` instead") budgets.overriddenMirrors
        )}

        This is the one rule the level-1 half of this module exists to enforce: a hardware fact
        lives at exactly ONE address. A second copy here would not be redundancy, it would be two
        numbers that agree today and disagree the day the hardware changes, with nothing comparing
        them. Move the value to the option named above -- nixhost will read it back at this path
        unchanged.
      '';
    }

    # The arithmetic this whole repo exists to make possible, now applied at EVERY level of the
    # tree rather than only at the host: do the environments standing on a node claim more than
    # that node itself has? A single sum against the host total would pass a container claiming
    # 16 GiB inside a VM capped at 8 GiB, because the host has 128 GiB -- and that container is
    # over-committed regardless of what the host has.
    {
      assertion = budgets.ramViolations == [ ];
      message = ''
        nixhost: RAM over-committed at ${toString (length budgets.ramViolations)} level(s) of the
        environment tree:

        ${concatStringsSep "\n          " budgets.ramViolations}

        Each line compares one node's children against THAT NODE's own ceiling, not the host's
        -- a guest cannot hand out more than it was given, however much the machine underneath
        has. Environments with no declared `ram.limitMiB` are excluded from these sums (an
        unlimited claim is not a bounded one to check), so the real oversubscription is at
        least this large. Lower a claim, raise the parent's limit, or add RAM.
      '';
    }

    # Hard floors, same walk again. Separate from the cap check above because the two failures
    # are not the same problem: exceeding a cap over-allocates memory the kernel can reclaim or
    # throttle its way out of, while over-promising `memory.min` is a guarantee it cannot
    # partially honour and resolves by killing something.
    {
      assertion = budgets.hardReserveViolations == [ ];
      message = ''
        nixhost: RAM hard-reserved beyond capacity at ${toString (length budgets.hardReserveViolations)} level(s)
        of the environment tree:

        ${concatStringsSep "\n          " budgets.hardReserveViolations}

        `hardReserveMiB` renders to `memory.min`: memory the kernel must NEVER reclaim from that
        environment. Two siblings each guaranteed more than exists between them is a promise one
        of them will not receive, and the kernel does not resolve that by sharing -- it OOMs.

        Unlike `limitMiB`, a null reservation is simply zero here rather than "unlimited": an
        environment that reserves nothing takes nothing off the table, so these sums are complete
        rather than a lower bound. Lower a reservation, or move it to `reserveMiB` if what was
        meant is "prefer to keep this" rather than "never take this".
      '';
    }

    # A single environment contradicting ITSELF, which neither sum above can see: both look
    # across siblings, and these are all one node's own fields disagreeing.
    {
      assertion = budgets.incoherentFloors == [ ];
      message = ''
        nixhost: ${toString (length budgets.incoherentFloors)} environment(s) declare a floor that
        contradicts their own other values:

        ${concatStringsSep "\n          " budgets.incoherentFloors}

        These are not oversubscription -- no sibling is involved. Each is one environment whose
        own three RAM numbers cannot all be true at once, which is the shape a host declaration
        copy-pasted from a differently-sized machine produces when one of the three was updated
        and the others were not.
      '';
    }

    # Same walk, CPU cores -- never threads. See `resources.cpu.threads`'s own description for
    # why summing against threads would silently permit real oversubscription.
    {
      assertion = budgets.cpuViolations == [ ];
      message = ''
        nixhost: CPU over-committed at ${toString (length budgets.cpuViolations)} level(s) of the
        environment tree:

        ${concatStringsSep "\n          " budgets.cpuViolations}

        Checked against physical CORES at the host and against a nested environment's own
        `cpu.quotaCores` below it, deliberately never the higher `threads` figure -- SMT adds
        schedulable slots, not execution capacity, so quoting against threads over-commits by
        up to 2x while looking fine. Environments with no declared quota are excluded.
      '';
    }
  ]
  # One assertion per GPU device that more than one environment claims where at least one
  # claim is "exclusive" -- see `budgets.gpuConflicts`' own definition above for the exact rule.
  ++ mapAttrsToList (gpuName: claims: {
    assertion = false;
    message = ''
      nixhost.environments: GPU "${gpuName}" is claimed by more than one environment, and at
      least one claim is "exclusive": ${concatStringsSep ", " (map (c: "${c.env}=${c.access}") claims)}.
      An exclusive claim next to ANY other claim on the same device -- including a second
      exclusive claim -- is a conflict this module refuses to resolve by precedence: whichever
      environment actually loses that race at runtime does so silently, discovered only when
      its workload behaves as if the device were never there. Change every claim but one to
      "none", or reduce every remaining claim to "shared" if genuine co-residency is intended.
    '';
  }) budgets.gpuConflicts;

  # No GPU device-completeness assertion here, deliberately: `resources.gpu` is an opaque mirror of
  # `nixgpu.stableDevicePaths.devices`, which declares `vendor`/`pciId`/`vramMiB` as required and
  # enforces them itself, at the one place that also knows what a fourth field would mean. A copy
  # of that check here would fail this repo's build the day nixgpu renames or adds a field to a
  # table it does not own -- see `resources.gpu`'s own description.
}
