# nixhost

`nixhost` is the namespace-root repository of the `nix*` fleet. It gives one machine a single
declared name (`nixhost.name`) and exposes every hardware fact about it at one address under
`nixhost.resources`, then declares the environments that stand on that machine (a k3s node, a VM,
a podman container, an LXC container, or a native workload) and checks whether the resources those
environments claim fit inside what the machine actually has. It is pure typed data and assertions:
no packages, no systemd units, no `pkgs` argument, nothing that runs.

The hardware facts themselves belong to the repositories that own them. `nixhost` mirrors those
facts read-only through `lib.probeFact`, and adds the over-subscription arithmetic that no
single-domain repository performs.

## Naming

`nixhost.name` is treated as the first segment of every fact the module can state about a machine.
The module's own notes use that conceptual spelling:

```
host-a.cpu.cores
host-a.storage.disks.disk0
host-a.gpu.gpu0
host-a.k3s.gpu.gpu0
```

The real option paths are under `nixhost.*` and are listed in the tables below.

## Flake outputs

| Output | What it is |
|---|---|
| `nixosModules.nixhost`, `nixosModules.default` | `modules/nixhost.nix`, for a NixOS configuration. |
| `systemManagerModules.nixhost`, `systemManagerModules.default` | The same file, for `system-manager`. |
| `homeManagerModules.nixhost`, `homeManagerModules.default` | The same file, for a home-manager user session. |
| `darwinModules.nixhost`, `darwinModules.default` | The same file, offered for nix-darwin. No nix-darwin input or check is present in this repository. |
| `lib.assertHosts` | Cross-host checks over plain data; see below. |
| `lib.probeFact`, `lib.collectProbes` | Cross-namespace fact probing; see below. |
| `lib.nixParallelism` | Build/evaluation parallelism settings from a thread count; see below. |
| `lib.civilDate`, `lib.nixpkgsVersionSuffix` | Deterministic nixpkgs version suffix from `flake.lock` metadata; see below. |
| `nixosModules.timeZone`, `nixosModules.hostname`, `nixosModules.sshClientCiphers`, `nixosModules.nixpkgsLabel`, `nixosModules.logindFollowsBus` | Opt-in NixOS host-basics sibling modules; see below. |
| `systemManagerModules.timeZone`, `systemManagerModules.hostname`, `systemManagerModules.sshClientCiphers` | Opt-in system-manager host-basics sibling modules; see below. |
| `checks.<system>.eval-tests` | The evaluation-time test suite, for `x86_64-linux` and `aarch64-linux`. |
| `formatter.<system>` | `nixfmt-rfc-style`. |

The module file takes no `pkgs` argument and references no platform-specific option, so the same
file is exported under all four module attributes. Only NixOS and system-manager are exercised by
the backend-parity checks.

## Options

All options live under `nixhost`. Sources: `modules/nixhost/identity.nix`,
`modules/nixhost/resources.nix`, and `modules/nixhost/environments.nix`.

### Identity

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixhost.name` | `types.str` | required, no default | Namespace root; the name this host is addressed by. |
| `nixhost.stance.backend` | `types.enum [ "nixos" "system-manager" "nix-darwin" ]` | required, no default | Which backend loaded this module on this host. |
| `nixhost.stance.flavour` | `types.nullOr types.str` | `null` | Free-form appliance/distribution layer above the backend. |
| `nixhost.stance.provider` | `types.nullOr types.str` | `null` | Free-form description of where the host runs (bare metal, container, cloud VM). |
| `nixhost.stance.class` | `types.nullOr types.str` | `null` | Free-form capability tier of the host. A fact only; nothing is derived from it here. |
| `nixhost.stance.role` | `types.nullOr types.str` | `null` | Free-form statement of what the host is for. A fact only. |

### Level-1 resources

Every option in this table is `readOnly = true`: it is a mirror of a fact owned by another
repository, and setting it on a host is a build failure. The default is read through
`lib.probeFact`; an absent owner yields `null` (scalars) or `{ }` (tables).

| Option | Type | Default | Mirrors |
|---|---|---|---|
| `nixhost.resources.cpu.arch` | `types.nullOr types.str` | mirror; `null` when unresolved | `config.nixcpu.arch` |
| `nixhost.resources.cpu.microarch` | `types.nullOr types.str` | mirror; `null` when unresolved | `config.nixcpu.microarch` |
| `nixhost.resources.cpu.cores` | `types.nullOr types.ints.positive` | mirror; `null` when unresolved | `config.nixcpu.cores` |
| `nixhost.resources.cpu.threads` | `types.nullOr types.ints.positive` | mirror; `null` when unresolved | `config.nixcpu.threads` |
| `nixhost.resources.cpu.coreTypes` | `types.nullOr types.attrs` | mirror; `null` when unresolved | `config.nixcpu.coreTypes` |
| `nixhost.resources.cpu.scheduler` | `types.nullOr types.str` | mirror; `null` when unresolved | `config.nixcpu.scheduler` |
| `nixhost.resources.ram.totalMiB` | `types.nullOr types.ints.positive` | mirror; `null` when unresolved | `config.nixram.hardware.totalMiB` |
| `nixhost.resources.gpu` | `types.attrs` | mirror; `{ }` when unresolved | `config.nixgpu.stableDevicePaths.devices` |
| `nixhost.resources.audio` | `types.attrs` | mirror; `{ }` when unresolved | `config.nixaudio.fabric.catalogue` |
| `nixhost.resources.storage.disks` | `types.attrs` | mirror; `{ }` when unresolved | `config.nixstorage.disks` |
| `nixhost.resources.net` | `types.attrs` | mirror; `{ }` when unresolved | `config.nixnet.interfaces` |

### Environments

`nixhost.environments` is an attribute set of environment submodules keyed by the environment's
name. Each environment's `resources` block is an independent claim checked against the resources
of the node it stands on.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixhost.environments` | `types.attrsOf submodule` | `{ }` | The environments standing on this host. |
| `nixhost.environments.<name>.kind` | `types.enum [ "k3s" "vm" "podman" "lxc" "native" ]` | required, no default | What kind of environment this is. |
| `nixhost.environments.<name>.resources.ram.limitMiB` | `types.nullOr types.ints.positive` | `null` | Hard RAM ceiling claimed by this environment; `null` means no enforced limit. |
| `nixhost.environments.<name>.resources.ram.reserveMiB` | `types.nullOr types.ints.positive` | `null` | Soft RAM floor (renders to `memory.low`); not summed against the parent ceiling. |
| `nixhost.environments.<name>.resources.ram.hardReserveMiB` | `types.nullOr types.ints.positive` | `null` | Hard RAM floor (renders to `memory.min`); summed strictly against the parent ceiling. |
| `nixhost.environments.<name>.resources.cpu.quotaCores` | `types.nullOr (int or float, > 0)` | `null` | CPU ceiling claimed by this environment, in cores; fractional values allowed. |
| `nixhost.environments.<name>.resources.gpu` | `types.attrsOf submodule` | `{ }` | This environment's stance on zero or more host GPUs, keyed by the GPU inventory names. |
| `nixhost.environments.<name>.resources.gpu.<gpuName>.access` | `types.enum [ "none" "shared" "exclusive" ]` | `"none"` | What this environment may do with the identically named device. |
| `nixhost.environments.<name>.environments` | `types.attrsOf submodule` | `{ }` | Environments standing on this environment (the type is recursive). |

## Minimal usage

```nix
{
  inputs.nixhost.url = "git+https://git.corbet.ch/corbet-nix/nixhost-corbet-ch.git?allRefs=1";
  # The repositories that own the hardware facts are separate inputs; nixhost takes no flake
  # input on any of them.

  outputs = { self, nixpkgs, nixhost, ... }: {
    nixosConfigurations.host-a = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        nixhost.nixosModules.default

        # Import the owning repositories' modules here (nixcpu, nixram, nixgpu, ...), then state
        # the hardware facts at their owners. nixhost mirrors them read-only.
        {
          nixhost = {
            name = "host-a";
            stance.backend = "nixos";

            environments.cluster = {
              kind = "k3s";
              resources = {
                ram.limitMiB = 49152;
                cpu.quotaCores = 10;
                gpu.gpu0.access = "shared";
              };
            };
          };
        }
      ];
    };
  };
}
```

A fact is read back through the ordinary module-system path, for example
`self.nixosConfigurations.host-a.config.nixhost.resources.ram.totalMiB`.

## Integration with sibling `nix*` repositories

- **Flake inputs:** `nixpkgs` (`nixos-unstable`) and `system-manager` (numtide, with
  `system-manager.inputs.nixpkgs.follows = "nixpkgs"`). `system-manager` is used only so the
  checks can evaluate the module under that backend.
- **No input on a domain repository.** `nixcpu`, `nixram`, `nixgpu`, `nixnet`, `nixstorage` and
  `nixaudio` are read at evaluation time as ordinary options, never as flake inputs. A host may
  import `nixhost` while composing only some of those domains.
- **Repositories that take `nixhost` as an input:** `nixarch`, `nixciri`, `nixdesktop`, `nixgpu`,
  `nixlxc`, `nixmail`, `nixremote`, `nixrescue`, `nixscroll`, `nixstorage`, `nixvault`, `nixvm`.
- **The substrate seam.** `nixhost` declares that an environment exists, its `kind`, and its
  resource envelope. The repositories that build a second-level entity (k3s, VM, podman, LXC)
  read their own slice of `nixhost.environments` and build the thing; they do not declare a
  second resource envelope of their own.

## Validation performed by the module

`modules/nixhost/assertions.nix` contributes `config.warnings` and `config.assertions`.

Build-refusing assertions:

| Condition | What it rejects |
|---|---|
| `nixhost.name == ""` | An unset or empty namespace root. |
| `nixhost.stance.class == ""` | An empty class; `null` is the way to say "not tracked". |
| `nixhost.stance.role == ""` | An empty role; `null` is the way to say "not tracked". |
| `microarchMismatch` | An x86_64 psABI string declared on a non-`x86_64` host, or an ARM-family string on a non-`aarch64` host. |
| `ramCeilingUnresolved` | An environment declares `ram.limitMiB`, but `nixhost.resources.ram.totalMiB` did not resolve. |
| `cpuCeilingUnresolved` | An environment declares `cpu.quotaCores`, but `nixhost.resources.cpu.cores` did not resolve. |
| `archUnresolved` | `cpu.microarch` is set, but `cpu.arch` did not resolve. |
| `overriddenMirrors != [ ]` | A `readOnly` level-1 resource is defined on the host; the message names the owner option to use instead. |
| `ramViolations != [ ]` | The RAM claims of a node's children exceed that node's own RAM ceiling. |
| `hardReserveViolations != [ ]` | The `hardReserveMiB` values of a node's children exceed that node's own RAM ceiling. |
| `incoherentFloors != [ ]` | One environment's own RAM values contradict each other (`hardReserveMiB` above `limitMiB`, `reserveMiB` above `limitMiB`, or `hardReserveMiB` above `reserveMiB`). |
| `cpuViolations != [ ]` | The `quotaCores` claims of a node's children exceed that node's CPU ceiling, measured in cores, never threads. |
| GPU conflict (one assertion per device) | A device is claimed by more than one environment and at least one claim is `"exclusive"`. Claims are grouped across the whole environment tree, not one level. |

Non-fatal `config.warnings` are emitted by `lib.probeFact` when a domain is composed but a mirrored
leaf did not resolve (renamed, rejected by its own type, or required and left unset). The eight
non-ceiling mirrors (`microarch`, `threads`, `coreTypes`, `scheduler`, `gpu`, `storage.disks`,
`net`, `audio`) report this way unconditionally.

The checks walk the environment tree. Each node is compared against its immediate parent, never
against the host total, so a container inside a capped VM is checked against the VM's ceiling. A
`null` `limitMiB` or `quotaCores` is excluded from a sum rather than treated as zero. GPU device
names are host-scoped at every depth, so `host-a.gpu.gpu0` and a device passed into a nested
environment refer to the same card.

## `lib.assertHosts`: the cross-host half

`lib.assertHosts` is a plain function over plain data, not a module. It checks facts that no
per-host module can check, because the offending fact lives in another host's configuration.

```nix
assertHosts { hosts = { host-a = { ... }; host-b = { ... }; }; }
# => { ok; violations; message; }
```

The expected tree, with every field optional:

```nix
hosts.<slug>.resources = {
  storage.disks.<name> = { device = "/dev/disk/by-id/..."; };
  net.<name> = { lan = "..."; overlay = "..."; };
};
```

| Check | What it detects |
|---|---|
| `disk-claimed-once` | Two hosts claim the same disk `device` path. |
| `lan-address-unique` | Two hosts claim the same `lan` address. |
| `overlay-address-unique` | Two hosts claim the same `overlay` address. |

A host that declares only a slug produces no violations. Duplicate claims by the same slug are
counted once, so an intra-host duplicate is not reported as a cross-host collision.

## `lib.probeFact` and `lib.collectProbes`: the cross-namespace half

A defensive `config.<domain>.<path> or <fallback>` read cannot distinguish three states: the
domain is not composed, the domain is composed but the fact is legitimately absent or empty, and
the domain is composed but the leaf was renamed or rejected. `lib.probeFact` distinguishes them.

```nix
probeFact {
  config = config;
  namespace = "nixram";          # presence is tested on the first segment only
  path = [ "hardware" "totalMiB" ];  # or "hardware.totalMiB"
  fallback = null;
  mode = "warn";                 # "warn" (default) or "assert"
}
# => { state; value; optionPath; warnings; assertions; }
```

`state` is `"absent"` (namespace not composed), `"resolved"`, or `"unresolved"` (composed, but the
leaf did not resolve). `warnings` is non-empty only for `"unresolved"` in `"warn"` mode;
`assertions` is non-empty only for `"unresolved"` in `"assert"` mode. `"absent"` and `"resolved"`
are silent in both modes. The function forces the namespace only when its first segment exists.

`lib.collectProbes` folds a list of probe results into the pair of lists `config.warnings` and
`config.assertions` expect:

```nix
{ warnings, assertions } = collectProbes [ probeA probeB probeC ];
```

Both functions are exported from `lib/facts.nix` and are independent of NixOS.

## `lib.nixParallelism`

`lib.nixParallelism { threads; }` (`lib/nix-parallelism.nix`) is a pure function returning
Nix build/evaluation parallelism settings and jobserver token budgets for a hardware thread
count. It asserts `threads` is a positive integer.

## `lib.civilDate` and `lib.nixpkgsVersionSuffix`

`lib/nixpkgs-label.nix` exports two pure helpers. `lib.civilDate secs` converts a Unix
timestamp (seconds >= 0) to a `"YYYYMMDD"` UTC date using Howard Hinnant's civil-from-days
algorithm. `lib.nixpkgsVersionSuffix { lock; rev; }` looks up the `nixpkgs` node matching
`rev` in a parsed `flake.lock` and returns `".YYYYMMDD.<rev-prefix>"` from its
`lastModified`, or `null` when no matching node, no `lastModified`, or `rev = null`.

## Opt-in sibling host-basics modules

`modules/nixhost.nix` remains pure data. The sibling modules below are opt-in per backend
and are imported separately by a host that wants them.

| Module | Option | Effect |
|---|---|---|
| `nixosModules.timeZone` / `systemManagerModules.timeZone` | `nixhost.timeZone` | IANA time zone applied on the host; `null` leaves civil time unmanaged. |
| `nixosModules.hostname` / `systemManagerModules.hostname` | `nixhost.hostname` | Hostname applied on the host; `null` leaves it unmanaged. |
| `nixosModules.sshClientCiphers` / `systemManagerModules.sshClientCiphers` | `nixhost.ssh.clientCiphers` (system-manager also `nixhost.ssh.dropInName`, default `00-nixhost-ciphers.conf`) | SSH client ciphers rendered on the host; empty leaves them unmanaged. |
| `nixosModules.nixpkgsLabel` | `nixhost.nixpkgsLabel.lockFile` | Derives `system.nixos.versionSuffix` deterministically from the consumer `flake.lock` via `lib.nixpkgsVersionSuffix`; inert when `null`. |
| `nixosModules.logindFollowsBus` | `nixhost.logindFollowsBus.enable` | Binds `systemd-logind` lifecycle to `dbus`/`dbus-broker` via `partOf`/`after` so logind restarts with the system bus. |

## Checks and tests

The flake exposes one check per supported system, `checks.<system>.eval-tests`, built by
`checks/default.nix`. It composes `modules/nixhost.nix` with small fixtures through a real NixOS
evaluation (and a system-manager evaluation for parity), and fails the derivation if any test
result is not `ok`. Each assertion test is written in both directions: it must fire on a violated
input and stay silent on a satisfied one.

| File | What it verifies |
|---|---|
| `checks/helpers.nix` | Shared evaluation harness and base fact fragments. Not a test file. |
| `checks/identity.nix` | `nixhost.name` and empty `stance.class` / `stance.role` guards. |
| `checks/floors.nix` | `hardReserveMiB` strict sums, `reserveMiB` over-subscription, and per-environment floor coherence. |
| `checks/native.nix` | A `kind = "native"` environment counts in sums and GPU conflicts. |
| `checks/nesting.nix` | The recursive walk; each node is checked against its immediate parent. |
| `checks/microarch.nix` | `microarch` against `arch`, both directions, silent when matching, `null`, or unclassified. |
| `checks/ram.nix` | RAM claims against `resources.ram.totalMiB`, including exact-fit acceptance. |
| `checks/cpu.nix` | CPU quotas against `resources.cpu.cores`, never `threads`. |
| `checks/gpu.nix` | `exclusive` / `shared` GPU conflicts, flattened across depths. |
| `checks/mirrors.nix` | Every level-1 field equals the domain fact it mirrors; setting one directly fails. |
| `checks/ceilings.nix` | An environment claim with an unresolved ceiling fails loudly rather than passing vacuously. |
| `checks/backend-parity.nix` | The same input produces the same result under NixOS and system-manager. |
| `checks/example.nix` | `examples/host/configuration.nix` evaluates cleanly. |
| `checks/fact-wiring.nix` | `lib.probeFact` through the real module, using renamed option decoys. |
| `checks/hosts.nix` | `lib.assertHosts` over plain data, both directions. |
| `checks/facts.nix` | `lib.probeFact` and `lib.collectProbes` at the function level, over plain data. |
| `checks/facts-integration.nix` | `lib.probeFact` against a real NixOS evaluation with stand-in fixtures. |
| `checks/nix-parallelism.nix` | `lib.nixParallelism` boundary values and invalid-input refusals. |
| `checks/system-basics.nix` | The `timeZone`/`hostname`/`sshClientCiphers` sibling modules on both backends, both directions. |
| `checks/nixos-helpers.nix` | `lib.civilDate`, `lib.nixpkgsVersionSuffix`, `nixpkgsLabel`, and `logindFollowsBus`, both directions. |
| `checks/fixtures/nixpkgs-label-lock.json` | Synthetic lock fixture for the label checks. |
| `checks/domain-stubs.nix` | The option shapes the mirrors read. A fixture, not a test file. |

Run the suite with:

```sh
nix flake check
```

or, for one system:

```sh
nix build .#checks.x86_64-linux.eval-tests
```

CI selects its checks through `.ci/ccid.toml` and runs them with the pinned ccid runner via
`.ci/run-cached.sh`; the `verify` job in `.forgejo/workflows/ci.yml` currently selects `native` and
`list`, and `eval` (which evaluates every declared system without building) is defined in
`.ci/ccid.toml` for selection.

## Examples

`examples/host/configuration.nix` is a complete, fictional host that states its hardware facts at
their owners and contributes three environments from separate files
(`env-desktop.nix`, `env-cluster.nix`, `env-native.nix`). It is evaluated by the
`example/modules-evaluate` check. It uses documentation-range addresses (`192.0.2.0/24`) and an
invented, non-secret example host.

## Repository layout

| Path | Purpose |
|---|---|
| `flake.nix` | Module, `lib`, `checks` and `formatter` outputs. |
| `modules/nixhost.nix` | Front door; imports `modules/nixhost/`. |
| `modules/nixhost/identity.nix` | `nixhost.name` and `nixhost.stance`. |
| `modules/nixhost/resources.nix` | The read-only level-1 mirrors. |
| `modules/nixhost/environments.nix` | Environment envelope types and `nixhost.environments`. |
| `modules/nixhost/assertions.nix` | The build refusals and warnings. |
| `modules/nixhost/probes.nix` | One `lib.probeFact` call per mirrored fact. |
| `modules/nixhost/budgets.nix` | The tree walk and consistency arithmetic. |
| `lib/facts.nix` | `probeFact` and `collectProbes`. |
| `lib/hosts.nix` | `assertHosts`. |
| `lib/nix-parallelism.nix` | `nixParallelism`. |
| `lib/nixpkgs-label.nix` | `civilDate` and `nixpkgsVersionSuffix`. |
| `modules/time-zone-nixos.nix`, `modules/time-zone-sm.nix` | `timeZone` sibling module (NixOS / system-manager). |
| `modules/hostname-nixos.nix`, `modules/hostname-sm.nix` | `hostname` sibling module (NixOS / system-manager). |
| `modules/ssh-client-ciphers-nixos.nix`, `modules/ssh-client-ciphers-sm.nix` | `sshClientCiphers` sibling module (NixOS / system-manager). |
| `modules/nixpkgs-label-nixos.nix` | `nixpkgsLabel` NixOS module. |
| `modules/logind-follows-bus-nixos.nix` | `logindFollowsBus` NixOS module. |
| `checks/` | The `eval-tests` check and its per-property files. |
| `examples/host/` | The fictional host evaluated by `checks/example.nix`. |
| `studies/eval-cost/` | Measurement of plain-data versus evaluated-config reads. |
| `experiments/` | Open questions recorded as an experiment ledger. |
| `studies/` | Written-up findings; currently no closed study. |
| `.ci/`, `.forgejo/` | CI check selection and the workflow that runs it. |

## Licence

Outbound licence is `MIT OR Apache-2.0`. See `LICENSE-MIT` and `LICENSE-APACHE`; every source file carries `SPDX-License-Identifier: MIT OR Apache-2.0`.
