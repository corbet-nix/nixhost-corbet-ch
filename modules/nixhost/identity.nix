# SPDX-License-Identifier: MIT OR Apache-2.0
# Identity: `nixhost.name` plus the `stance` fact table (`backend`, `flavour`, `provider`,
# `class`, `role`). Facts only -- nothing here is derived from them; the domain that owns a
# knob owns the derivation (see the one-way-rule note on `class`/`role` below).
{ lib, ... }:

with lib;

{
  options.nixhost = {
    name = mkOption {
      type = types.str;
      example = "fileserver";
      description = ''
        The namespace root: the first path segment of every fact this family can state about
        this host (`<name>.storage.disks.solid0`, `<name>.cpu.microarch`, ...). Required, with
        NO default, on purpose: this is the one field a sensible-looking guess is actively
        dangerous for. A default of, say, `"host"` would type-check on every machine
        simultaneously -- silently giving every host the SAME namespace root, so a
        cross-host reference resolved against one machine's data would resolve just as
        "successfully" against another's. There is no safe default for a value whose entire
        job is to be unique.
      '';
    };

    stance = {
      backend = mkOption {
        type = types.enum [
          "nixos"
          "system-manager"
          "nix-darwin"
        ];
        example = "nixos";
        description = ''
          Which of the three backends this file is actually loaded as on this host --
          `nixosModules.nixhost`, `systemManagerModules.nixhost`, or `darwinModules.nixhost`
          (see flake.nix). Required, with no default: this module cannot detect which backend
          composed it without depending on a backend-specific primitive in its OWN option
          surface, which is exactly the thing that would break loading it under the other two
          (see this file's header). A caller states the fact it already knows -- which flake
          output it imported -- rather than this module guessing wrong for the two backends it
          was not loaded under.
        '';
      };

      flavour = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "nixnas";
        description = ''
          The distribution/appliance flavour layered on top of `backend`, in whatever
          vocabulary the operator importing this module actually uses (this family's own repos
          happen to include appliance-flavour projects named things like `nixnas` or `nixarch`
          -- shown here purely as an example spelling, never as a fixed catalogue: a different
          operator's flavours are its own to name). `null` (the default) is the correct, final
          answer for a plain host with no such layer, not a placeholder for "not yet decided".
        '';
      };

      provider = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "metal";
        description = ''
          Where this host actually runs, in whatever vocabulary the operator uses (bare metal, an
          LXC container, a cloud VM -- `"metal"`/`"lxc"`/`"gce"`/`"vultr"` shown only as example
          spellings, an open set that grows by using a new one, never a fixed enum). `null` (the
          default) means this fact simply is not tracked for this host, not that it is unknown.
        '';
      };

      # ── class and role: FACTS ONLY. Nothing here may derive from them. ──────────────────────
      #
      # These two exist because consuming domains need to branch on them, and every domain that
      # needs the answer would otherwise carry its own per-host copy -- which is exactly how one
      # fact ends up typed in five places and drifting in four.
      #
      # ⚠ THE ONE-WAY RULE, and it is why these are declared here and derived nowhere here: the
      # moment this module turns `class` into a value -- a zram percentage, a cgroup weight, a
      # journald cap -- it stops being a fact table and becomes a policy engine with an opinion,
      # and every consumer inherits that opinion whether or not it wanted it. The domain that
      # owns the knob owns the derivation: nixram decides what a memory class implies for zram,
      # a storage domain decides what it implies for a scrub cadence. Enums and quantities in;
      # nothing computed from them lives here.
      #
      # Free-form strings rather than an enum, deliberately, for the same reason as `flavour` and
      # `provider` above: a public module has no business fixing one operator's tier vocabulary.
      class = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "standard";
        description = ''
          The capability tier this host belongs to, in the operator's own vocabulary (something
          like `"tiny"`/`"standard"`/`"fat"`, shown as example spellings only -- an open set,
          never a fixed enum).

          What breaks without it: every domain that must scale a value to the size of the machine
          -- a memory subsystem sizing swap, a deploy pipeline deciding whether a host can afford
          to build in place or must receive a prebuilt image -- has to answer "how big is this
          host" for itself. In practice that means each one grows its own per-host table, and
          those tables drift silently, because nothing compares them. Declared once here, they
          all read the same answer.

          This module never derives anything from it. See the header comment above.
        '';
      };

      role = mkOption {
        type = types.nullOr types.str;
        default = null;
        example = "proxy";
        description = ''
          What this host is FOR, in the operator's own vocabulary -- again an open set, never an
          enum.

          What breaks without it: role-keyed policy has nowhere to key off, so "this is the mail
          host" ends up implicit in which modules happen to be imported. That is unstateable and
          therefore uncheckable -- no assertion can compare a host's intended role against what
          it actually got, because the intent was never written down anywhere.

          Distinct from `class` on purpose: two hosts can share a capability tier and do entirely
          unrelated jobs, and collapsing the two into one field forces exactly the kind of
          per-host special-casing this table exists to remove.
        '';
      };
    };
  };
}
