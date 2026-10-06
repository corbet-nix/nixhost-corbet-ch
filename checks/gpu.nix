# SPDX-License-Identifier: MIT OR Apache-2.0
# GPU exclusivity: a device claimed `"exclusive"` beside any other claim fails; any
# number of `"shared"` claimants alone is fine; different devices never conflict.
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
  gpuTwoExclusiveConflict = hostWith [ cpu16c32t ram128g oneAmdCard ] {
    environments = {
      k3s = {
        kind = "k3s";
        resources.gpu.gpu0.access = "exclusive";
      };
      podman = {
        kind = "podman";
        resources.gpu.gpu0.access = "exclusive";
      };
    };
  };

  gpuExclusiveAndSharedConflict = hostWith [ cpu16c32t ram128g oneAmdCard ] {
    environments = {
      k3s = {
        kind = "k3s";
        resources.gpu.gpu0.access = "exclusive";
      };
      podman = {
        kind = "podman";
        resources.gpu.gpu0.access = "shared";
      };
    };
  };

  gpuTwoSharedOk = hostWith [ cpu16c32t ram128g oneAmdCard ] {
    environments = {
      k3s = {
        kind = "k3s";
        resources.gpu.gpu0.access = "shared";
      };
      podman = {
        kind = "podman";
        resources.gpu.gpu0.access = "shared";
      };
    };
  };

  gpuLoneExclusiveOk = hostWith [ cpu16c32t ram128g oneAmdCard ] {
    environments = {
      k3s = {
        kind = "k3s";
        resources.gpu.gpu0.access = "exclusive";
      };
    };
  };

  gpuDifferentDevicesOk =
    hostWith
      [
        cpu16c32t
        ram128g
        {
          nixgpu.stableDevicePaths.devices = {
            gpu0 = {
              vendor = "amd";
              pciId = "0x1002";
              vramMiB = 16384;
            };
            gpu1 = {
              vendor = "amd";
              pciId = "0x1002";
              vramMiB = 16384;
            };
          };
        }
      ]
      {
        environments = {
          k3s = {
            kind = "k3s";
            resources.gpu.gpu0.access = "exclusive";
          };
          podman = {
            kind = "podman";
            resources.gpu.gpu1.access = "exclusive";
          };
        };
      };
  fixtures = {
    inherit gpuTwoExclusiveConflict;
    inherit gpuExclusiveAndSharedConflict;
    inherit gpuTwoSharedOk;
    inherit gpuLoneExclusiveOk;
    inherit gpuDifferentDevicesOk;
  };

  results = [
    (check "module/gpu-two-exclusive-claims-fails-the-build" (nixosBuildFails gpuTwoExclusiveConflict)
      "two environments both claiming the same GPU exclusively must fail the build"
    )

    (check "module/gpu-exclusive-and-shared-claims-fails-the-build"
      (nixosBuildFails gpuExclusiveAndSharedConflict)
      "one environment claiming a GPU exclusively while another claims it shared must fail the build -- an error, not a precedence puzzle"
    )

    (check "module/gpu-two-shared-claims-builds-fine" (
      !(nixosBuildFails gpuTwoSharedOk)
    ) "two environments both claiming the same GPU as shared must never fail the build")

    (check "module/gpu-lone-exclusive-claim-builds-fine" (!(nixosBuildFails gpuLoneExclusiveOk))
      "a single environment claiming a GPU exclusively, with no other claimant, must never fail the build"
    )

    (check "module/gpu-different-devices-each-exclusive-builds-fine"
      (!(nixosBuildFails gpuDifferentDevicesOk))
      "two environments each claiming a DIFFERENT device exclusively must never fail the build -- no cross-device conflict"
    )
  ];
}
