{
  prev,
  ...
}:
# replace with upstream when this reaches nixpkgs-unstable:
# https://github.com/NixOS/nixpkgs/pull/607160
assert
  prev.lib.assertMsg
    (prev.solaar.version == "1.1.20")
    "solaar: upstream moved past 1.1.20; check whether PR #607160 is in nixpkgs-unstable and drop this overlay";
prev.solaar.override {
  python3Packages = prev.python3Packages.overrideScope (
    self: super: {
      hid-parser = super.hid-parser.overridePythonAttrs (old: {
        # Works with flit 4 since it uses the [project] table.
        postPatch = (old.postPatch or "") + ''
          substituteInPlace pyproject.toml \
            --replace-fail "'flit_core >=3.2,<4'" "'flit_core'"
        '';
      });
    }
  );
}
