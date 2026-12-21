# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/system-basics.nix
#
# The cross-backend host-basics sibling modules (`nixhost.timeZone`,
# `nixhost.hostname`, `nixhost.ssh.clientCiphers`) proven in both directions on
# both backends: a set value renders at the backend's own option, an unset/null
# or empty value leaves that backend untouched, and an invalid value is refused
# by assertion.
{
  pkgs,
  lib,
  nixpkgs,
  system,
  nixhostModule,
  systemManagerLib,
  systemBasicsModules,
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

  nixosCfg = modules: extra: h.evalNixosWith ([ h.domainStubs ] ++ modules ++ [ extra ]);

  smCfg =
    modules: extra:
    (systemManagerLib.makeSystemConfig {
      modules = [
        nixhostModule
        h.domainStubs
      ]
      ++ modules
      ++ [
        extra
        { nixpkgs.hostPlatform = system; }
      ];
    }).config;

  smFailsFor = cfg: !(builtins.tryEval (builtins.seq cfg true)).success;

  host = nixhostBlock: h.hostWith h.baseFacts nixhostBlock;

  tzNixosMod = systemBasicsModules.nixos.timeZone;
  tzSmMod = systemBasicsModules.sm.timeZone;
  hnNixosMod = systemBasicsModules.nixos.hostname;
  hnSmMod = systemBasicsModules.sm.hostname;
  sshNixosMod = systemBasicsModules.nixos.sshClientCiphers;
  sshSmMod = systemBasicsModules.sm.sshClientCiphers;

  ciphers = [
    "aes256-gcm@openssh.com"
    "chacha20-poly1305@openssh.com"
  ];
  ciphersLine = "Ciphers aes256-gcm@openssh.com,chacha20-poly1305@openssh.com";

  # timeZone configurations
  tzNixosOk = nixosCfg [ tzNixosMod ] (host {
    timeZone = "America/New_York";
  });
  tzSmOk = smCfg [ tzSmMod ] (host {
    timeZone = "America/New_York";
  });
  tzNixosNull = nixosCfg [ tzNixosMod ] (host {
    timeZone = null;
  });
  tzSmNull = smCfg [ tzSmMod ] (host {
    timeZone = null;
  });
  tzNixosEmpty = nixosCfg [ tzNixosMod ] (host {
    timeZone = "";
  });
  tzSmEmpty = smCfg [ tzSmMod ] (host {
    timeZone = "";
  });
  tzNixosTraversal = nixosCfg [ tzNixosMod ] (host {
    timeZone = "../etc/passwd";
  });
  tzSmTraversal = smCfg [ tzSmMod ] (host {
    timeZone = "../etc/passwd";
  });

  # hostname configurations
  hnNixosOk = nixosCfg [ hnNixosMod ] (host {
    hostname = "box-a";
  });
  hnSmOk = smCfg [ hnSmMod ] (host {
    name = "node-a";
    hostname = "box-a";
  });
  hnNixosNull = nixosCfg [ hnNixosMod ] (host {
    hostname = null;
  });
  hnSmNull = smCfg [ hnSmMod ] (host {
    hostname = null;
  });
  hnNixosUpper = nixosCfg [ hnNixosMod ] (host {
    hostname = "UPPERCASE";
  });
  hnSmUpper = smCfg [ hnSmMod ] (host {
    hostname = "UPPERCASE";
  });
  hnNixosBad = nixosCfg [ hnNixosMod ] (host {
    hostname = "-bad";
  });
  hnSmBad = smCfg [ hnSmMod ] (host {
    hostname = "-bad";
  });

  # sshClientCiphers configurations
  sshNixosOk = nixosCfg [ sshNixosMod ] (host {
    ssh.clientCiphers = ciphers;
  });
  sshSmCustom = smCfg [ sshSmMod ] (host {
    ssh = {
      clientCiphers = ciphers;
      dropInName = "00-custom-ciphers.conf";
    };
  });
  sshSmDefault = smCfg [ sshSmMod ] (host {
    ssh.clientCiphers = ciphers;
  });
  sshNixosEmpty = nixosCfg [ sshNixosMod ] (host {
    ssh.clientCiphers = [ ];
  });
  sshSmEmpty = smCfg [ sshSmMod ] (host {
    ssh.clientCiphers = [ ];
  });
  sshNixosBad = nixosCfg [ sshNixosMod ] (host {
    ssh.clientCiphers = [ "aes256-gcm@openssh.com\nHost *" ];
  });
  sshSmBad = smCfg [ sshSmMod ] (host {
    ssh.clientCiphers = [ "aes256-gcm@openssh.com\nHost *" ];
  });
  sshSmBadDropIn = smCfg [ sshSmMod ] (host {
    ssh = {
      clientCiphers = ciphers;
      dropInName = "../evil.conf";
    };
  });
in
{
  results = [
    # ── timeZone ─────────────────────────────────────────────────────────────────────────────
    (check "system-basics/timezone-nixos-renders" (
      !(h.buildFails tzNixosOk) && tzNixosOk.time.timeZone == "America/New_York"
    ) "nixhost.timeZone on NixOS must render to time.timeZone")

    (check "system-basics/timezone-sm-renders" (
      !smFailsFor tzSmOk
      && toString tzSmOk.environment.etc.localtime.source == "/usr/share/zoneinfo/America/New_York"
      && tzSmOk.environment.etc.localtime.replaceExisting == true
    ) "nixhost.timeZone on system-manager must render /etc/localtime from the zoneinfo source")

    (check "system-basics/timezone-nixos-null-inert" (
      !(h.buildFails tzNixosNull)
    ) "nixhost.timeZone = null must build on NixOS and leave civil time unmanaged")

    (check "system-basics/timezone-sm-null-inert" (
      !(smFailsFor tzSmNull) && !(builtins.hasAttr "localtime" tzSmNull.environment.etc)
    ) "nixhost.timeZone = null must build on system-manager and declare no localtime entry")

    (check "system-basics/timezone-nixos-empty-refused" (h.buildFails tzNixosEmpty)
      "nixhost.timeZone = \"\" must fail the NixOS build"
    )

    (check "system-basics/timezone-sm-empty-refused" (smFailsFor tzSmEmpty)
      "nixhost.timeZone = \"\" must fail the system-manager build"
    )

    (check "system-basics/timezone-nixos-traversal-refused" (h.buildFails tzNixosTraversal)
      "nixhost.timeZone = \"../etc/passwd\" must fail the NixOS build"
    )

    (check "system-basics/timezone-sm-traversal-refused" (smFailsFor tzSmTraversal)
      "nixhost.timeZone = \"../etc/passwd\" must fail the system-manager build"
    )

    # ── hostname ─────────────────────────────────────────────────────────────────────────────
    (check "system-basics/hostname-nixos-renders" (
      !(h.buildFails hnNixosOk) && hnNixosOk.networking.hostName == "box-a"
    ) "nixhost.hostname on NixOS must render to networking.hostName")

    (check "system-basics/hostname-sm-renders-independent-of-name"
      (
        !smFailsFor hnSmOk
        && hnSmOk.environment.etc.hostname.text == "box-a\n"
        && hnSmOk.environment.etc.hostname.replaceExisting == true
      )
      "nixhost.hostname on system-manager must render /etc/hostname from nixhost.hostname, not nixhost.name"
    )

    (check "system-basics/hostname-nixos-null-inert" (
      !(h.buildFails hnNixosNull)
    ) "nixhost.hostname = null must build on NixOS and leave the hostname unmanaged")

    (check "system-basics/hostname-sm-null-inert" (
      !(smFailsFor hnSmNull) && !(builtins.hasAttr "hostname" hnSmNull.environment.etc)
    ) "nixhost.hostname = null must build on system-manager and declare no hostname entry")

    (check "system-basics/hostname-nixos-uppercase-refused" (h.buildFails hnNixosUpper)
      "nixhost.hostname = \"UPPERCASE\" must fail the NixOS build"
    )

    (check "system-basics/hostname-sm-uppercase-refused" (smFailsFor hnSmUpper)
      "nixhost.hostname = \"UPPERCASE\" must fail the system-manager build"
    )

    (check "system-basics/hostname-nixos-leading-dash-refused" (h.buildFails hnNixosBad)
      "nixhost.hostname = \"-bad\" must fail the NixOS build"
    )

    (check "system-basics/hostname-sm-leading-dash-refused" (smFailsFor hnSmBad)
      "nixhost.hostname = \"-bad\" must fail the system-manager build"
    )

    # ── sshClientCiphers ───────────────────────────────────────────────────────────────────
    (check "system-basics/ssh-ciphers-nixos-renders"
      (
        !(h.buildFails sshNixosOk)
        && sshNixosOk.programs.ssh.ciphers == ciphers
        && lib.hasInfix ciphersLine sshNixosOk.environment.etc."ssh/ssh_config".text
      )
      "nixhost.ssh.clientCiphers on NixOS must render programs.ssh.ciphers and the ssh_config Ciphers line"
    )

    (check "system-basics/ssh-ciphers-sm-custom-dropin"
      (
        !smFailsFor sshSmCustom
        &&
          lib.hasInfix ciphersLine
            sshSmCustom.environment.etc."ssh/ssh_config.d/00-custom-ciphers.conf".text
      )
      "nixhost.ssh.clientCiphers on system-manager must render the Ciphers line at the custom drop-in name"
    )

    (check "system-basics/ssh-ciphers-sm-default-dropin" (
      !smFailsFor sshSmDefault
      && builtins.hasAttr "ssh/ssh_config.d/00-nixhost-ciphers.conf" sshSmDefault.environment.etc
    ) "nixhost.ssh.clientCiphers on system-manager must default to the 00-nixhost-ciphers.conf drop-in")

    (check "system-basics/ssh-ciphers-nixos-empty-inert" (
      !(h.buildFails sshNixosEmpty) && sshNixosEmpty.programs.ssh.ciphers == null
    ) "an empty nixhost.ssh.clientCiphers must leave programs.ssh.ciphers at its default on NixOS")

    (check "system-basics/ssh-ciphers-sm-empty-inert" (
      !(smFailsFor sshSmEmpty)
      && !(builtins.hasAttr "ssh/ssh_config.d/00-nixhost-ciphers.conf" sshSmEmpty.environment.etc)
    ) "an empty nixhost.ssh.clientCiphers must write no drop-in on system-manager")

    (check "system-basics/ssh-ciphers-nixos-invalid-refused" (h.buildFails sshNixosBad)
      "a cipher entry containing a newline must fail the NixOS build"
    )

    (check "system-basics/ssh-ciphers-sm-invalid-refused" (smFailsFor sshSmBad)
      "a cipher entry containing a newline must fail the system-manager build"
    )

    (check "system-basics/ssh-ciphers-sm-invalid-dropin-refused" (smFailsFor sshSmBadDropIn)
      "nixhost.ssh.dropInName = \"../evil.conf\" must fail the system-manager build"
    )
  ];
}
