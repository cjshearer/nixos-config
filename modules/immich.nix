{
  lib,
  pkgs,
  config,
  ...
}:
let
  immichLocalPath = "/var/lib/immich";
  immichSeedUnit = config.users.cjshearer.services.rclone.operations.immich.seedUnit;
in
# https://github.com/simonwjackson/mountainous/blob/main/modules/nixos/services/photos/default.nix
# https://github.com/sarveshrulz/nixos_config/blob/main/system/raspberrypi/users/sarvesh/home.nix
# https://github.com/simisimis/s/blob/4b39dccbc5bc850572e7eab40aa9b6dcd20efe65/hosts/kouti/proxy.nix#L348-L360
# state can be removed with:
# sudo rm -rf /var/lib/{immich,postgresql,redis-immich} /var/cache/immich/
lib.mkIf config.services.immich.enable {
  services.immich.database.name = "cjshearer";
  services.immich.database.user = "cjshearer";
  services.immich.group = "users";
  services.immich.host = "127.0.0.1";
  services.immich.mediaLocation = immichLocalPath;
  services.immich.user = "cjshearer";

  services.postgresql.package = pkgs.postgresql_19;
  services.tailscale.enable = true;

  systemd.services.immich-server.after = [ immichSeedUnit ];
  systemd.services.immich-server.requires = [ immichSeedUnit ];
  services.tailscale.serve.services.photos.endpoints."tcp:443" =
    "http://127.0.0.1:${builtins.toString config.services.immich.port}";

  users.cjshearer.services.rclone.operations.immich = {
    src = immichLocalPath;
    dst = "onedrive:/app/immich";
    operation = "sync";
  };
}
