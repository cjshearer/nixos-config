{
  lib,
  config,
  pkgs,
  ...
}:
let
  qbitSeedUnit = config.users.cjshearer.services.rclone.operations.qbittorrent.seedUnit;
in
lib.mkIf config.services.qbittorrent.enable {
  services.qbittorrent = {
    package =
      (pkgs.qbittorrent-nox.override {
        # qbittorrent 5.2.4 still uses libtorrent's 2.0 API.
        libtorrent-rasterbar = pkgs.libtorrent-rasterbar-2_0_x;
      }).overrideAttrs
        (old: {
          version = "5.2.4";
          src = old.src.override {
            rev = "release-5.2.4";
            hash = "sha256-HCfcwO8GEi4Ixfa+Ue2vgWyp407R3VDGRoLxUqJl1eM=";
          };
        });
    user = "cjshearer";
    group = "users";
    profileDir = "/home/cjshearer/.local/share/qBittorrent";
    serverConfig = {
      LegalNotice.Accepted = true;
      Preferences.Downloads.SavePath = "/home/cjshearer/onedrive-uploads";
      Preferences.Downloads.TempPath = "/tmp/qbittorrent/downloads";
      Preferences.Downloads.TempPathEnabled = true;
      Preferences.WebUI.AuthSubnetWhitelist = "100.64.0.0/10";
      Preferences.WebUI.AuthSubnetWhitelistEnabled = true;
      Preferences.WebUI.LocalHostAuth = false;
    };
  };

  services.tailscale.serve.services.torrent.endpoints."tcp:443" =
    "http://127.0.0.1:${builtins.toString config.services.qbittorrent.webuiPort}";

  systemd.services.qbittorrent.serviceConfig.PrivateUsers = lib.mkForce false;
  systemd.services.qbittorrent.serviceConfig.ProtectHome = lib.mkForce false;
  systemd.services.qbittorrent.after = lib.mkAfter [ qbitSeedUnit ];
  systemd.services.qbittorrent.requires = lib.mkAfter [ qbitSeedUnit ];

  users.cjshearer.services.rclone.operations.qbittorrent = {
    src = "/home/cjshearer/.local/share/qBittorrent";
    dst = "onedrive:/app/qBittorrent";
    operation = "sync";
  };

  users.cjshearer.services.rclone.operations.onedrive-uploads = {
    src = "/home/cjshearer/onedrive-uploads";
    dst = "onedrive:/";
    operation = "copy";
  };
}
