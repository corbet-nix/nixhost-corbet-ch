# SPDX-License-Identifier: MIT OR Apache-2.0
# The mirrors: one fact, one owner, one value. Every level-1 field equals the domain fact
# it mirrors; setting one directly is a build failure, not an override; with no domain
# module present they resolve to `null`/`{ }` and the host still builds.
#
# These are the tests that would have been impossible before, because the facts were declared
# here: an equality check between a mirror and its source only means something once there IS a
# source. Note that `resources.gpu`/`audio`/`net`/`storage.disks` are compared as whole attrsets
# -- nixhost mirrors them opaquely on purpose, so the test asserts identity, not field-by-field
# agreement it has no business knowing about.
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
  # ── Mirror fixtures ───────────────────────────────────────────────────────────────────────────

  # Every mirrored fact populated at its owner, including the two this module could not reach at
  # all before (`cpu.coreTypes`) or could only ever prove empty (`storage.disks`).
  everyFactStated = {
    nixcpu = {
      arch = "x86_64";
      microarch = "x86_64-v3";
      cores = 16;
      threads = 24;
      scheduler = "bore";
      coreTypes = {
        performance = {
          cores = 8;
          threadsPerCore = 2;
        };
        efficiency = {
          cores = 8;
          threadsPerCore = 1;
        };
      };
    };
    nixram.hardware.totalMiB = 131072;
    nixgpu.stableDevicePaths.devices.gpu0 = {
      vendor = "amd";
      pciId = "0x1002";
      vramMiB = 16384;
    };
    nixnet.interfaces.lan0 = {
      mac = "aa:bb:cc:dd:ee:ff";
      addresses.lan = "192.0.2.10";
    };
    nixstorage.disks.pool0 = {
      device = "/dev/disk/by-id/ata-EXAMPLE_A";
    };
    nixaudio.fabric.catalogue.headset0 = {
      origin = "laptop1";
      peer = "laptop1";
      device = "alsa_output.usb-headset";
      description = "USB headset";
      known = true;
    };
  };

  everyMirrorPopulated = hostWith [ everyFactStated ] { };
  mirrored = (evalNixos everyMirrorPopulated).nixhost.resources;

  # Nothing but nixhost. Every mirror must take its defensive fallback here.
  noDomainsAtAll = {
    nixhost = {
      name = "test-host";
      stance.backend = "nixos";
    };
  };
  unmirrored = (evalNixosBare noDomainsAtAll).nixhost.resources;

  # Setting a mirror on the host. `readOnly` counts the option's own default as one definition, so
  # a single external definition is already "set multiple times" and fails -- which is what makes
  # "exactly one spot" structural rather than a documented convention.
  cpuCoresSetDirectly = hostWith baseFacts { resources.cpu.cores = 8; };
  gpuSetDirectly = hostWith baseFacts {
    resources.gpu.gpu0 = {
      vendor = "amd";
      pciId = "0x1002";
      vramMiB = 16384;
    };
  };
  netSetDirectly = hostWith baseFacts {
    resources.net.lan0 = {
      mac = "aa:bb:cc:dd:ee:ff";
    };
  };
  audioSetDirectly = hostWith baseFacts {
    resources.audio.headset0 = {
      origin = "laptop1";
      peer = "laptop1";
      device = "alsa_output.usb-headset";
      description = "USB headset";
      known = true;
    };
  };
  fixtures = {
    inherit everyFactStated;
    inherit everyMirrorPopulated;
    inherit mirrored;
    inherit noDomainsAtAll;
    inherit unmirrored;
    inherit cpuCoresSetDirectly;
    inherit gpuSetDirectly;
    inherit netSetDirectly;
    inherit audioSetDirectly;
  };

  results = [
    (check "mirror/cpu-scalars-mirror-nixcpu"
      (
        mirrored.cpu.arch == "x86_64"
        && mirrored.cpu.microarch == "x86_64-v3"
        && mirrored.cpu.cores == 16
        && mirrored.cpu.threads == 24
        && mirrored.cpu.scheduler == "bore"
      )
      "every scalar CPU fact must equal the nixcpu option it mirrors -- a mirror that reads a different value than its owner is worse than no mirror"
    )

    (check "mirror/cpu-core-types-mirror-nixcpu"
      (
        mirrored.cpu.coreTypes == {
          performance = {
            cores = 8;
            threadsPerCore = 2;
          };
          efficiency = {
            cores = 8;
            threadsPerCore = 1;
          };
        }
      )
      "coreTypes is the field nixhost lacked entirely before this change: nixcpu owns the P/E split, and it must be readable at this namespace's own path"
    )

    (check "mirror/ram-total-mirrors-nixram" (mirrored.ram.totalMiB == 131072)
      "the RAM ceiling must equal nixram.hardware.totalMiB, in the same unit -- a conversion here would be a silent factor of 1024"
    )

    (check "mirror/gpu-inventory-mirrors-nixgpu"
      (
        mirrored.gpu == {
          gpu0 = {
            vendor = "amd";
            pciId = "0x1002";
            vramMiB = 16384;
          };
        }
      )
      "the device table must be nixgpu's own, passed through unchanged -- including fields nixhost never reads"
    )

    (check "mirror/audio-catalogue-mirrors-nixaudio"
      (
        mirrored.audio == {
          headset0 = {
            origin = "laptop1";
            peer = "laptop1";
            device = "alsa_output.usb-headset";
            description = "USB headset";
            known = true;
          };
        }
      )
      "the sink catalogue must be nixaudio's own (nixaudio.fabric.catalogue), passed through unchanged -- including fields nixhost never reads, same as the GPU device table above"
    )

    (check "mirror/net-interfaces-mirror-nixnet" (
      mirrored.net == {
        lan0 = {
          mac = "aa:bb:cc:dd:ee:ff";
          addresses.lan = "192.0.2.10";
        };
      }
    ) "the interface table must be nixnet's own (nixnet.interfaces), passed through unchanged")

    (check "mirror/disks-mirror-nixstorage"
      (
        mirrored.storage.disks == {
          pool0 = {
            device = "/dev/disk/by-id/ata-EXAMPLE_A";
          };
        }
      )
      "the oldest mirror in this module, and until now only ever proven EMPTY: a populated nixstorage.disks must arrive here verbatim"
    )

    (check "mirror/every-mirror-populated-builds-fine" (!(nixosBuildFails everyMirrorPopulated))
      "a host with every level-1 fact stated at its owner must build -- if this fails, the mirrors themselves broke the module"
    )

    (check "mirror/absent-domains-resolve-to-empty-not-an-error"
      (
        unmirrored.cpu.arch == null
        && unmirrored.cpu.microarch == null
        && unmirrored.cpu.cores == null
        && unmirrored.cpu.threads == null
        && unmirrored.cpu.coreTypes == null
        && unmirrored.cpu.scheduler == null
        && unmirrored.ram.totalMiB == null
        && unmirrored.gpu == { }
        && unmirrored.net == { }
        && unmirrored.storage.disks == { }
        && unmirrored.audio == { }
      )
      "with no domain module present at all, every defensive read must take its fallback -- a host may import nixhost without owning nixcpu/nixram/nixgpu/nixnet/nixstorage/nixaudio"
    )

    (check "mirror/host-with-no-domains-builds-fine" (!(nixosBuildFailsBare noDomainsAtAll))
      "nixhost alone must be adoptable: a host that mirrors nothing and claims nothing has no missing ceiling and must build"
    )

    (check "mirror/setting-cpu-cores-directly-fails-the-build" (nixosBuildFails cpuCoresSetDirectly)
      "nixhost.resources.cpu.cores is readOnly -- setting it must FAIL rather than override the mirror, or the fact is typeable in two places again"
    )

    (check "mirror/setting-gpu-directly-fails-the-build" (nixosBuildFails gpuSetDirectly)
      "nixhost.resources.gpu is readOnly -- a device declared here instead of in nixgpu must fail the build"
    )

    (check "mirror/setting-net-directly-fails-the-build" (nixosBuildFails netSetDirectly)
      "nixhost.resources.net is readOnly -- an interface declared here instead of in nixnet must fail the build"
    )

    (check "mirror/setting-audio-directly-fails-the-build" (nixosBuildFails audioSetDirectly)
      "nixhost.resources.audio is readOnly -- a sink declared here instead of in nixaudio must fail the build, same as every other mirror"
    )
  ];
}
