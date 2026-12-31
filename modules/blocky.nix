{ config, lib, ... }:
{
  config = lib.mkIf config.services.blocky.enable {
    services.blocky = {
      settings = {
        ports.dns = 53;

        bootstrapDns = [
          { upstream = "1.1.1.1"; }
          { upstream = "9.9.9.9"; }
        ];

        upstreams = {
          init.strategy = "fast";

          groups.default = [
            "https://cloudflare-dns.com/dns-query"
            "https://dns.quad9.net/dns-query"
          ];
        };

        blocking = {
          denylists.hagezi = [
            "https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/wildcard/pro.txt"
            "https://cdn.jsdelivr.net/gh/hagezi/dns-blocklists@latest/wildcard/tif.txt"
          ];

          clientGroupsBlock.default = [ "hagezi" ];

          loading = {
            strategy = "fast";

            downloads = {
              timeout = "60s";
              readTimeout = "60s";
              writeTimeout = "60s";
              attempts = 3;
              cachePath = "/var/cache/blocky";
            };
          };
        };
      };
    };

    networking.firewall.interfaces.tailscale0 = {
      allowedTCPPorts = [ 53 ];
      allowedUDPPorts = [ 53 ];
    };
  };
}
