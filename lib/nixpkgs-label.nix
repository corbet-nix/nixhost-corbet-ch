# SPDX-License-Identifier: MIT OR Apache-2.0
# lib/nixpkgs-label.nix -- `lib.civilDate` and `lib.nixpkgsVersionSuffix`
#
# Derive a deterministic `system.nixos.versionSuffix` from the locked nixpkgs
# `lastModified` timestamp in a consumer flake's `flake.lock`, instead of
# builder fetch metadata. Pure functions over plain data; no `pkgs`.
{ lib }:

let
  # Howard Hinnant's civil-from-days algorithm: Unix timestamp (seconds >= 0) -> "YYYYMMDD" UTC.
  civilDate =
    secs:
    assert builtins.isInt secs && secs >= 0;
    let
      z = secs / 86400 + 719468;
      era = z / 146097;
      doe = z - era * 146097;
      yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
      doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
      mp = (5 * doy + 2) / 153;
      d = doy - (153 * mp + 2) / 5 + 1;
      m = if mp < 10 then mp + 3 else mp - 9;
      y = yoe + era * 400 + (if m <= 2 then 1 else 0);
      pad = n: lib.fixedWidthString 2 "0" (toString n);
    in
    "${toString y}${pad m}${pad d}";

  nixpkgsVersionSuffix =
    { lock, rev }:
    let
      nodes = lib.attrValues (lock.nodes or { });
      node =
        if rev == null then
          null
        else
          lib.findFirst (
            n: ((n.locked or { }).rev or "") == rev && ((n.locked or { }).repo or "") == "nixpkgs"
          ) null nodes;
    in
    if node == null || !((node.locked or { }) ? lastModified) then
      null
    else
      ".${civilDate node.locked.lastModified}.${builtins.substring 0 7 rev}";
in
{
  inherit civilDate nixpkgsVersionSuffix;
}
