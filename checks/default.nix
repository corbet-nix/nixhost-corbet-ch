# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/default.nix -- index, not a test file.
#
# EVAL-TIME tests only -- no VM, no build. One file per property; shared harness and base
# fragments in `./helpers.nix`:
#
#   `helpers.nix`       the eval harness (`nixosBuildFails`, `smBuildFails`, ...) + base facts
#   `identity.nix`      `nixhost.name` + `stance.class`/`role` identity guards
#   `floors.nix`        `hardReserveMiB` strict sums, `reserveMiB` over-subscription, coherence
#   `native.nix`        the non-substrate claimant counts in sums and GPU conflicts
#   `nesting.nix`       the recursive walk: each envelope against its IMMEDIATE parent
#   `microarch.nix`     microarch-vs-arch in both directions, silent when matching/null/other
#   `ram.nix`           RAM claims against `resources.ram.totalMiB`
#   `cpu.nix`           CPU quotas against `resources.cpu.cores`, never threads
#   `gpu.nix`           exclusive/shared GPU conflicts, flattened across all depths
#   `mirrors.nix`       every level-1 field equals the domain fact it mirrors
#   `ceilings.nix`      MIRROR + ASSERT-RESOLVED: claims against missing ceilings fail loudly
#   `backend-parity.nix` the same input, both module systems, same answer
#   `example.nix`       the shipped `examples/host` evaluates cleanly on its own
#   `fact-wiring.nix`   `lib.probeFact` proven through the real module via renamed decoys
#   `hosts.nix`         `lib/hosts.nix` cross-host checks (plain data, no eval)
#   `facts.nix`         `lib/facts.nix` at the function level (plain data, no eval)
#   `facts-integration.nix` `lib.probeFact` against a real NixOS eval of stand-in fixtures
#   `nix-parallelism.nix` `lib/nix-parallelism.nix` boundary values and invalid-input refusals
#   `system-basics.nix` the host-basics sibling modules (timeZone/hostname/sshClientCiphers)
#   `nixos-helpers.nix` `lib/nixpkgs-label.nix` + nixpkgsLabel/logindFollowsBus modules
#   `domain-stubs.nix`  the mirrored domains' option SHAPE (no behaviour, no assertions)
#
# Every assertion test proves BOTH directions -- fires when violated, silent when satisfied --
# per this repo's own house rule that an assertion test which cannot fail is worthless.
{
  pkgs,
  lib,
  nixpkgs,
  system,
  nixhostModule,
  systemManagerLib,
  assertHosts,
  probeFact,
  collectProbes,
  nixParallelism,
  civilDate,
  nixpkgsVersionSuffix,
  nixosHelperModules,
  systemBasicsModules,
}:

let
  args = {
    inherit
      pkgs
      lib
      nixpkgs
      system
      nixhostModule
      systemManagerLib
      ;
  };
  identity = import ./identity.nix args;
  floors = import ./floors.nix args;
  native = import ./native.nix args;
  nesting = import ./nesting.nix args;
  microarch = import ./microarch.nix args;
  ram = import ./ram.nix args;
  cpu = import ./cpu.nix args;
  gpu = import ./gpu.nix args;
  mirrors = import ./mirrors.nix args;
  ceilings = import ./ceilings.nix args;
  backendParity = import ./backend-parity.nix args;
  example = import ./example.nix args;
  factWiring = import ./fact-wiring.nix args;

  # The CROSS-HOST group: `lib/hosts.nix`, which implements only the checks a per-host module
  # cannot make. Kept in its own file because it needs no NixOS evaluation at all -- it is a plain
  # function over plain data, which is the whole reason it exists (see that file's header for the
  # measured cost of the alternative).
  hostsResults = import ./hosts.nix { inherit lib assertHosts; };

  # The CROSS-NAMESPACE group: `lib/facts.nix`. `factsResults` needs no NixOS evaluation at all
  # (see that file's own header for why `probeFact` touches nothing module-system-specific), and
  # `factsIntegrationResults` is the companion that composes it against a real module eval for the
  # two things a plain-data fixture cannot show: a genuine mandatory-unset option throwing the
  # module system's own error, and requirement 4 proven against a real, genuinely-unbuildable
  # `system.build.toplevel` sitting right beside the namespace being probed.
  factsResults = import ./facts.nix { inherit lib probeFact collectProbes; };
  factsIntegrationResults = import ./facts-integration.nix {
    inherit
      pkgs
      lib
      nixpkgs
      system
      probeFact
      ;
  };

  nixParallelismResults = import ./nix-parallelism.nix { inherit lib nixParallelism; };

  systemBasicsResults =
    (import ./system-basics.nix {
      inherit
        pkgs
        lib
        nixpkgs
        system
        nixhostModule
        systemManagerLib
        systemBasicsModules
        ;
    }).results;

  nixosHelpers = (
    import ./nixos-helpers.nix {
      inherit
        pkgs
        lib
        nixpkgs
        system
        nixhostModule
        systemManagerLib
        civilDate
        nixpkgsVersionSuffix
        nixosHelperModules
        ;
    }
  );

  results =
    identity.results
    ++ floors.results
    ++ native.results
    ++ nesting.results
    ++ microarch.results
    ++ ram.results
    ++ cpu.results
    ++ gpu.results
    ++ mirrors.results
    ++ ceilings.results
    ++ backendParity.results
    ++ example.results
    ++ hostsResults
    ++ factsResults
    ++ factsIntegrationResults
    ++ nixParallelismResults
    ++ systemBasicsResults
    ++ nixosHelpers.results
    ++ factWiring.results;

  failed = builtins.filter (r: !r.ok) results;

  report = lib.concatMapStringsSep "\n" (r: "  - ${r.name}: ${r.detail}") failed;
in
if failed != [ ] then
  throw ''
    nixhost eval-tests FAILED (${toString (builtins.length failed)}/${toString (builtins.length results)}):
    ${report}
  ''
else
  {
    # Depending on `passedCount` forces `results`, so the tests genuinely run under `nix flake
    # check` rather than merely being defined.
    eval-tests =
      pkgs.runCommand "nixhost-eval-tests" { passedCount = toString (builtins.length results); }
        ''
          echo "all $passedCount nixhost eval tests passed"
          touch $out
        '';
  }
