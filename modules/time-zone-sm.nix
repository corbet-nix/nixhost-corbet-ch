# SPDX-License-Identifier: MIT OR Apache-2.0
{ config, lib, ... }:

let
  cfg = config.nixhost.timeZone;

  validTimeZone =
    tz: builtins.match "[A-Za-z0-9._+-]+(/[A-Za-z0-9._+-]+)*" tz != null && !(lib.hasInfix ".." tz);
in
{
  options.nixhost.timeZone = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    example = "UTC";
    description = "IANA time zone identifier applied to the host (null leaves civil time unmanaged by this module).";
  };

  config = lib.mkIf (cfg != null) {
    assertions = [
      {
        assertion = validTimeZone cfg;
        message = "nixhost.timeZone must be a valid IANA time zone name (got ${builtins.toJSON cfg})";
      }
    ];
    environment.etc."localtime" = {
      # A string, not a path literal, so evaluation never inspects the build host's zoneinfo.
      source = "/usr/share/zoneinfo/${cfg}";
      replaceExisting = true;
    };
  };
}
