{
  prev,
  ...
}:
# replace with upstream when this is fixed:
# https://github.com/NixOS/nixpkgs/issues/576232
assert
  prev.lib.assertMsg
    (prev.discord.version == "1.0.171")
    "discord: upstream moved past 1.0.171; check whether issue #576232 is resolved and drop this overlay";
prev.discord.override {
  unwrappedDiscord = prev.discord.unwrappedDiscord.overrideAttrs (old: {
    nativeBuildInputs = old.nativeBuildInputs ++ [ prev.jq ];
    postInstall = (old.postInstall or "") + ''
      jq --arg root "$out/opt/Discord/modules" '. + { disableUpdater: true, localModulesRoot: $root }' \
        "$out/opt/Discord/resources/build_info.json" > build_info.json
      install -m444 build_info.json "$out/opt/Discord/resources/build_info.json"
    '';
  });
}
