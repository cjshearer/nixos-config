{
  lib,
  config,
  self,
  ...
}:
let
  cfg = config.services.opencode;
  user = "cjshearer";
in
{
  options.services.opencode = {
    enable = lib.mkEnableOption "OpenCode";
    web.enable = lib.mkEnableOption "the OpenCode web service";
  };

  config = lib.mkIf cfg.enable {
    home-manager.users.${user}.programs.opencode = {
      enable = true;
      web.enable = cfg.web.enable;
    };

    services.secretspec.userTemplates.opencode-web =
      lib.mkIf (config.services.secretspec.enable && cfg.web.enable)
        {
          inherit user;
          service = "opencode-web.service";
          content = "OPENCODE_PASSWORD=${config.services.secretspec.secrets.OPENCODE_WEB.placeholder}\n";
        };

    home-manager.sharedModules = [
      (
        {
          lib,
          config,
          osConfig,
          pkgs,
          ...
        }:
        {
          programs.opencode.web = lib.mkIf osConfig.services.opencode.web.enable {
            extraArgs = [
              "--port"
              "4096"
            ];

            environmentFile = lib.mkIf (
              osConfig.services.secretspec.templates ? opencode-web
            ) osConfig.services.secretspec.templates.opencode-web.path;
          };

          programs.opencode.context = ''
            ## Subagents

            Protect your context window by delegating work to subagents. If knowing the process of
            completing a task is important, ask the subagent to summarize the happy path of the
            process when it returns its result, along with any issues it encountered.

            ## VCS

            Use conventional commits: `type(optional scope): summary`. Valid commit types are: feat,
            fix, docs, chore, refactor, and test. Scopes should only be used when a codebase has
            multiple packages or components. Reference this user's existing commits to match his
            style, brevity, and existing scopes.

            New changes should be given a description prior to writing code, to avoid describing the
            implementation details and instead focus on the desired behavior or outcome.

            Every commit should be self-contained and atomic. If a refinement targets a jj change that
            is not in main@origin, amend the jj change where the need for that refinement originated.
            Before making changes to files that belong to a specific jj change, use `jj edit
            <change-id>` to directly edit that change, rather than making the changes in a new commit
            and then squashing.

            ## Temporary Files

            Prefer using a local `./tmp/YYYY-MM-DD-<task-name>` directory (ignored using
            `./git/info/exclude`) over `/tmp` for files that do not belong in the repository.

            ## Memory

            Assume the session will end on every turn and that a separate agent will be used to
            continue. Maintain a summary of the work done in a journal file under
            `./tmp/YYYY-MM-DD-<task-name>/journal.md`. Given the current conversation between the user
            and the agent, your goal is to create a condensed reproduction of that conversation.
            Retain more information from user messages (they are higher signal) focusing summarization
            on agent messages. When you make edits to this file, pass it to a subagent with no
            additional context and let it prune redundant information, then restore any removals you
            see as overzealous.

            ## Style Guide

            - Less is more.
            - Parse, don't validate.
            - Prefer early returns over nested control flow.
            - Keep code in one function unless composable or reusable.
            - Avoid control flow statements like `try/catch` and `else` unless they are necessary.
            - Do not preemptively extract single-use helpers. Inline it unless the helper would hide
              real complexity, or the function has a clear independent name that improves the caller.
            - Do not write tests that check if extraneous behavior has been removed, unless the
              abscense of that behavior is itself an important requirement (it usually isn't). Tests
              should only express active requirements of software.

            ## Host

            The host machine is NixOS. It provides the following tools:

            ```sh
            # To access any tool you need:
            nix run nixpkgs#<tool>[optional `#binary-name` for packages with multiple binaries]
            # Query search.nixos.org for available tools and their package names:
            nix run nixpkgs#nix-search-cli -- --name <tool>
            ```
          '';

          programs.opencode.skills.journal = ''
            ---
            name: journal
            description: Write or backfill dated work and personal logs
            ---

            Write for me later, when I already know the topic. Read a few comparable entries in the
            target log to get the voice and continue from what I've already written.

            ## What to keep

            Before drafting, pick the decision, result, discovery, or blocker I'd miss if I didn't
            write it down. Use what I asked, corrected, or accepted to find the point, and the
            evidence to check what happened. Don't recap every session or attempt.

            Start with a sentence or two for a routine update. Keep a reason, a concrete check that
            changed my confidence, or the next step if it helps me remember, explain, or resume the
            work. Name a person if their input or ownership explains what happened. Keep a measure or
            technical detail when it shows what changed or would save another investigation. Go longer
            when the reasoning, a separate outcome, or a handoff needs it.

            Read the draft once for what can go. Cut routine checks, temporary work, and details that
            don't affect the result, why it happened, or where I left off. Don't squeeze a list of
            changes into one long sentence. A one-line note can be complete.

            For backfills, use the dates of the messages and outcomes, not the session's last update.
            Distinguish an idea, an attempt, and a confirmed result. Don't infer a conversation or a
            status from missing evidence. Keep doubts and unfinished work if they mattered then.

            ## Voice and brevity

            Use plain first-person sentences, following the order things happened when it helps
            explain why. Imitate the plain prose, not pasted replies, logs, or specifications. Em
            dashes, smart quotes, and lots of emphasis are clues, not proof of authorship. Use
            straight punctuation and sparse Markdown. A link, code name, or list is fine when it
            serves the note, not as decoration. Don't imitate typos.

            ## Layout

            Match the target filename and nearby entries. Keep the preamble intact. Use `##
            YYYY-MM-DD`, newest first, and add to an existing date and topic rather than duplicating
            them. Personal logs use plain `### <topic>` headings.

            ## Only for `work-log.md`

            Use `### Story - <title> - <key>` for stories and reuse their titles and keys across
            dates. Other topics can keep plain headings. If a story has no key yet, match the log's
            placeholder convention instead of inventing one.

            When asked to draft a story, search case-insensitively for `acceptance criteria` and read
            around the matching story headings. A description can sit next to daily prose without a
            separator. Describe the need and scope briefly, then use `**Acceptance Criteria:**` with a
            short list of observable outcomes. Don't repeat the description in daily notes.
          '';

          programs.opencode.skills.quick-edit = ''
            ---
            name: quick-edit
            description: Small edits without exploration or verification
            ---

            Read only the files the request names. Edit them directly, matching local style. Do not
            run formatters, linters, or tests. Reply with the changed paths.
          '';

          programs.opencode.settings = {
            provider = {
              openrouter = {
                models = {
                  "~deepseek/deepseek-flash-latest" = {
                    options = {
                      provider = {
                        order = [ "DeepSeek" ];
                        allow_fallbacks = false;
                      };
                    };
                  };
                };
              };
            };
          }
          // lib.optionalAttrs (osConfig.networking.hostName == "hermes") {
            model = "github-copilot/gpt-6.2-sol";
            agent = {
              general.model = "github-copilot/gpt-6-luna";
              explore.model = "github-copilot/gpt-6-luna";
            };
          }
          // lib.optionalAttrs osConfig.programs.google-chrome.enable {
            mcp.servers.chrome-devtools = {
              type = "local";
              command = [
                (lib.getExe self.packages.${pkgs.stdenv.hostPlatform.system}.chrome-devtools-mcp)
                "--autoConnect"
                "--no-usage-statistics"
                "--no-performance-crux"
                "--allow-unrestricted-paths"
              ];
              environment.CHROME_DEVTOOLS_MCP_NO_UPDATE_CHECKS = "1";
            };
          };

          programs.opencode.skills.chrome-devtools = lib.mkIf osConfig.programs.google-chrome.enable "${
            self.packages.${pkgs.stdenv.hostPlatform.system}.chrome-devtools-mcp
          }/lib/chrome-devtools-mcp/skills/chrome-devtools";
        }
      )
    ];

    # TODO: add --set-path=/opencode when this is merged:
    # https://github.com/anomalyco/opencode/pull/28326
    services.tailscale.serve.services = lib.mkIf (cfg.web.enable && config.services.tailscale.enable) {
      opencode.endpoints."tcp:443" = "http://127.0.0.1:4096";
    };
  };
}
