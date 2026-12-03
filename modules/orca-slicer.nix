{
  home-manager.sharedModules = [
    (
      {
        lib,
        pkgs,
        config,
        ...
      }:
      {
        options.programs.orca-slicer.enable = lib.mkEnableOption "orca-slicer";

        config = lib.mkIf config.programs.orca-slicer.enable {
          home.packages = [ pkgs.orca-slicer ];
        };
      }
    )
  ];
}
