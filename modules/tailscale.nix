{
  lib,
  config,
  ...
}:
let
  isServer = builtins.elem config.networking.hostName [ "charon" ];
  serveServices = config.services.tailscale.serve.services;
  tailscaleBin = lib.getExe config.services.tailscale.package;
in
{
  config = lib.mkIf config.services.tailscale.enable {
    services.tailscale.extraSetFlags = [
      "--accept-routes"
      "--ssh"
    ]
    ++ lib.optionals isServer [
      "--advertise-connector"
      "--advertise-exit-node"
    ];

    services.tailscale.extraUpFlags = lib.optionals isServer [
      "--advertise-tags=tag:server"
    ];

    services.tailscale.useRoutingFeatures = if isServer then "server" else "client";

    # https://tailscale.com/docs/reference/best-practices/performance#linux-optimizations-for-subnet-routers-and-exit-nodes
    systemd.network.links."50-tailscale" = lib.mkIf isServer {
      matchConfig.Type = "ether";

      linkConfig = {
        GenericReceiveOffloadList = false; # rx-gro-list off
        GenericReceiveOffloadUDPForwarding = true; # rx-udp-gro-forwarding on
      };
    };

    # The upstream module uses `serve set-config`, which infers the listener
    # protocol from the target. It therefore cannot recreate an HTTPS listener
    # backed by an HTTP server and fails with "port 443 is already serving
    # https" (https://github.com/tailscale/tailscale/issues/18381). Use NixOS's
    # native serve implementation until this is fixed.
    services.tailscale.serve.enable = lib.mkForce false;

    systemd.services.tailscale-serve = lib.mkIf (serveServices != { }) {
      description = "Tailscale Serve configuration";

      after = [ "tailscaled.service" ];
      requires = [ "tailscaled.service" ];
      wantedBy = [ "tailscaled.service" ];

      serviceConfig = {
        Type = "oneshot";
        ExecStartPre = "${tailscaleBin} wait";
        ExecStart = lib.flatten (
          lib.mapAttrsToList (
            name: service:
            lib.mapAttrsToList (
              endpoint: target:
              "${tailscaleBin} serve --bg${
                lib.optionalString isServer " --service=svc:${name}"
              } ${
                {
                  http = "--https";
                  https = "--https";
                  tcp = "--tcp";
                  "tls-terminated-tcp" = "--tls-terminated-tcp";
                }
                .${builtins.head (lib.splitString ":" target)}
              }=${lib.last (lib.splitString ":" endpoint)} ${lib.escapeShellArg target}"
            ) service.endpoints
          ) serveServices
        );
        # We reset node-level serve config on stop because it lives in
        # tailscaled and would otherwise outlive the unit, but unlike a
        # service it can only be cleared all at once.
        ExecStop =
          if isServer then
            lib.mapAttrsToList (
              name: _:
              "${tailscaleBin} serve drain svc:${name}"
            ) serveServices
          else
            [ "${tailscaleBin} serve reset" ];
        RemainAfterExit = true;
      };
    };
  };
}
