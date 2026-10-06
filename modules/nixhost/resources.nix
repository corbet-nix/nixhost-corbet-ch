# SPDX-License-Identifier: MIT OR Apache-2.0
# Level 1: the machine itself, every field a read-only mirror of the domain repo that owns
# the fact. Mirror defaults read through the probes in `./probes.nix` (same values the
# assertions use, recomputed here from this fragment's own `config`).
{ config, lib, ... }:

with lib;

let
  probes = import ./probes.nix { inherit config lib; };
in
{
  options.nixhost = {
    # ── LEVEL 1: THE MACHINE ITSELF -- AND EVERY FIELD OF IT A MIRROR ────────────────────────
    #
    # Not one option below is settable on a host. Each is `readOnly` with its default read
    # defensively out of the repository that owns the fact, so "what CPU does this host have" has
    # exactly one answer at exactly one address, and this path is a second WAY IN to that answer
    # rather than a second copy of it. See this file's header for the full argument, including why
    # two of these need an assertion the rest do not.
    resources = {
      # ── CPU: field for field, nixcpu's own `options.nixcpu` ─────────────────────────────────
      #
      # nixcpu is the sole owner of CPU topology as a fact; this module has no business being a
      # second place a P/E split (`coreTypes`, below) can be typed.
      #
      # ⚠ THE TYPES HERE ARE DELIBERATELY LOOSER THAN AT THE OWNER. `arch` is `nullOr str` where
      # nixcpu closes it to a two-member enum, and `microarch` is `nullOr str` where nixcpu closes
      # it to its own `lib/catalogue.nix` keys. That is not laziness: a mirror that restates the
      # owner's catalogue owns a second copy of that catalogue, and the day nixcpu's grows a member
      # -- a third instruction-set family, a fifth psABI level -- the mirror would REJECT a value
      # its owner had already accepted, failing this repo's build over a fact that is none of its
      # business. The constraints kept are only the ones this module's own arithmetic depends on:
      # `cores`/`threads` (and `ram.totalMiB`) stay `ints.positive`, because a zero or negative
      # ceiling would make the comparisons below meaningless rather than merely unfamiliar.
      cpu = {
        arch = mkOption {
          type = types.nullOr types.str;
          readOnly = true;
          default = probes.archProbe.value;
          example = "x86_64";
          description = ''
            A read-only MIRROR of `config.nixcpu.arch`: this host's actual instruction-set
            family. `null` when that fact does not resolve -- nixcpu not imported (a supported
            state: nixhost is adoptable on its own), or imported without `arch` stated.

            It is one half of the `microarch` consistency check below, which is why an unresolved
            `arch` is not silently tolerated the moment a `microarch` exists to check against it
            (see that option, and this module's own `archUnresolved` assertion).
          '';
        };

        microarch = mkOption {
          type = types.nullOr types.str;
          readOnly = true;
          default = probes.microarchProbe.value;
          example = "x86_64-v3";
          description = ''
            A read-only MIRROR of `config.nixcpu.microarch`: the microarchitecture/psABI level
            this host's kernel is actually built for. `null` when no such level is tracked, which
            is a real answer rather than a placeholder -- a stock distribution kernel has nothing
            to say here.

            When set, it is checked against `arch` above: an x86_64 psABI string
            (`x86_64`/`x86_64-v1`..`-v4`) declared while `arch = "aarch64"`, or the mirror-image
            ARM-family string declared while `arch = "x86_64"`, fails the build. That check is not
            redundant with nixcpu's own arch/microarch assertion -- nixcpu's runs only when
            `nixcpu.enable` is true, while the facts resolve regardless, so a host that states
            them purely for something else to read is checked HERE and nowhere else. See
            `microarchMismatch` above for the full reasoning.
          '';
        };

        cores = mkOption {
          type = types.nullOr types.ints.positive;
          readOnly = true;
          default = probes.coresProbe.value;
          example = 16;
          description = ''
            A read-only MIRROR of `config.nixcpu.cores`: physical cores actually installed. This
            is the CEILING every environment's own `resources.cpu.quotaCores` is checked against
            below, in CORES.

            Being a ceiling is what makes this one of the two mirrors with an ASSERT-RESOLVED
            assertion attached (see this file's header). `null` here is not "a host with no core
            limit" -- there is no such machine -- it is a fact that never arrived, and every
            comparison against it silently passes. So the moment an environment on this host
            claims CPU, an unresolved value fails the build instead of quietly disabling the
            check. A host that declares no CPU claims is never asked for it.
          '';
        };

        threads = mkOption {
          type = types.nullOr types.ints.positive;
          readOnly = true;
          default = probes.threadsProbe.value;
          example = 32;
          description = ''
            A read-only MIRROR of `config.nixcpu.threads`: logical threads actually exposed
            (cores x SMT factor). Recorded as a distinct fact from `cores` on purpose: the
            oversubscription assertion below deliberately sums environment CPU quotas against
            `cores`, never `threads` -- a "24 cores" cgroup quota on a 16-core/32-thread host is
            oversubscribed by 8 real cores even though 24 is well under the 32 logical threads a
            naive check against `threads` would have allowed silently through.

            No ASSERT-RESOLVED assertion, unlike `cores`, and the difference is exactly the rule:
            nothing in this module divides against `threads`, so an absent value disables no check
            here. Whether a host is REQUIRED to state it at all is nixcpu's call, not this
            module's -- nixcpu declares it with no default and asserts `threads >= cores`, and a
            second copy of that requirement here would be the double declaration this whole
            change exists to remove.
          '';
        };

        coreTypes = mkOption {
          type = types.nullOr types.attrs;
          readOnly = true;
          default = probes.coreTypesProbe.value;
          example = literalExpression ''
            {
              performance = { cores = 4; threadsPerCore = 1; };
              efficiency  = { cores = 4; threadsPerCore = 1; };
            }
          '';
          description = ''
            A read-only MIRROR of `config.nixcpu.coreTypes`: the P-core/E-core split on a host
            whose cores are NOT interchangeable, or `null` (the common case) for a symmetric one.

            Mirrored OPAQUELY as `attrs`, deliberately, and for the same reason `storage.disks`
            is: nothing in this module reads inside it. The shape of a core-group split -- which
            groups exist, whether each carries a thread multiplier -- is nixcpu's to define and
            revise, and a submodule here that restated it would have to be revised in step with a
            repo this one takes no input on. What this option is for is making the fact
            ADDRESSABLE at `<name>.cpu.coreTypes`, not for policing it.

            Present at all only because the asymmetry was real: nixcpu owned this fact and this
            module had no path to it, so a consumer reading everything else about a host through
            `<name>.cpu.*` had to reach into a different namespace for this one field.
          '';
        };

        scheduler = mkOption {
          type = types.nullOr types.str;
          readOnly = true;
          default = probes.schedulerProbe.value;
          example = "bore";
          description = ''
            A read-only MIRROR of `config.nixcpu.scheduler`: the CPU scheduler variant this
            host's kernel actually runs -- CachyOS ships several (`bore`, `bmq`, ...) as distinct
            kernel packages rather than a runtime-tunable, so which one is running is otherwise
            recoverable only from the installed package name. `null` on a host where this is not
            a meaningful distinction.
          '';
        };
      };

      ram = {
        totalMiB = mkOption {
          type = types.nullOr types.ints.positive;
          readOnly = true;
          default = probes.ramTotalProbe.value;
          example = 131072;
          description = ''
            A read-only MIRROR of `config.nixram.hardware.totalMiB`: RAM actually installed, in
            MiB. Same unit on both sides of the mirror on purpose -- a conversion in a defensive
            read is a silent factor-of-1024 waiting to happen.

            This is the CEILING every environment's own `resources.ram.limitMiB` is checked
            against below, and therefore the second of the two mirrors carrying an ASSERT-RESOLVED
            assertion: an unresolved total does not loosen the oversubscription check, it deletes
            it, since every claim then "fits". So an environment declaring a RAM claim on a host
            whose total never resolved fails the build. A host with no RAM claims is never asked.

            Note the asymmetry with nixram's side of the mirror, which is deliberate on both
            ends: nixram defaults this to `null` and requires it of nobody, because its own
            zram/oomd/sysctl policy is driven entirely by a chosen level bucket and never by a
            literal RAM number. The requirement is not a property of the fact, it is a property of
            what a particular consumer does with it -- so it belongs here, at the read site that
            actually divides against it, and only when something does.
          '';
        };
      };

      gpu = mkOption {
        type = types.attrs;
        readOnly = true;
        default = probes.gpuProbe.value;
        description = ''
          A read-only MIRROR of `config.nixgpu.stableDevicePaths.devices` (see nixgpu's own
          `modules/stable-device-paths/options.nix`): the GPUs -- and GPU-shaped devices, a
          BMC/IPMI framebuffer included -- this host actually has, keyed by a short stable name.
          Empty when nixgpu is not imported here, or when it is and the inventory is genuinely
          empty; unlike a missing core count, an empty device table is a legitimate state (a host
          with no card in it) and so needs no ASSERT-RESOLVED companion.

          The key is the load-bearing part, and it is ALL this module needs: it is the same name
          `environments.<name>.resources.gpu.<name>.access` claims against, so a claim and a
          device are provably talking about one piece of silicon rather than two
          independently-spelled strings that happen to agree today.

          ⚠ MIRRORED OPAQUELY (`types.attrs`), and that is a decision, not an oversight. This
          module used to declare a `vendor`/`pciId`/`vramMiB` submodule here, with an assertion
          that read all three -- an assertion whose only job was to force the fields of this
          module's OWN required submodule to be read. Once the table belongs to nixgpu, both the
          submodule and that assertion are the wrong side of the boundary: nixgpu declares those
          three fields as required and enforces them itself, and a copy of its field names here
          would make this repo fail to evaluate the day nixgpu adds a fourth or renames one. So
          what was checked here is checked at the owner, and what is left here is the name -- which
          is the only thing the claim/conflict arithmetic below ever reads. Nothing in this module
          divides against `vramMiB`: an environment's GPU claim is an access STANCE
          (`none`/`shared`/`exclusive`), never a MiB quantity, so there is no VRAM ceiling to lose
          by not knowing the number. Whether a claim naming a device the inventory does not
          contain should itself be an error is a real open question, deliberately not answered
          here -- see `experiments/README.md`.
        '';
      };

      audio = mkOption {
        type = types.attrs;
        readOnly = true;
        default = probes.audioProbe.value;
        description = ''
          A read-only MIRROR of `config.nixaudio.fabric.catalogue` (see nixaudio's own fabric
          module): every sink this host's audio fabric has enumerated, keyed by a short stable
          name -- its own devices AND every peer's, mirrored in as ordinary local PipeWire nodes,
          which is what turns an otherwise-normal local mixer into a cross-host router (see
          `knowledge/hosts/shared/workstation-story.md` §7c). Each entry carries
          `origin`/`peer`/`device`/`description`/`known`, per nixaudio's own catalogue submodule.
          Empty when nixaudio's fabric is not imported here, or when it is and nothing has been
          catalogued yet; like `gpu` above, an empty catalogue is a legitimate state (a host with
          no sinks reachable yet) and needs no ASSERT-RESOLVED companion.

          ⚠ MIRRORED OPAQUELY (`types.attrs`), same reasoning as `gpu`: the shape of a catalogue
          entry is nixaudio's to define and revise, and a submodule here restating
          `origin`/`peer`/`device`/`description`/`known` would have to be revised in lockstep with
          a repo this one takes no input on.

          ⚠ NOT `config.nixaudio.resolvedDevices` -- a real, separate, existing nixaudio option
          (each of its entries carries its own `.source = "usb" | "explicit"`) that answers a
          DIFFERENT question: which local devices need a permission/udev rule, not which sinks
          exist and are reachable. Mirroring the wrong one here would silently answer "what can
          this host route audio to" with "what does this host grant realtime access to" -- two
          questions that happen to share a keyed-attrset shape and nothing else. `resolvedDevices`
          stays nixaudio's alone to read; this module has no use for it and mirrors nothing it
          does not itself need to answer a fact about the machine.

          ⚠ NO ACCESS CLAIM SHAPE HERE, DELIBERATELY -- the one place this option does NOT repeat
          `resources.gpu`'s own template, and worth stating plainly because the next reader will
          otherwise assume the symmetry. `environments.<name>.resources.gpu.<name>.access` exists
          because DRM master is single-owner IN THE KERNEL: a second claimant gets `EBUSY`, so
          `"exclusive"` models a real, enforceable constraint the hardware itself has. A PipeWire
          sink has no such constraint -- it is DESIGNED to fan out to arbitrarily many streams
          through a mixer, all summed, all at once (`3a` in the workstation story: "I output where
          my ears are and all the inputs are added together"). What audio actually contends over is
          DEFAULT SELECTION -- a guess about where the human is currently listening -- which is
          live-graph STATE, decided at connection time and changed by the moment, never
          Nix-declared config (workstation story §7c's own table: "where this stream goes right
          now" is the one row owned by "the live graph", not by nixaudio's declared half). There is
          therefore no ceiling or exclusivity for an environment to claim here, and adding an
          `access` enum to mirror `resources.gpu`'s shape would model a contention the hardware
          does not have.
        '';
      };

      storage = {
        disks = mkOption {
          type = types.attrs;
          readOnly = true;
          default = probes.disksProbe.value;
          description = ''
            A read-only MIRROR of `config.nixstorage.disks` (see nixstorage's own
            `modules/disks.nix`), reached through this host's own namespace so
            `<name>.storage.disks.<diskName>` is a real path in this family's graph without a
            second, independently-maintained copy of the disk table existing here. Read
            defensively (`config.nixstorage.disks or { }`, the same idiom nixboot uses for
            `nixstorage.layout`): a host that imports nixhost without nixstorage simply sees an
            empty table here, never an error. nixhost never adds a flake input on nixstorage to
            get this -- see this file's header on what it refuses to own -- so this option
            exists ONLY to make an already-declared-elsewhere fact addressable at this path; it
            is never a place to declare a disk directly, hence `readOnly`.

            This was the first mirror in this module and is the template every other one above
            follows, `types.attrs` included: the shape of a disk is nixstorage's to define.
          '';
        };
      };

      net = mkOption {
        type = types.attrs;
        readOnly = true;
        default = probes.netProbe.value;
        description = ''
          A read-only MIRROR of `config.nixnet.interfaces` (see nixnet's own `modules/core.nix`):
          the network interfaces this host actually has, keyed by a short stable name, each
          carrying whatever nixnet says an interface carries -- today a MAC and a role-keyed
          address map. Empty when nixnet is not imported here.

          Mirrored opaquely for the same reason as `gpu` and `storage.disks`: nothing in this
          module reads inside an interface entry. Note the path asymmetry -- nixnet calls this
          `nixnet.interfaces`, not `nixnet.resources.net` -- which is exactly right and worth
          stating: a mirror reads the owner at the owner's own address and re-exposes it at this
          namespace's address, and demanding the two paths match would be this repo dictating
          another repo's option layout for its own convenience.
        '';
      };
    };
  };
}
