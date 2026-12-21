# SPDX-License-Identifier: MIT OR Apache-2.0
{ config, lib, ... }:

let
  cfg = config.nixhost.hostname;

  validHostname =
    h: lib.stringLength h <= 63 && builtins.match "[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?" h != null;
in
{
  options.nixhost.hostname = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    example = "box-a";
    description = "OS hostname to declare on the host. Deliberately separate from nixhost.name (the fact namespace root) and never defaulted from it; null leaves the hostname unmanaged by this module.";
  };

  config = lib.mkIf (cfg != null) {
    assertions = [
      {
        assertion = validHostname cfg;
        message = "nixhost.hostname must be a lowercase DNS label of 1..63 characters (got ${builtins.toJSON cfg})";
      }
    ];
    environment.etc."hostname" = {
      replaceExisting = true;
      text = "${cfg}\n";
    };
  };
}
