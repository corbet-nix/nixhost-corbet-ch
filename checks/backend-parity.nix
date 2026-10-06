# SPDX-License-Identifier: MIT OR Apache-2.0
# Backend parity: the same input, both module systems, same answer. Scenarios come from
# the property files that own them -- this file proves agreement, never inputs.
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
  identityFx =
    (import ./identity.nix {
      inherit
        pkgs
        lib
        nixpkgs
        system
        nixhostModule
        systemManagerLib
        ;
    }).fixtures;
  ramFx =
    (import ./ram.nix {
      inherit
        pkgs
        lib
        nixpkgs
        system
        nixhostModule
        systemManagerLib
        ;
    }).fixtures;
  cpuFx =
    (import ./cpu.nix {
      inherit
        pkgs
        lib
        nixpkgs
        system
        nixhostModule
        systemManagerLib
        ;
    }).fixtures;
  gpuFx =
    (import ./gpu.nix {
      inherit
        pkgs
        lib
        nixpkgs
        system
        nixhostModule
        systemManagerLib
        ;
    }).fixtures;
  microarchFx =
    (import ./microarch.nix {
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
{
  fixtures = { };

  results = [
    (check "backend-parity/valid-minimal-host-builds-on-both" (
      !(nixosBuildFails validMinimal) && !(smBuildFails validMinimal)
    ) "a valid, minimal host must never fail on either backend")

    (check "backend-parity/empty-name-fails-on-both" (
      nixosBuildFails identityFx.nameEmpty && smBuildFails identityFx.nameEmpty
    ) "an empty nixhost.name must fail identically on both backends")

    (check "backend-parity/ram-over-budget-fails-on-both" (
      nixosBuildFails ramFx.ramOverBudget && smBuildFails ramFx.ramOverBudget
    ) "a RAM oversubscription must fail identically on both backends")

    (check "backend-parity/cpu-over-cores-fails-on-both" (
      nixosBuildFails cpuFx.cpuOverCoresButUnderThreads && smBuildFails cpuFx.cpuOverCoresButUnderThreads
    ) "a CPU-over-cores oversubscription must fail identically on both backends")

    (check "backend-parity/gpu-exclusive-conflict-fails-on-both" (
      nixosBuildFails gpuFx.gpuTwoExclusiveConflict && smBuildFails gpuFx.gpuTwoExclusiveConflict
    ) "a GPU exclusivity conflict must fail identically on both backends")

    (check "backend-parity/microarch-mismatch-fails-on-both" (
      nixosBuildFails microarchFx.microarchX86OnAarch64 && smBuildFails microarchFx.microarchX86OnAarch64
    ) "a microarch/arch mismatch must fail identically on both backends")

    (check "backend-parity/unresolved-ram-ceiling-fails-on-both"
      (nixosBuildFails ceilingsFx.ramClaimFactUnstated && smBuildFails ceilingsFx.ramClaimFactUnstated)
      "the assert-resolved half is pure `config.assertions` like everything else here, so both backends must refuse an unresolved ceiling identically"
    )
  ];
}
