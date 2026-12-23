# Decision History:
# - 457adb6: replaced abraunegg/onedrive + syncthing with a system unit running rclone mount. I
#   don't recall why, but rclone is more portable across systems (e.g. NixOs and Android) and
#   storage backends. I also added a systemd service to symlink folders from mount to home
#   directory, so I can access them easily.
# - 4f56be1: migrated to home-manager's module for rclone.conf configuration management, removing my
#   custom systemd unit for rclone mount and replacing the systemd unit for symlinking with a user
#   unit.
# - 5869b11: created my own version of the configuration activation script to work around not being
#   able to persist secrets managed outside of home-manager
# - 4fa846f: replaced my custom activation script with a hack to persist rclone secrets using the
#   new systemd configuration script for rclone:
#   https://github.com/nix-community/home-manager/pull/7688#issuecomment-3217292389
# - 35d9209: disabled vfs refresh, since onedrive has been polling for changes well enough in recent
#   months to not need to workaround stale caches
# - f5ba42c: split OneDrive remote and symlink into separate options, since with immich I want to
#   run this on a server where I don't need symlinks in the home directory
# - 7d5d7dd: moved mount back to a system unit, run as my user, so that immich and other systemd
#   units can depend on it, but while keeping rclone config management in home-manager.
# - ba91782: removed inotify-driven symlink service that mirrored OneDrive into $HOME due to
#   fragility, stale references, and systemd lifecycle issues. Replaced it with explicit XDG user
#   directory mappings pointing directly at the rclone-mounted OneDrive path. This restores clear
#   boundaries between local state and cloud-backed data while simplifying mount behavior and
#   failure modes.
# - 46ee857: added reusable rclone bisync jobs for OneDrive subdirectories so services can run
#   against local disk while still mirroring cloud-backed data on a schedule.
# - 9b189b3: refactored OneDrive transfers into a direct src.dst operation model, folded mount into
#   operations, added copy support, and made enablement explicit per pair.
# - 68fcddf: fixed bisync first-run failure: mkWorkDir now includes a hash of src/dst so stale
#   listing files from previous configurations can't poison the *.lst check; --recover is no longer
#   passed during the initial --resync since it requires pre-existing listing files.
# - 6b6ef6e: emit exclude patterns for mount operations as well, since root OneDrive mounts need to
#   filter known-bad paths such as the Personal Vault.
# - 9cbd8ac: exclude OneDrive's Personal Vault from the root mounts. It cannot be listed through the
#   API and produces repeated invalidResourceId errors (rclone#8736).
# - a0fc96e: pass the vfs and dir-cache flags on the mount command line, where they are actually
#   honored. They were set in the [onedrive] remote config, but they are global flags rather than
#   backend options, so rclone silently ignored them. Also cap the vfs cache by size and minimum
#   free space so it cannot fill the root filesystem.
# - 20df0f4: rate-limit and time-bound every rclone operation. OneDrive throttles the concurrent
#   mount and bisync jobs, and FUSE requests block for the full retry window, which froze the
#   filesystem.
# - a76d50b: expire bisync lock files after 10m. An interrupted run left a lock that never expired,
#   so the job failed forever until it was deleted by hand. rclone renews the lock while a run is
#   active, so this only reclaims locks owned by dead processes.
# - b808cf3: run bisync jobs every 15m with jitter instead of every minute. The frequent cadence
#   hammered OneDrive alongside the mount and contributed to throttling. The 10m lock expiry stays
#   below the interval so a stranded lock is always reclaimed by the next run.
# - 6c90267: let the mount service recover from a wedged mount on its own. Restart unconditionally,
#   bound the stop with a timeout and hand rclone SIGINT so it unmounts, instead of requiring a
#   manual lazy unmount and restart.
# - 0819b1f: force rclone onto IPv4 and bound request retries. This host's IPv6 addresses go
#   deprecated while v6 connects to the internet fail, so rclone's IPv6 sockets black-hole and
#   stall every request until timeout. Binding to 0.0.0.0 sidesteps that, and shorter
#   --timeout/--low-level-retries keep one stalled request from holding the VFS lock for minutes.
# - 20f70ad: seed one-way syncs. A "sync" from a local source to a remote destination copies the
#   remote into the source with `--ignore-existing` before the first run, so an empty local
#   service directory cannot hide remote data. The seed is implicit and its unit is a read-only
#   output that the periodic sync waits for. A marker makes the seed one-shot so later local
#   changes are not re-seeded.
# - 89ebd4b: drop operation options every caller left at the same value. An operation is enabled
#   by its presence, all timed operations share one cadence, and unit names derive from the
#   operation name and type.
# - #######: mounting onedrive directly on each client resulted in poor performance, so we shift
#   the hub that hosts access from onedrive to charon, which exposes onedrive over webdav. Now
#   clients share a cache outside of onedrive, avoiding slow API calls and throttling.
{
  lib,
  pkgs,
  config,
  utils,
  ...
}:
{
  options.users.cjshearer.services.rclone = {
    operations = lib.mkOption {
      default = { };

      type = lib.types.attrsOf (
        lib.types.submodule (
          { name, config, ... }: {
            options = {
              src = lib.mkOption {
                type = lib.types.str;
                description = "Source path (local or remote).";
              };
              dst = lib.mkOption {
                type = lib.types.str;
                description = "Destination path (local or remote).";
              };
              operation = lib.mkOption {
                type = lib.types.enum [
                  "copy"
                  "sync"
                ];
              };
              exclude = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                default = [ ];
                description = ''
                  Exclude paths matching these glob patterns (passed as `--exclude` flags).
                  Applies to "copy" and "sync" operations.
                  To exclude a directory and all its contents, use a pattern like `dir/**`
                  or `/dir/**`. To exclude only the directory entry itself (not its children),
                  append a `/` separator, e.g. `dir/`.
                '';
              };
              seedUnit = lib.mkOption {
                type = lib.types.str;
                readOnly = true;
                default = "rclone-${name}-${config.operation}-seed.service";
                description = "Systemd unit name for this operation's seed step.";
              };
            };
          }
        )
      );
    };

    webdav = {
      server = {
        enable = lib.mkEnableOption "the WebDAV server for the OneDrive remote";
        host = lib.mkOption {
          type = lib.types.str;
          default = "charon";
          description = "Host name where the WebDAV server is reachable on the tailnet.";
        };
        port = lib.mkOption {
          type = lib.types.port;
          default = 8090;
          description = "TCP port the WebDAV server listens on.";
        };
        url = lib.mkOption {
          type = lib.types.str;
          readOnly = true;
          default = "http://${config.users.cjshearer.services.rclone.webdav.server.host}:${toString config.users.cjshearer.services.rclone.webdav.server.port}/";
          description = "URL of the WebDAV server clients mount.";
        };
      };
      mounts = lib.mkOption {
        description = "OneDrive paths to mount over the WebDAV server.";
        type = lib.types.attrsOf (
          lib.types.submodule {
            options = {
              enable = lib.mkEnableOption "this mount";
              remotePath = lib.mkOption {
                type = lib.types.strMatching "(/.*)?";
                default = "";
                description = "Path in the OneDrive remote to mount.";
              };
              mountPoint = lib.mkOption {
                type = lib.types.path;
                description = "Local directory to mount the remote path at.";
              };
              dirCacheTime = lib.mkOption {
                type = lib.types.strMatching "(off|([0-9]+(\\.[0-9]+)?(ns|us|µs|ms|s|m|h|d|w|M|y))+)";
                default = "24h";
                description = "How long rclone should cache directory listings.";
              };
              user = lib.mkOption {
                type = lib.types.str;
                default = "cjshearer";
                description = "User that owns the mount service and process.";
              };
            };
          }
        );
      };
    };
  };

  config =
    let
      webdav = config.users.cjshearer.services.rclone.webdav;
      rcloneBin = lib.getExe pkgs.rclone;
    in
    lib.mkMerge [
      {
        users.cjshearer.services.rclone.webdav.mounts.onedrive.mountPoint = "/mnt/onedrive";
      }

      # The OneDrive remote, its operations, and the WebDAV server that serves it.
      (lib.mkIf webdav.server.enable (
        let
          # The instance running WebDAV only has 200GB that isn't replicated, so we back it with a
          # more durable cloud service with greater storage capacity.
          webdavStorageBackend = "onedrive";

          # OneDrive throttles concurrent rclone processes, and IPv6 on charon is unreliable (global
          # addresses go deprecated while v6 connects to the internet fail), so rclone's default
          # IPv6 sockets black-hole and every request on them stalls until timeout. Bind to 0.0.0.0
          # to force IPv4, and bound request retries so one stalled request cannot hold a process
          # for minutes.
          onedriveArgs = [
            "--bind"
            "0.0.0.0"
            "--tpslimit"
            "10"
            "--tpslimit-burst"
            "1"
            "--timeout"
            "15s"
            "--contimeout"
            "10s"
            "--low-level-retries"
            "2"
            "--retries"
            "3"
          ];

          mkOperationUnits =
            name: opCfg:
            let
              opName = "rclone-${name}-${opCfg.operation}";
              srcRemote = builtins.match "^[^/][^:]*:.*" opCfg.src != null;
              dstRemote = builtins.match "^[^/][^:]*:.*" opCfg.dst != null;
              needsNetwork = srcRemote || dstRemote;
              seeded = opCfg.operation == "sync" && !srcRemote && dstRemote;

              excludeArgs = lib.concatMap (pattern: [
                "--exclude"
                pattern
              ]) opCfg.exclude;

              rcloneCmd = args: lib.escapeShellArgs ([ rcloneBin ] ++ args);
              transferArgs = [
                opCfg.operation
              ]
              ++ onedriveArgs
              ++ lib.optional (opCfg.operation == "copy") "--update"
              ++ excludeArgs
              ++ [
                opCfg.src
                opCfg.dst
              ];

              markerDir = "/home/cjshearer/.local/state/rclone";
              marker = "${markerDir}/${name}.seeded";

              mainScript = pkgs.writeShellScript "rclone-${name}" ''
                set -euo pipefail
                ${rcloneCmd ([ "mkdir" ] ++ onedriveArgs ++ [ opCfg.src ])}
                ${rcloneCmd ([ "mkdir" ] ++ onedriveArgs ++ [ opCfg.dst ])}
                exec ${rcloneCmd transferArgs}
              '';

              seedScript = pkgs.writeShellScript "rclone-${name}-seed" ''
                set -euo pipefail
                marker=${lib.escapeShellArg marker}
                if [ -e "$marker" ]; then
                  exit 0
                fi
                ${rcloneCmd (
                  [
                    "copy"
                    "--ignore-existing"
                  ]
                  ++ onedriveArgs
                  ++ excludeArgs
                  ++ [
                    opCfg.dst
                    opCfg.src
                  ]
                )}
                ${pkgs.coreutils}/bin/mkdir -p ${lib.escapeShellArg markerDir}
                ${pkgs.coreutils}/bin/touch "$marker"
              '';

              oneshotConfig = {
                User = "cjshearer";
                Type = "oneshot";
                TimeoutStartSec = "infinity";
              };
            in
            {
              services = {
                ${opName} = {
                  after = lib.optional needsNetwork "network-online.target" ++ lib.optional seeded opCfg.seedUnit;
                  requires = lib.optional seeded opCfg.seedUnit;
                  wants = lib.optional needsNetwork "network-online.target";
                  serviceConfig = oneshotConfig // {
                    ExecStart = mainScript;
                  };
                };
              }
              // lib.optionalAttrs seeded {
                "${opName}-seed" = {
                  wantedBy = [ "multi-user.target" ];
                  after = lib.optional needsNetwork "network-online.target";
                  wants = lib.optional needsNetwork "network-online.target";
                  serviceConfig = oneshotConfig // {
                    ExecStart = seedScript;
                  };
                };
              };
              timers.${opName} = {
                wantedBy = [ "timers.target" ];
                timerConfig = {
                  OnBootSec = "1m";
                  OnUnitInactiveSec = "15m";
                  RandomizedDelaySec = "1m";
                };
              };
            };
        in
        {
          systemd = lib.mkMerge (
            lib.mapAttrsToList mkOperationUnits config.users.cjshearer.services.rclone.operations
            ++ [
              {
                services.rclone-webdav = {
                  description = "rclone WebDAV server for OneDrive";
                  wantedBy = [ "multi-user.target" ];
                  after = [ "network-online.target" ];
                  wants = [ "network-online.target" ];
                  serviceConfig = {
                    User = "cjshearer";
                    CacheDirectory = "rclone-webdav";
                    Restart = "always";
                    RestartSec = "5s";
                    # OneDrive cannot list the Personal Vault through the API and emits repeated
                    # invalidResourceId errors (rclone#8736).
                    ExecStart = pkgs.writeShellScript "rclone-webdav-server" ''
                      exec ${rcloneBin} serve webdav ${webdavStorageBackend}: ${lib.escapeShellArgs onedriveArgs} \
                        --addr :${toString webdav.server.port} \
                        ${
                          lib.escapeShellArgs [
                            "--cache-dir"
                            "/var/cache/rclone-webdav"
                            "--vfs-cache-mode"
                            "full"
                            "--vfs-cache-max-size"
                            "20G"
                            "--vfs-cache-max-age"
                            "2w"
                            "--vfs-cache-min-free-space"
                            "10G"
                            "--dir-cache-time"
                            "24h"
                            "--poll-interval"
                            "30s"
                          ]
                        } \
                        --exclude ${lib.escapeShellArg "/Personal Vault/**"}
                    '';
                  };
                };
              }
            ]
          );

          # This assumes the operations are onedrive. If that changes, so should this configuration.
          home-manager.users.cjshearer.programs.rclone = {
            enable = true;
            remotes.${webdavStorageBackend} = {
              config = {
                delta = true;
                drive_type = "personal";
                type = "onedrive";
              };

              # this is a hack to persist rclone secrets that are not managed by home-manager:
              # https://github.com/nix-community/home-manager/pull/7688#issuecomment-3217292389
              secrets = lib.genAttrs [ "drive_id" "token" ] (key: ''
                $(
                tmp=$(mktemp)
                ${rcloneBin} config dump --config "$configPath" \
                  | ${lib.getExe pkgs.jq} -r '.${webdavStorageBackend}.${key} // empty' > "$tmp"
                echo "$tmp"
                )'');
            };
          };

          networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ webdav.server.port ];

          services.tailscale.serve.services.files.endpoints."tcp:443" =
            "http://127.0.0.1:${toString webdav.server.port}";
        }
      ))

      # Mount the WebDAV hub on client hosts.
      (
        let
          enabledMounts = lib.filterAttrs (_: cfg: cfg.enable) webdav.mounts;
          wrappers = "/run/wrappers/bin";
          unmount = path: "${wrappers}/fusermount3 -uz ${lib.escapeShellArg path}";
        in
        lib.mkIf (builtins.attrNames enabledMounts != [ ]) {
          assertions = [
            {
              assertion = config.services.tailscale.enable;
              message = "WebDAV is inaccessible without services.tailscale.enable";
            }
          ];

          # WebDAV clients talk to the server, not to OneDrive, so they only need the IPv4 bind.
          systemd.services = lib.mapAttrs' (
            name: cfg:
            lib.nameValuePair "rclone-webdav-${name}" {
              description = "Mount the ${webdav.server.host} WebDAV server at ${cfg.mountPoint}";
              wantedBy = [ "multi-user.target" ];
              after = [
                "network-online.target"
                "tailscaled.service"
              ];
              wants = [
                "network-online.target"
                "tailscaled.service"
              ];
              serviceConfig = {
                User = cfg.user;
                Environment = [
                  "PATH=${wrappers}:$PATH"
                ];
                Type = "notify";
                Restart = "on-failure";
                RestartSec = "15s";
                TimeoutStopSec = "15s";
                KillSignal = "SIGINT";
                ExecStartPre = [
                  "-${unmount cfg.mountPoint}"
                  (utils.escapeSystemdExecArgs [
                    (lib.getExe pkgs.curl)
                    "--fail"
                    "--silent"
                    "--show-error"
                    "--connect-timeout"
                    "3"
                    "--max-time"
                    "10"
                    webdav.server.url
                  ])
                ];
                ExecStart = utils.escapeSystemdExecArgs [
                  rcloneBin
                  "mount"
                  ":webdav:${cfg.remotePath}"
                  cfg.mountPoint
                  "--bind"
                  "0.0.0.0"
                  "--webdav-url"
                  webdav.server.url
                  "--webdav-vendor"
                  "other"
                  "--vfs-cache-mode"
                  "writes"
                  "--dir-cache-time"
                  cfg.dirCacheTime
                ];
                ExecStop = unmount cfg.mountPoint;
                ExecStopPost = "-${unmount cfg.mountPoint}";
              };
            }
          ) enabledMounts;

          home-manager.users.cjshearer.xdg.userDirs = lib.mkIf webdav.mounts.onedrive.enable {
            documents = "${webdav.mounts.onedrive.mountPoint}/Documents";
            music = "${webdav.mounts.onedrive.mountPoint}/Music";
            pictures = "${webdav.mounts.onedrive.mountPoint}/Pictures";
            videos = "${webdav.mounts.onedrive.mountPoint}/Videos";
          };
        }
      )
    ];
}
