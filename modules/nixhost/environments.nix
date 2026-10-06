# SPDX-License-Identifier: MIT OR Apache-2.0
# Level 2: the environment envelope types plus `options.nixhost.environments` -- the seam
# between this module and the substrate repos that build a second-level entity. This module
# declares that an environment EXISTS, what KIND it is, and what ENVELOPE it may claim; a
# substrate repo reads its own slice and builds the thing.
{ lib, ... }:

with lib;

let
  # A quantity that must be strictly positive, and may be fractional -- the shape a CPU quota
  # claim actually needs (podman and cgroup quotas are routinely expressed as e.g. 1.5 cores),
  # which no single `types.ints.*` helper covers on its own.
  positiveNumber = types.addCheck (types.either types.int types.float) (x: x > 0);

  # ── Level 2: one environment's stance on one named GPU ─────────────────────────────────────
  gpuClaimSubmodule = types.submodule {
    options = {
      access = mkOption {
        type = types.enum [
          "none"
          "shared"
          "exclusive"
        ];
        default = "none";
        description = ''
          What this environment is allowed to do with the identically-named
          `resources.gpu.<name>` entry: `"none"` (the default -- claiming nothing is always
          safe and never conflicts with anything), `"shared"` (this environment co-resides with
          any number of other `"shared"` claimants), or `"exclusive"` (no other environment may
          claim this device at all, in ANY access mode). Two environments both claiming the
          same device -- one `"exclusive"`, the other anything else -- is asserted below as a
          hard conflict, never resolved by precedence: an exclusive claim that silently loses to
          a scheduling decision is worse than a build failure that says so up front.
        '';
      };
    };
  };

  # ── Level 2: one environment standing on this host ─────────────────────────────────────────
  environmentSubmodule = types.submodule {
    options = {
      kind = mkOption {
        type = types.enum [
          "k3s"
          "vm"
          "podman"
          "lxc"
          "native"
        ];
        example = "k3s";
        description = ''
          What kind of environment this is. Required, with no default: an environment this
          module cannot classify is one whose resource claims cannot be reasoned about at all
          -- there is no safe generic guess between "a whole VM" and "one podman container"
          that would not misrepresent the claim to whoever reads this table next.

          Each member of this enum has exactly one implementing repository, and this option is
          the seam between them: `k3s`, `vm`, `podman` and `lxc` are four different mechanisms
          -- a cluster with a control plane, hardware emulation, an OCI runtime, a system
          container -- that share a DECLARATION and share almost no code. Adding a member here
          is how a new substrate becomes a first-class peer of the others.

          `native` is the exception to that one-repo-per-member pattern, and exists because the
          four above all describe a substrate that CONTAINS something, which left no way to say
          "this claim belongs to processes running directly on the metal". A desktop session, a
          compositor, a build daemon -- anything in the host's own cgroup hierarchy rather than
          inside a container, VM or cluster -- had no address here at all, so the one tenant on a
          mixed host that is NOT a substrate was the one tenant that could not be declared, and
          its resource claims silently did not exist for the arithmetic below.

          A `native` environment is a real claimant and is summed like any other. What it does
          not have is a substrate to project further: `environments` beneath it is available (the
          submodule is recursive) but expected to stay empty, because a process on the metal
          contains nothing. Nothing enforces that -- an empty branch of a recursive type costs
          nothing and inventing a special case to forbid it would be more machinery than the
          thing it prevents.
        '';
      };

      resources = {
        ram = {
          limitMiB = mkOption {
            type = types.nullOr types.ints.positive;
            default = null;
            example = 102400;
            description = ''
              This environment's own RAM ceiling, or `null` (the default) for an environment
              that claims no enforced limit at all -- a podman container run with no `-m` flag,
              say. `null` is excluded from the oversubscription sum below entirely, on purpose:
              an unlimited environment makes no claim to check against the host total, and
              treating an absent limit as zero would silently let every OTHER environment's
              claims run right up to the host's full total as if this one used nothing, which
              is the opposite of conservative.
            '';
          };
          # ── FLOORS, not ceilings ──────────────────────────────────────────────────────────
          #
          # `limitMiB` above is a CAP: the most this environment may use. These two are the
          # opposite question -- the least it must keep -- and they are what a host with no caps
          # anywhere can still state. That case is not hypothetical: on a mixed host where the
          # cluster and the container are both uncapped, every claim is null, the sum is empty and
          # the ceiling check has nothing to bite on, yet the interesting question ("does the
          # desktop keep enough to stay usable while a batch job runs?") is still live.
          #
          # Two fields rather than one ordinal, because the kernel makes two different PROMISES and
          # collapsing them loses the distinction that matters under pressure:
          #
          #   reserveMiB      -> memory.low   soft. Reclaimed only after everything unprotected
          #                                   has been. Best-effort, and deliberately
          #                                   over-subscribable (see the assertions: these are NOT
          #                                   summed) -- several tenants may each prefer to keep
          #                                   8 GiB on a 12 GiB host, and the kernel resolves that
          #                                   proportionally rather than failing.
          #   hardReserveMiB  -> memory.min   hard. Never reclaimed. The kernel would sooner OOM
          #                                   than take it, which is exactly why these ARE summed
          #                                   strictly: memory promised twice is a promise the
          #                                   kernel cannot keep, and it discovers that at 3am.
          #
          # Bottom-up by construction: each tenant states its own floor in its own file, knowing
          # nothing about its siblings or the host total, and the check aggregates upward. Nothing
          # here divides a budget.
          reserveMiB = mkOption {
            type = types.nullOr types.ints.positive;
            default = null;
            example = 4096;
            description = ''
              Soft floor -- the RAM this environment should keep before anything else is
              reclaimed from it. Renders to `memory.low`. `null` (the default) means no
              preference, which is not the same as zero: an environment with no floor is simply
              reclaimed from in the ordinary order rather than last.

              NOT summed against the parent ceiling, deliberately. A soft floor is a preference
              the kernel honours proportionally under pressure and can always walk back, so
              several environments preferring to keep more than the host has between them is a
              legitimate configuration, not a contradiction -- unlike `hardReserveMiB`.
            '';
          };

          hardReserveMiB = mkOption {
            type = types.nullOr types.ints.positive;
            default = null;
            example = 2048;
            description = ''
              Hard floor -- RAM the kernel must never reclaim from this environment. Renders to
              `memory.min`. Use sparingly: it is memory taken off the table for every other
              tenant whether or not this one is using it, and an environment holding a hard
              floor it does not need starves its neighbours invisibly.

              SUMMED STRICTLY against the parent's ceiling, unlike both `limitMiB` (where null
              means unlimited and is excluded) and `reserveMiB` (where over-subscription is
              legitimate). The asymmetry is the kernel's, not this module's: `memory.min` is a
              promise that cannot be partially kept, so two siblings hard-reserving 64 GiB each
              on a 96 GiB host have already made a promise one of them will not receive, and the
              only question left is whether the build says so or the OOM killer does.
            '';
          };
        };

        cpu = {
          quotaCores = mkOption {
            type = types.nullOr positiveNumber;
            default = null;
            example = 24;
            description = ''
              This environment's own CPU ceiling, in CORES (not threads -- see
              `resources.cpu.cores`'s own description for why the distinction is load-bearing),
              fractional values allowed (a cgroup quota of 1.5 cores is a real, common shape).
              `null` (the default) means no enforced ceiling; excluded from the
              oversubscription sum below for the same reason `ram.limitMiB`'s absence is: an
              unlimited environment makes no claim, and defaulting it to zero would understate
              every other environment's real contention for the same cores.
            '';
          };
        };

        gpu = mkOption {
          type = types.attrsOf gpuClaimSubmodule;
          default = { };
          description = ''
            This environment's stance on zero or more of the host's `resources.gpu.<name>`
            devices, keyed by the SAME name as that table -- see this file's own header for why
            a GPU has two parents and the name has to agree for the conflict check below to
            mean anything. An environment with no entry here makes no claim on any GPU at all,
            equivalent to every device defaulting to `"none"`.

            ⚠ GPU NAMES ARE HOST-SCOPED AT EVERY DEPTH, including inside a nested environment.
            `host.vm.container.gpu.rx6800` is physically the SAME card as `host.gpu.rx6800` --
            passing a device through to a guest does not mint a new one. So the conflict check
            below flattens claims across the WHOLE tree, not one level of it: without that, a VM
            claiming a card `exclusive` and a container three levels down claiming it `shared`
            would never be detected, and exactly one of those two promises is a lie.
          '';
        };
      };

      # ── The recursion. An environment may itself host environments. ─────────────────────────
      #
      # Nesting is not a nicety, it is what the namespace actually describes. Bare metal is
      # `host.gpu.app`; a container inside a VM is `host.vm.container.gpu.app`. The path is as
      # long as the nesting is deep, and capping it at one level would make the model unable to
      # state the ordinary case of a VM that runs containers.
      #
      # This is a SELF-REFERENTIAL type, and it terminates because Nix is lazy: an option's
      # `type` is only forced when something actually reads that deep, so the definition may
      # name itself without recursing at evaluation time.
      #
      # The consequence for every check below: an envelope is a projection of its IMMEDIATE
      # PARENT, never of the host. A container inside a VM capped at 8 GiB cannot claim 16 GiB
      # however much the host has, so the arithmetic is a walk that compares each node against
      # its own parent -- not a single sum against the top-level total.
      environments = mkOption {
        type = types.attrsOf environmentSubmodule;
        default = { };
        description = ''
          Environments standing on THIS environment, same shape as the host's own
          `environments` -- a VM that runs podman containers, a k3s node inside a VM.

          Empty (the default) for a leaf. What breaks without it: the namespace could not
          express `host.vm.container.gpu.app` at all, and a container's claim would have to be
          declared as though it stood directly on the host -- which would check it against the
          wrong ceiling and let a guest over-claim its own parent silently.
        '';
      };
    };
  };
in
{
  options.nixhost = {
    environments = mkOption {
      type = types.attrsOf environmentSubmodule;
      default = { };
      description = ''
        Every environment standing on this host -- a k3s node, a VM, a podman container -- each
        one a PROJECTION of `resources` above, never the same object: an environment's own
        `resources` block is an independent CLAIM this module checks for consistency against
        the level-1 total, not a reference to it. Empty (the default) for a bare host with
        nothing standing on it yet.
      '';
    };
  };
}
