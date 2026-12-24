{
  lib,
  pkgsCross,
  wslBinaryPath ? "/bin/sh",
  wslDistribution ? "NixOS",
}:
let
  binaryName = builtins.baseNameOf wslBinaryPath;
  shimName = "${binaryName}.exe";
in
pkgsCross.mingw-msvcrt-x86_64.stdenv.mkDerivation {
  pname = "wsl-exec-shim-${binaryName}";
  version = "1";

  src = ./shim.c;
  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    mkdir -p "$out/bin"
    "$CC" -municode -O2 -Wall -Wextra ${
      lib.escapeShellArgs [
        "-DWSL_DISTRIBUTION=L${builtins.toJSON wslDistribution}"
        "-DWSL_BINARY=L${builtins.toJSON wslBinaryPath}"
      ]
    } "$src" -o "$out/bin/"${lib.escapeShellArg shimName}
  '';

  meta = {
    description = "Windows executable shim for running Linux tools through WSL";
    mainProgram = shimName;
    platforms = lib.platforms.windows;
  };
}
