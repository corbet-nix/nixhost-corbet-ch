# SPDX-License-Identifier: MIT OR Apache-2.0
{ config, lib, ... }:
{
  options.nixhost.logindFollowsBus.enable = lib.mkEnableOption "bind systemd-logind lifecycle to dbus and dbus-broker so logind restarts with the system bus instead of holding a dead connection";

  config = lib.mkIf config.nixhost.logindFollowsBus.enable {
    systemd.services.systemd-logind = {
      partOf = [
        "dbus.service"
        "dbus-broker.service"
      ];
      after = [
        "dbus.service"
        "dbus-broker.service"
      ];
    };
  };
}
