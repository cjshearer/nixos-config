{
  prev,
  ...
}:
# replace with upstream when this is merged: https://github.com/NixOS/nixpkgs/pull/539280
# tracking issue: https://github.com/NixOS/nixpkgs/issues/539200
assert
  prev.lib.assertMsg
    (prev.lix.version == "2.95.4")
    "lix: upstream moved past 2.95.4; check whether PR #539280 has landed and drop this overlay";
prev.lix.overrideAttrs (old: {
  patches = (old.patches or [ ]) ++ [
    (prev.fetchpatch2 {
      name = "lix-2.95-cpuid-seccomp.patch";
      url = "https://gerrit.lix.systems/changes/lix~6114/revisions/1/patch?download&raw";
      hash = "sha256-2J7INu0Ov9bZ/NxelYdlykWcOY1/8PzJXiVXMD1C9JQ=";
    })
  ];
})
