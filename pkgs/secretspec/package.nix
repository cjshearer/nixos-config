{
  prev,
  stdenv,
  secretspecFlake,
  ...
}:
# replace with upstream when this is merged:
# https://github.com/cachix/secretspec/pull/569
assert
  prev.lib.assertMsg
    (prev.secretspec.version == "0.22.0")
    "secretspec: nixpkgs moved past 0.22.0; check PR #569. If merged: point the secretspec input at github:cachix/secretspec and drop pkgs/secretspec and secretspecFlake overlay arg.";
secretspecFlake.packages.${stdenv.hostPlatform.system}.default.override {
  buildFeatures = [
    "cli"
    "kdbx"
  ];
}
