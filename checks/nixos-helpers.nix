# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/nixos-helpers.nix
#
# `lib/nixpkgs-label.nix` (`civilDate`, `nixpkgsVersionSuffix`) and the
# `nixpkgsLabel` / `logindFollowsBus` NixOS modules proven in both directions:
# matching inputs produce the exact expected values, and non-matching inputs
# are inert or refused.
{
  pkgs,
  lib,
  nixpkgs,
  system,
  nixhostModule,
  systemManagerLib,
  civilDate,
  nixpkgsVersionSuffix,
  nixosHelperModules,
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

  inherit (h) check;

  lock = builtins.fromJSON (builtins.readFile ./fixtures/nixpkgs-label-lock.json);
  nixpkgsRev = "0123456789abcdef0123456789abcdef01234567";
  otherRev = "fedcba9876543210fedcba9876543210fedcba98";

  nixosCfg = modules: extra: h.evalNixosWith ([ h.domainStubs ] ++ modules ++ [ extra ]);

  labelOk = nixosCfg [ nixosHelperModules.nixpkgsLabel ] {
    nixhost = {
      name = "test-host";
      stance.backend = "nixos";
    };
    nixhost.nixpkgsLabel.lockFile = ./fixtures/nixpkgs-label-lock.json;
    system.nixos.revision = lib.mkForce nixpkgsRev;
  };

  labelInert = nixosCfg [ nixosHelperModules.nixpkgsLabel ] {
    nixhost = {
      name = "test-host";
      stance.backend = "nixos";
    };
    nixhost.nixpkgsLabel.lockFile = null;
    system.nixos.revision = lib.mkForce nixpkgsRev;
  };

  logindOn = nixosCfg [ nixosHelperModules.logindFollowsBus ] {
    nixhost = {
      name = "test-host";
      stance.backend = "nixos";
    };
    nixhost.logindFollowsBus.enable = true;
  };

  logindOff = nixosCfg [ nixosHelperModules.logindFollowsBus ] {
    nixhost = {
      name = "test-host";
      stance.backend = "nixos";
    };
    nixhost.logindFollowsBus.enable = false;
  };

  civilFails = v: !(builtins.tryEval (builtins.deepSeq (civilDate v) true)).success;
in
{
  results = [
    # ── civilDate ───
    (check "nixos-helpers/civilDate-epoch" (civilDate 0 == "19700101") "civilDate 0 must be 19700101")
    (check "nixos-helpers/civilDate-leap" (
      civilDate 1709164800 == "20240229"
    ) "civilDate 1709164800 must be 20240229")
    (check "nixos-helpers/civilDate-2025" (
      civilDate 1740787200 == "20250301"
    ) "civilDate 1740787200 must be 20250301")
    (check "nixos-helpers/civilDate-2026" (
      civilDate 1767225600 == "20260101"
    ) "civilDate 1767225600 must be 20260101")
    (check "nixos-helpers/civilDate-rejects-negative" (civilFails (
      -1
    )) "civilDate -1 must fail evaluation")
    (check "nixos-helpers/civilDate-rejects-string" (civilFails "0")
      "civilDate \"0\" must fail evaluation"
    )

    # ── nixpkgsVersionSuffix ───
    (check "nixos-helpers/suffix-matching" (
      nixpkgsVersionSuffix {
        inherit lock;
        rev = nixpkgsRev;
      } == ".20260101.0123456"
    ) "matching nixpkgs rev must produce .20260101.0123456")
    (check "nixos-helpers/suffix-other-repo-null" (
      nixpkgsVersionSuffix {
        inherit lock;
        rev = otherRev;
      } == null
    ) "rev belonging to other-repo must produce null")
    (check "nixos-helpers/suffix-unknown-null" (
      nixpkgsVersionSuffix {
        inherit lock;
        rev = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
      } == null
    ) "unknown rev must produce null")
    (check "nixos-helpers/suffix-null-rev-null" (
      nixpkgsVersionSuffix {
        inherit lock;
        rev = null;
      } == null
    ) "rev = null must produce null")

    # ── nixpkgsLabel module ───
    (check "nixos-helpers/nixpkgsLabel-renders" (
      !(h.buildFails labelOk) && labelOk.system.nixos.versionSuffix == ".20260101.0123456"
    ) "nixpkgsLabel with lockFile must set system.nixos.versionSuffix to .20260101.0123456")
    (check "nixos-helpers/nixpkgsLabel-inert" (
      !(h.buildFails labelInert) && labelInert.system.nixos.versionSuffix != ".20260101.0123456"
    ) "nixpkgsLabel with lockFile = null must be inert")

    # ── logindFollowsBus module ───
    (check "nixos-helpers/logindFollowsBus-on" (
      !(h.buildFails logindOn)
      && lib.elem "dbus.service" logindOn.systemd.services.systemd-logind.partOf
      && lib.elem "dbus-broker.service" logindOn.systemd.services.systemd-logind.partOf
      && lib.elem "dbus.service" logindOn.systemd.services.systemd-logind.after
      && lib.elem "dbus-broker.service" logindOn.systemd.services.systemd-logind.after
    ) "logindFollowsBus enable must add dbus and dbus-broker to systemd-logind partOf and after")
    (check "nixos-helpers/logindFollowsBus-off" (
      !(h.buildFails logindOff)
      && !(lib.elem "dbus.service" logindOff.systemd.services.systemd-logind.partOf)
      && !(lib.elem "dbus-broker.service" logindOff.systemd.services.systemd-logind.partOf)
    ) "logindFollowsBus disabled must add neither dbus nor dbus-broker to systemd-logind partOf")
  ];
}
