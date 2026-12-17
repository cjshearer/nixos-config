{
  lib,
  ...
}:
{
  system.autoUpgrade.allowReboot = true;
  system.autoUpgrade.enable = true;
  # TODO: revert me before pushing to main!
  system.autoUpgrade.flake = lib.mkDefault "github:cjshearer/nixos-config/secretspec";
  system.autoUpgrade.rebootWindow = {
    lower = "01:00";
    upper = "05:00";
  };
  system.autoUpgrade.upgrade = false;
}
