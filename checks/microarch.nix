# SPDX-License-Identifier: MIT OR Apache-2.0
# Microarch vs. arch: checked in BOTH directions, silent for a matching pair, for `null`,
# and for a real vendor-specific name that classifies as neither family.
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
in
with h;
rec {
  microarchMatchingArch = hostWith [
    cpu16c32t
    ram128g
    { nixcpu.microarch = "x86_64-v3"; }
  ] { };

  microarchNull = validMinimal;

  aarch64Small = {
    nixcpu = {
      arch = "aarch64";
      cores = 8;
      threads = 8;
    };
    nixram.hardware.totalMiB = 16384;
  };

  microarchUnclassifiedVendorName = hostWith [
    aarch64Small
    { nixcpu.microarch = "apple-m1"; }
  ] { };

  microarchX86OnAarch64 = hostWith [
    aarch64Small
    { nixcpu.microarch = "x86_64-v3"; }
  ] { };

  microarchAarch64OnX86 = hostWith [
    cpu16c32t
    ram128g
    { nixcpu.microarch = "aarch64-apple-m1"; }
  ] { };
  fixtures = {
    inherit microarchMatchingArch;
    inherit microarchNull;
    inherit aarch64Small;
    inherit microarchUnclassifiedVendorName;
    inherit microarchX86OnAarch64;
    inherit microarchAarch64OnX86;
  };

  results = [
    (check "module/microarch-matching-arch-builds-fine" (
      !(nixosBuildFails microarchMatchingArch)
    ) "x86_64-v3 on an x86_64 host must never fail the build")

    (check "module/microarch-null-builds-fine" (
      !(nixosBuildFails microarchNull)
    ) "a host that declares no microarch at all must never fail the build")

    (check "module/microarch-unclassified-vendor-name-builds-fine" (
      !(nixosBuildFails microarchUnclassifiedVendorName)
    ) "a real vendor-specific microarch name (apple-m1) on an aarch64 host must not be falsely flagged")

    (check "module/microarch-x86-on-aarch64-fails-the-build" (nixosBuildFails microarchX86OnAarch64)
      "an x86_64 psABI microarch string declared on an aarch64 host must fail the build"
    )

    (check "module/microarch-aarch64-on-x86-fails-the-build" (nixosBuildFails microarchAarch64OnX86)
      "an aarch64-family microarch string declared on an x86_64 host must fail the build (the mirror-image mistake)"
    )
  ];
}
