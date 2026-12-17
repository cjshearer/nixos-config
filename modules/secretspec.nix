{
  lib,
  config,
  ...
}:
let
  keepassMountPoint = "/mnt/keepass";
  cfg = config.services.secretspec;
in
{
  # While the upstream SecretSpec PR can already restart system units whose secret or template
  # changes (its NixOS refresh runs as root and calls `systemctl try-restart` on the consuming
  # unit), it can't restart a consuming user unit NixOS refresh. The NixOS module treats `units` as
  # system units and orders them after `secretspec.service`; the Home Manager module handles user
  # units only because its refresh runs as that user.
  #
  # This option bridges that gap for templates owned by a user. Ideally, something like this belongs
  # upstream, where maybe a reload target says which manager/user owns the unit or accepts a reload
  # command, such that the consumer module only declares the template, owner, and unit to restart.
  options.services.secretspec.userTemplates = lib.mkOption {
    default = { };
    description = ''
      Templates owned by a Home Manager user and restarted by that user's
      systemd user manager when their rendered content changes.
    '';
    type = lib.types.attrsOf (
      lib.types.submodule {
        options = {
          user = lib.mkOption {
            type = lib.types.str;
            description = "Username that owns the rendered template and user unit.";
          };

          service = lib.mkOption {
            type = lib.types.str;
            description = "User unit restarted when the rendered template changes.";
          };

          content = lib.mkOption {
            type = lib.types.str;
            description = "Template text passed through to services.secretspec.templates.";
          };
        };
      }
    );
  };

  config = lib.mkIf cfg.enable {
    services.secretspec = {
      manifest = ../secretspec.toml;
      buildFeatures = [
        "cli"
        "kdbx"
      ];
      useSystemdActivation = true;
      templates = lib.mapAttrs (name: template: {
        inherit (template) content;
        owner = template.user;
        units = [ "secretspec-restart-${name}.service" ];
      }) cfg.userTemplates;
    };

    systemd.tmpfiles.rules = [
      "d ${keepassMountPoint} 0700 root root -"
    ];

    systemd.services =
      lib.mapAttrs' (
        name: template:
        lib.nameValuePair "secretspec-restart-${name}" {
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "-${config.systemd.package}/bin/systemctl --machine=${template.user}@.host --user try-restart --no-block ${template.service}";
          };
        }
      ) cfg.userTemplates
      // {
        secretspec = {
          after = [ "rclone-webdav-keepass.service" ];
          requires = [ "rclone-webdav-keepass.service" ];
          serviceConfig.ReadWritePaths = [ keepassMountPoint ];
        };
      };

    users.cjshearer.services.rclone.webdav.mounts.keepass = {
      enable = true;
      remotePath = "/app/keepass";
      mountPoint = keepassMountPoint;
      dirCacheTime = "1m";
      user = "root";
    };
  };
}
