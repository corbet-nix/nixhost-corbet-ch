# SPDX-License-Identifier: MIT OR Apache-2.0
# THE NAMESPACE ROOT: one host, addressed as a path. `nixhost.name` is the first segment of every
# fact this family states about a machine -- `fileserver.storage.disks.solid0`,
# `workstation.cpu.microarch` -- and this module declares and checks everything hanging off it.
# Imported ONCE per host, by that host's own configuration; the cross-host half is `lib/hosts.nix`.
#
# PURE DATA: no `systemd.services`, no `environment.systemPackages`, no `pkgs` argument -- nothing
# here runs, installs, or configures a device. That's what makes the same file loadable unchanged
# as `nixosModules`, `systemManagerModules`, AND `darwinModules` (see flake.nix): a Mac under
# nix-darwin has just as much of a CPU and a RAM total as a NixOS server does, and none of that is
# NixOS-specific.
#
# TWO LEVELS. LEVEL 1 (`resources`) is the machine itself: cores physically present, RAM actually
# installed, GPUs actually plugged in. LEVEL 2 (`environments`) is whatever stands ON that machine
# and consumes a PROJECTION of it -- a k3s node capped to 100 of 128 GiB, a VM quota-limited to 24
# of 32 threads. An environment's `resources` block is an independent claim this module checks FOR
# CONSISTENCY against the level-1 total: sum every environment's claim, refuse to evaluate if the
# total exceeds what the host actually has.
#
# A GPU HAS TWO PARENTS: a card is consumed both by bare-metal apps on the host AND by whatever
# pods a k3s environment on that SAME host schedules onto it -- `fileserver.gpu.gpu0` and
# `fileserver.k3s.gpu.gpu0` are two paths into the same physical card. That's why
# `environments.<name>.resources.gpu.<gpuName>.access` is keyed by the SAME name as
# `resources.gpu.<gpuName>` rather than each environment inventing its own namespace: two
# environments claiming the identically-named device are actually contending for one piece of
# silicon, and the exclusive/shared conflict check below only means anything because the name is
# shared.
#
# LEVEL 1 IS A MIRROR, NOT A DECLARATION. Every option under `resources` is `readOnly`, defaulted
# defensively out of the repo that OWNS the fact (`nixcpu`, `nixram`, `nixgpu`, `nixnet`,
# `nixstorage`, `nixaudio`) via `lib.probeFact` (`../lib/facts.nix`) -- never a flake input on the
# domain, so a domain repo stays usable by someone who has never heard of nixhost, and a host can
# import nixhost while owning only some domains. `readOnly` makes "one spot per fact" structural: a
# host that sets one of these mirrors has set it twice and gets a build failure naming the option
# to set instead, rather than a silent override.
#
# `probeFact` tells apart "the domain isn't composed here" from "the domain is composed but the
# fact was renamed or rejected by its own type" -- both would otherwise collapse to the same `null`
# fallback. It forces to WHNF only, so a throw nested inside a mirrored attrset still surfaces at
# whoever reads that far in, and a genuine type error at the owner still arrives here as
# "unresolved" rather than "rejected" -- every assert-resolved message below names all three
# possible causes and tells the operator to evaluate the owner's option directly to tell them apart.
#
# WHY SOME MIRRORS GET AN ASSERTION AND OTHERS DON'T. `cpu.cores` and `ram.totalMiB` are CEILINGS
# the oversubscription arithmetic divides against: an empty disk table or GPU inventory is a
# legitimate state, but a missing core count makes every comparison against it vacuously true --
# the check reports success while checking nothing, worse than the required option it replaced
# because it fails silently. So a mirrored CEILING gets MIRROR + ASSERT-RESOLVED: `readOnly`, a
# defensive default, and an assertion that fires whenever something actually depends on the
# ceiling and it didn't resolve (`claimed > 0`, computed by the same fold that divides against the
# ceiling, so the guard can't drift out of step with the arithmetic it guards). `cpu.arch` gets the
# same treatment one step removed, as the value the microarch cross-check compares against. Every
# other mirror is plain: an assertion belongs on a mirror only if something here would otherwise
# stop working without saying so.
#
# WHAT THIS MODULE REFUSES TO OWN:
#   - HOW a domain works (nixgpu decides scheduling, nixstorage decides filesystem shape).
#   - POLICY (which services run on a host is that host's own configuration).
#   - PLATFORM-SPECIFIC RENDERING: this file stays pure data because it's imported unchanged by
#     all three backends and a cgroup attribute is meaningless under nix-darwin. Derivation lives
#     in the separately-exported sibling modules each host imports if its platform has the
#     mechanism.
#
# THE SUBSTRATE CONTRACT: `environments.<name>` is the seam between this module and the repos that
# build a second-level entity (k3s, vm, podman, lxc) -- each a different mechanism sharing no
# implementation, but sharing the declaration, which lives here. THIS MODULE declares that an
# environment EXISTS, what KIND it is, and what ENVELOPE it may claim (RAM, cores, GPU access
# stance); it owns the only arithmetic nothing else can do, summing every environment's claim
# against the host total. A SUBSTRATE REPO reads its own slice and builds the thing -- it must NOT
# declare a second resource envelope of its own, or the oversubscription assertion above ends up
# guarding a number nobody uses, which is worse than no assertion because it reads as coverage.
# Read this slice defensively (`config.nixhost.environments or { }`), same one-way rule as every
# other consumer in this family.
#
# ONE HOST HERE; MANY HOSTS IN `lib/hosts.nix`. Every assertion below validates a host against
# ITSELF. The cross-host half is a plain function over plain data, not a module, for two reasons:
# per-host validity is not validity across hosts (two hosts can each be correct by every assertion
# either makes about itself while both claim the same physical disk -- nothing here can see that),
# and a cross-host read through the module system is the one read shape that goes nonlinear
# (`studies/eval-cost/`: ~2.6h at 100 hosts against ~0.05s over plain data).
#
# A SLUG NAMES A POSITION, NOT A PHYSICAL OBJECT. `nixhost.name` is reusable on purpose: replace a
# machine and its successor keeps the slug, so every cross-host reference stays valid. Hardware
# identity lives entirely in the domain tables (a disk's by-id path, an interface's address) --
# those change on a replacement, never the name.
{
  imports = [
    ./nixhost/identity.nix
    ./nixhost/resources.nix
    ./nixhost/environments.nix
    ./nixhost/assertions.nix
  ];
}
