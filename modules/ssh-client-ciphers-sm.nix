# SPDX-License-Identifier: MIT OR Apache-2.0
{ config, lib, ... }:

let
  cfg = config.nixhost.ssh;

  validCipher = c: builtins.match "[A-Za-z0-9@._+-]+" c != null;

  validDropIn = n: builtins.match "[A-Za-z0-9._-]+\\.conf" n != null && !(lib.hasInfix ".." n);
in
{
  options.nixhost.ssh.clientCiphers = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    example = [
      "aes256-gcm@openssh.com"
      "aes128-gcm@openssh.com"
      "chacha20-poly1305@openssh.com"
    ];
    description = "SSH client ciphers, in preference order. Empty leaves the client cipher list unmanaged by this module.";
  };

  options.nixhost.ssh.dropInName = lib.mkOption {
    type = lib.types.str;
    default = "00-nixhost-ciphers.conf";
    description = "Filename rendered under /etc/ssh/ssh_config.d/ on system-manager hosts.";
  };

  config = lib.mkIf (cfg.clientCiphers != [ ]) {
    assertions = [
      {
        assertion = lib.all validCipher cfg.clientCiphers;
        message = "nixhost.ssh.clientCiphers entries must be valid cipher names (got ${builtins.toJSON cfg.clientCiphers})";
      }
      {
        assertion = validDropIn cfg.dropInName;
        message = "nixhost.ssh.dropInName must be a plain .conf filename (got ${builtins.toJSON cfg.dropInName})";
      }
    ];
    environment.etc."ssh/ssh_config.d/${cfg.dropInName}".text = ''
      # Managed by nixhost.
      Ciphers ${lib.concatStringsSep "," cfg.clientCiphers}
    '';
  };
}
