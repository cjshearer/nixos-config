{
  config,
  lib,
  pkgs,
  zed-extensions,
  ...
}:
{
  home-manager.sharedModules = [
    (
      {
        config,
        osConfig,
        lib,
        ...
      }:
      let
        cfg = config.programs.gram;
      in
      {
        options.programs.gram.installRemoteServer = lib.mkEnableOption "install the Gram executable, for use with a remote client";

        config = lib.mkIf (cfg.enable || cfg.installRemoteServer) {
          home.file.${if osConfig.wsl.enable then ".gram_wsl_server" else ".gram_server"} =
            lib.mkIf cfg.installRemoteServer
              {
                recursive = true;
                source = "${pkgs.gram.remote_server}/bin";
              };

          # We match a font available in Windows to keep a consistent cross-platform experience
          home.packages = [ (lib.mkIf (!osConfig.wsl.enable) pkgs.cascadia-code) ];

          programs.gram = {
            extensionPackages = (
              with zed-extensions.legacyPackages.${pkgs.stdenv.hostPlatform.system}.zed-extensions;
              [
                biome
                codebook
                csharp
                gotmpl
                rumdl
                warm-burnout-theme
              ]
            );

            keymaps = [
              {
                bindings."ctrl-j" = "terminal_panel::Toggle";
                context = "Workspace";
              }
              {
                bindings."ctrl-w" = null;
                context = "Workspace && !Terminal";
              }
              {
                bindings = {
                  "alt-left" = [
                    "editor::MoveToBeginningOfLine"
                    {
                      stop_at_indent = true;
                      stop_at_soft_wraps = true;
                    }
                  ];
                  "alt-q" = "editor::Rewrap";
                  "alt-right" = [
                    "editor::MoveToEndOfLine"
                    { stop_at_soft_wraps = true; }
                  ];
                };
                context = "Editor";
              }
            ];

            settings = {
              # We attempt to match the look of vscode across platforms
              buffer_font_family = "Cascadia Mono";
              buffer_font_size = 15;
              buffer_font_weight = 350;
              buffer_line_height.custom = 1.35;

              languages = {
                JavaScript.inlay_hints.enabled = true;
                Markdown = {
                  formatter.language_server.name = "rumdl";
                  language_servers = [ "rumdl" ];
                  preferred_line_length = 80;
                };
                Nix.formatter.external.command = lib.getExe pkgs.nixfmt;
              };

              dap.Delve.binary = lib.getExe pkgs.delve;
              dap.netcoredbg.binary = lib.getExe pkgs.netcoredbg;

              lsp = {
                basedpyright.binary.arguments = [ "--stdio" ];
                basedpyright.binary.path = lib.getExe' pkgs.basedpyright "basedpyright-langserver";

                bash-language-server.binary.arguments = [ "start" ];
                bash-language-server.binary.path = lib.getExe pkgs.bash-language-server;

                biome.binary.arguments = [ "lsp-proxy" ];
                biome.binary.path = lib.getExe pkgs.biome;

                codebook.binary.arguments = [ "serve" ];
                codebook.binary.path = lib.getExe pkgs.codebook;
                codebook.initialization_options.diagnosticSeverity = "hint";

                gopls.binary.arguments = [ "-mode=stdio" ];
                gopls.binary.path = lib.getExe pkgs.gopls;

                json-language-server.binary.arguments = [ "--stdio" ];
                json-language-server.binary.path = lib.getExe pkgs.vscode-json-languageserver;

                nil.binary.path = lib.getExe pkgs.nil;
                package-version-server.binary.path = lib.getExe pkgs.package-version-server;

                roslyn.binary.arguments = [
                  "--stdio"
                  "--autoLoadProjects"
                ];
                roslyn.binary.path = lib.getExe pkgs.roslyn-ls;

                ruff.binary.arguments = [ "server" ];
                ruff.binary.path = lib.getExe pkgs.ruff;

                rumdl.binary.arguments = [ "server" ];
                rumdl.binary.path = lib.getExe pkgs.rumdl;

                rust-analyzer.binary.path = lib.getExe pkgs.rust-analyzer;

                tombi.binary.arguments = [ "lsp" ];
                tombi.binary.path = lib.getExe pkgs.tombi;

                vtsls.binary.arguments = [ "--stdio" ];
                vtsls.binary.path = lib.getExe pkgs.vtsls;
                vtsls.settings = {
                  javascript.updateImportsOnFileMove.enabled = "always";
                  typescript.updateImportsOnFileMove.enabled = "always";
                };

                yaml-language-server.binary.arguments = [ "--stdio" ];
                yaml-language-server.binary.path = lib.getExe pkgs.yaml-language-server;
              };

              node.path = lib.getExe pkgs.nodejs;
              node.npm_path = lib.getExe' pkgs.nodejs "npm";

              minimap.show = "always";

              preferred_line_length = 100;
              soft_wrap = "preferred_line_length";
              tab_size = 2;

              terminal.dock = "right";

              theme = "Warm Burnout Dark";

              # less intrusive indicators for info
              theme_overrides."Warm Burnout Dark".info = "#746a60";
              theme_overrides."Warm Burnout Dark".syntax = {
                "constant.builtin".color = "#90aec0";
                "variable.member".color = "#ffb454";
              };

              ui_font_size = 15;
            };
          };

          # Gram writes to settings.jsonc to store recent project paths, so we place our
          # settings in global_settings.jsonc instead of clobbering the recent projects.
          xdg.configFile."gram/global_settings.jsonc".source =
            (pkgs.formats.json { }).generate "gram-global-settings.jsonc"
              cfg.settings;
          xdg.configFile."gram/settings.jsonc".enable = lib.mkForce false;
          home.activation.gramSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
            settingsFile="$HOME/.config/gram/settings.jsonc"
            if [[ ! -e "$settingsFile" ]]; then
              run mkdir -p "$(dirname "$settingsFile")"
              run sh -c 'printf "{}\n" > "$1"' _ "$settingsFile"
            fi
          '';

          xdg.configFile."rumdl/rumdl.toml".source = (pkgs.formats.toml { }).generate "rumdl.toml" {
            global.extend-enable = [ "MD060" ];
            MD060.style = "aligned";
          };
        };
      }
    )
  ];

  windows.files =
    let
      user = config.home-manager.users.${config.wsl.defaultUser};
      settings = user.programs.gram.settings;
      binaries = lib.collect (
        value: builtins.isString value && lib.hasPrefix "${builtins.storeDir}/" value
      ) settings;
      # Windows can invoke Linux commands with `wsl <command>`, which we could do without shims if
      # all Gram settings for binaries provided the option to control arguments passed (as you can
      # for LSPs), but they do not, so we wrap each binary in one that internally calls `wsl`.
      shims = map (
        binary:
        lib.fix (shim: {
          key = "gram-wsl-shim-${shim.basename}";
          inherit binary;
          basename = builtins.unsafeDiscardStringContext (builtins.baseNameOf binary);
          package = pkgs.wsl-exec-shim.override { wslBinaryPath = binary; };
        })
      ) binaries;
    in
    lib.mkIf (config.wsl.enable && user.programs.gram.installRemoteServer) (
      {
        # We could also try using `GRAM_SYSTEM_EXTENSIONS_DIR` to change where the Windows client
        # reads extensions from, pointing it to the network mount path for the linux extensions, but
        # that would slow the editor's load times at best, and make it fail to load at worst.
        gramExtensions = {
          destination = "AppData/Local/Gram/extensions/installed/";
          source =
            pkgs.symlinkJoin {
              name = "gram-windows-extensions";
              paths = user.programs.gram.extensionPackages;
            }
            + "/share/zed/extensions/";
        };
        # Because we cannot place a symlink to this file on the Windows host without elevated
        # permissions, like we do in NixOS, we settle for placing a copy on activation that is made
        # read-only to prevent modification, retaining the consistency guarantees we get in NixOS.
        # We would write to the same settings.jsonc file that the user uses, but gram writes to that
        # file to store recent project paths, which we would otherwise clobber.
        gramGlobalSettings = {
          destination = "AppData/Roaming/Gram/global_settings.jsonc";
          source = (pkgs.formats.json { }).generate "gram-windows-global-settings.jsonc" (
            lib.mapAttrsRecursive (
              _: value:
              if builtins.isString value then
                (lib.findFirst (shim: shim.binary == value) { basename = value; } shims).basename
              else
                value
            ) settings
          );
        };
        # A remote client won't read the server's keymaps, so we have to place them on Windows.
        gramKeymap = {
          destination = "AppData/Roaming/Gram/keymap.jsonc";
          source = (pkgs.formats.json { }).generate "gram-windows-keymap.jsonc" user.programs.gram.keymaps;
        };
        # If settings.json is missing, such as in a fresh install, gram may initialize the file with
        # a theme that overrides ours, so we initialize an empty one first to avoid that.
        gramSettings = {
          destination = "AppData/Roaming/Gram/settings.jsonc";
          overwrite = false;
          readOnly = false;
          source = pkgs.writeText "gram-windows-settings.jsonc" "{}\n";
        };
      }
      # We reuse the Linux binaries from Windows, even when Gram is not using the WSL remote server
      // builtins.listToAttrs (
        map (shim: {
          name = shim.key;
          value = {
            source = lib.getExe shim.package;
            destination = "AppData/Local/Programs/Gram/bin/${shim.basename}.exe";
          };
        }) shims
      )
    );
}
