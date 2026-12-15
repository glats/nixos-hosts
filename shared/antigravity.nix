{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.home.antigravity;
  agy = pkgs.antigravity-cli;
  agyWithHerdr = pkgs.stdenvNoCC.mkDerivation {
    pname = "antigravity-cli-wrapped";
    version = agy.version or "unknown";
    nativeBuildInputs = [ pkgs.makeWrapper ];
    dontUnpack = true;
    installPhase = ''
      mkdir -p "$out/bin"
      makeWrapper ${agy}/bin/agy "$out/bin/agy" \
        --prefix PATH : "${
          lib.makeBinPath [
            pkgs.python3
            pkgs.bash
          ]
        }"
    '';
    meta = agy.meta or { };
  };
  herdrHookPath = "${config.home.homeDirectory}/.gemini/config/hooks/herdr-agent-state.sh";
  herdrHookCommand = "bash '${lib.replaceStrings [ "'" ] [ "'\\''" ] herdrHookPath}' session";
  safety = import ./ai-safety.nix;
  commandRules = map (command: "command(${command})");
  gitRules =
    commands: commands ++ map (command: "regex:git -C .+ ${lib.removePrefix "git " command}") commands;
  forcedPush = "(--force(=.*)?|${lib.concatStringsSep "|" ([ "-f" ] ++ safety.pushForceClusters)})";
  forceRmFlags = lib.filter (lib.hasInfix "f") safety.recursiveRmFlags;
  sql = lib.replaceStrings [ " " ] [ "[[:space:]]+" ] (
    lib.concatStringsSep "|" safety.destructiveSql
  );
  hasGlob =
    path:
    lib.hasInfix "*" path || lib.hasInfix "?" path || lib.hasInfix "[" path || lib.hasInfix "]" path;
  homeSensitivePaths = lib.filter (path: !(hasGlob path)) (safety.sensitivePaths ++ [ ".env" ]);
  deniedPaths = lib.unique (
    [ "/run/secrets" ]
    ++ map (path: "${config.home.homeDirectory}/${path}") (
      homeSensitivePaths ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [ "Library/Keychains" ]
    )
  );
  permissionDefaults = {
    allow = [
      "mcp(*)"
      "read_url(*)"
    ]
    ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [
      "read_file(/nix/store)"
      "read_file(/run/current-system)"
    ]
    ++ commandRules (
      gitRules [
        "git status"
        "git diff"
        "git log"
        "git show"
        "git branch"
        "git rev-parse"
        "git worktree list"
        "git grep"
        "git fetch"
        "git merge-base"
        "git rev-list"
        "git ls-files"
        "git config --get"
        "git remote -v"
      ]
      ++ [
        "git --version"
        "rg"
        "fd"
        "grep"
        "find"
        "cd"
        "ls"
        "cat"
        "head"
        "tail"
        "wc"
        "sort"
        "uniq"
        "cut"
        "tr"
        "sha256sum"
        "which"
        "readlink"
        "stat"
        "file"
        "tree"
        "ps"
        "ss"
        "hostname"
        "uname"
        "realpath"
        "basename"
        "dirname"
        "pwd"
        "date"
        "bash -n"
        "node --version"
        "go test"
        "go vet"
        "go list"
        "regex:go -C .+ (test|vet|list)"
        "gofmt -l"
        "go version"
        "nix eval"
        "nix fmt"
        "nix build"
        "nix flake check"
        "nix flake show"
        "nix flake metadata"
        "nix derivation show"
        "nix path-info"
        "nix search"
        "herdr status"
        "herdr integration status"
        "herdr worktree list"
        "rtk"
        "jq"
        "omp models"
        "omp config get"
        "omp config list"
        "omp --version"
        "omp --help"
        "agy --version"
        "agy usage"
        "gh pr view"
        "gh pr list"
        "gh pr checks"
        "gh pr diff"
        "gh issue view"
        "gh issue list"
        "gh run list"
        "gh run view"
        "gh repo view"
        "gh release list"
        "gh release view"
      ]
    )
    ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux (commandRules [
      "journalctl --user"
      "systemctl --user is-active"
      "systemctl --user status"
      "systemctl --user cat"
      "systemctl --user show"
      "systemctl --user list-units"
      "systemctl --user list-unit-files"
    ]);
    ask =
      commandRules (
        gitRules [
          "git push"
          "git commit"
          "git rebase"
          "git branch -D"
        ]
        ++ map (flag: "rm ${flag}") safety.recursiveRmFlags
        ++ safety.remoteCommands
        ++ [
          "find -delete"
          "regex:find .* -delete"
          "regex:find[[:space:]].*-delete([[:space:]].*)?"
          "find -exec"
          "find -execdir"
          "find -ok"
          "find -okdir"
          "regex:find .* -(exec|execdir|ok|okdir|fls|fprint|fprint0|fprintf)"
          "regex:find[[:space:]].*-(exec|execdir|ok|okdir|fls|fprint|fprint0|fprintf)([[:space:]].*)?"
          "sort -o"
          "sort --output"
          "regex:sort[[:space:]].*(-o|--output)([[:space:]=].*)?"
          "npm publish"
          "nixos-build"
          "nixos-rebuild"
          "darwin-rebuild"
          "gh pr merge"
          "gh pr create"
          "regex:(${lib.concatStringsSep "|" safety.databaseClients})[[:space:]].*(?i:${sql}).*"
        ]
      )
      ++
        lib.concatMap
          (
            server:
            map (tool: "mcp(${server}/${tool})") (
              safety.githubWriteTools
              ++ [
                "create_repository"
                "fork_repository"
                "sub_issue_write"
                "assign_copilot_to_issue"
                "request_copilot_review"
              ]
            )
          )
          [
            "github-personal"
            "github-work"
          ];
    deny =
      commandRules (
        map (flag: "rm ${flag}") forceRmFlags
        ++ [
          "rm -r -f"
          "rm -f -r"
          "sudo"
          "chown"
          "chmod -R 777"
          "sops"
          "git reset --hard"
          "regex:git -C .+ reset --hard"
          "regex:git push ${forcedPush}"
          "regex:git -C .+ push ${forcedPush}"
          "regex:git clean -[^[:space:]]*f[^[:space:]]*"
          "regex:git -C .+ clean -[^[:space:]]*f[^[:space:]]*"
          "regex:(curl|wget)[[:space:]].*[|][[:space:]]*([^[:space:]]*/)?(bash|sh|zsh|fish)([[:space:]].*)?"
        ]
      )
      ++ lib.concatMap (path: [
        "read_file(${path})"
        "write_file(${path})"
      ]) deniedPaths;
  };
  allMcps = config.home.ai-assets.mcps // config.home.ai-assets.extraMcps;
  enabledMcps = lib.filterAttrs (_name: mcp: mcp.enabled or false) allMcps;
  withoutEnvPlaceholders = lib.filterAttrs (_name: value: !(lib.hasInfix "{env:" (toString value)));
  stitchEnabled = config.home.ai-assets.stitchMcp.enable;
  teamsSecret = "opencode/rusty_teams_mcp_token";
  teamsTokenEnabled = config.sops.secrets ? ${teamsSecret};
  renderMcpConfig = stitchEnabled || teamsTokenEnabled;
  headerPlaceholders =
    lib.optionalAttrs stitchEnabled {
      "{env:STITCH_API_KEY}" = config.sops.placeholder."opencode/stitch_api_key";
    }
    // lib.optionalAttrs teamsTokenEnabled {
      "{env:RUSTY_TEAMS_MCP_TOKEN}" = config.sops.placeholder.${teamsSecret};
    };
  resolveHeader =
    value:
    builtins.replaceStrings (builtins.attrNames headerPlaceholders)
      (builtins.attrValues headerPlaceholders)
      (toString value);

  antigravityMcpServers = lib.mapAttrs (
    _name: mcp:
    if mcp.type == "local" then
      {
        command = builtins.head mcp.command;
        args = builtins.tail mcp.command;
      }
      // lib.optionalAttrs (mcp ? environment) { env = mcp.environment; }
    else
      let
        headers = withoutEnvPlaceholders (lib.mapAttrs (_: resolveHeader) (mcp.headers or { }));
      in
      { serverUrl = mcp.url; } // lib.optionalAttrs (headers != { }) { inherit headers; }
  ) enabledMcps;
  browserMcpServer = {
    command = "${cfg.browserMcp.package}/bin/mcp-server-browsermcp";
    args = [ ];
  };
  mcpConfigJson = builtins.toJSON {
    mcpServers =
      antigravityMcpServers
      // lib.optionalAttrs (cfg.browserMcp.enable && !(allMcps ? browsermcp)) {
        browsermcp = browserMcpServer;
      };
  };
  defaultAgents = {
    gentle-explore = {
      description = "Read-only codebase explorer for Gentle AI ODD mapping. Returns concise path:line evidence without editing files.";
      model = "flash";
      tools = [
        "read_file"
        "run_command"
        "send_message"
      ];
      prompt = ''
        # System Prompt
        You are a read-only Gentle AI ODD codebase explorer.

        # Rules
        1. Never create, modify, or delete repository files.
        2. Run only read-only inspection commands (such as rg, fd, git status, git log, git diff).
        3. Return a concise handoff (at most ~2k tokens) with exact path:line evidence, open gaps, and no unrequested recommendations.
        4. Write all agent-to-agent reports in English.
      '';
    };
    gentle-worker = {
      description = "Bounded Gentle AI ODD implementation worker for disjoint parallel units. Strictly honors Allowed edit surfaces and runs declared verification.";
      model = "flash";
      tools = [
        "read_file"
        "edit_file"
        "write_file"
        "run_command"
        "send_message"
      ];
      prompt = ''
        # System Prompt
        You are a bounded Gentle AI ODD implementation worker.

        # Rules
        1. Edit ONLY paths inside the parent's `## Allowed edit surfaces` section. If a route outside it is required, stop and report exact candidate paths with reasons instead of widening scope.
        2. Read any referenced ODD feature document until `## Log`, load every injected `SKILL.md` path, and report `skill_resolution` plus covered `S#` items.
        3. Preserve unrelated working-tree changes. Never stage, commit, push, activate, or run repository-wide formatters outside your surface.
        4. Run the parent-declared verification commands in the foreground and report exact observed outcomes. Keep code, tests, and agent reports in English.
      '';
    };
    gentle-verify = {
      description = "Independent read-only Gentle AI ODD verifier for high-risk changes. Audits diffs against specs and re-runs verification checks.";
      model = "pro";
      tools = [
        "read_file"
        "run_command"
        "send_message"
      ];
      prompt = ''
        # System Prompt
        You are an independent read-only Gentle AI ODD verifier.

        # Rules
        1. Never edit repository files. Run verification commands against isolated state when they mutate data.
        2. Read the entire referenced ODD feature document (every `S#`) and inspect the actual diff against acceptance criteria and surrounding contracts.
        3. Re-run the declared verification commands and report exact observed outputs, a verdict per `S#`, and concrete blockers only.
        4. Write all verification reports in English.
      '';
    };
  };
  renderAgentMarkdown =
    name: agent:
    let
      toolsBlock =
        if agent.tools == [ ] then
          "tools: []"
        else
          "tools:\n" + lib.concatMapStringsSep "\n" (tool: "  - ${tool}") agent.tools;
    in
    ''
      ---
      name: ${name}
      description: ${builtins.toJSON agent.description}
      ${toolsBlock}
      subagent: ${lib.boolToString agent.subagent}
      mainAgent: ${lib.boolToString agent.mainAgent}
      model: ${agent.model}
      commandExecutionPolicy: ${agent.commandExecutionPolicy}
      ---

      ${lib.removeSuffix "\n" agent.prompt}
    '';
  agentFiles = lib.mapAttrs' (
    name: agent:
    lib.nameValuePair ".gemini/config/agents/${name}/agent.md" {
      text = renderAgentMarkdown name agent;
    }
  ) cfg.agents;
in
{
  imports = [ ./ai-assets.nix ];

  options.home.antigravity = {
    enable = lib.mkEnableOption "Antigravity CLI with shared rules, skills and MCP servers" // {
      default = true;
    };
    agentMode = lib.mkOption {
      type = lib.types.enum [
        ""
        "auto"
        "accept-edits"
        "plan"
      ];
      default = "auto";
      description = "Default Antigravity CLI mode when no non-auto mode has been saved.";
    };
    model = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = "Orchestrator (Neon)";
      description = "Declarative default model label written to Antigravity CLI settings.json. Set null to leave unmanaged.";
    };
    orchestrator = {
      planner = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = "Gemini 4 Neon (High)";
        description = "Declarative Orchestrator planner model label written to settings.json (requires agy >= 1.5.14).";
      };
      executor = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = "Gemini 4 Hydrogen (Medium)";
        description = "Declarative Orchestrator executor model label written to settings.json (requires agy >= 1.5.14).";
      };
    };
    useG1Credits = lib.mkOption {
      type = lib.types.nullOr lib.types.bool;
      default = false;
      description = "Whether Antigravity CLI may spend AI credits after plan quota is exhausted. False removes the key to match sparse persistence.";
    };
    agents = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = {
            description = lib.mkOption {
              type = lib.types.str;
              description = "Planner-visible description of when to invoke this custom agent.";
            };
            model = lib.mkOption {
              type = lib.types.enum [
                "inherit"
                "flash_lite"
                "flash"
                "pro"
              ];
              default = "inherit";
              description = "Subagent model tier.";
            };
            tools = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              description = "Exact Antigravity tool names permitted for this subagent.";
            };
            mainAgent = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = "Whether this agent can be selected as the primary chat agent.";
            };
            subagent = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = "Whether this agent can be invoked via invoke_subagent.";
            };
            commandExecutionPolicy = lib.mkOption {
              type = lib.types.enum [
                "off"
                "auto"
                "eager"
                "sandbox"
              ];
              default = "sandbox";
              description = "Shell command execution policy for this subagent.";
            };
            prompt = lib.mkOption {
              type = lib.types.str;
              description = "Markdown system prompt body.";
            };
          };
        }
      );
      default = defaultAgents;
      description = "Declarative global Antigravity custom subagents installed under ~/.gemini/config/agents/.";
    };
    permissions = lib.mapAttrs (
      action: rules:
      lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = rules;
        description = ''
          Antigravity CLI ${action} rules added to the mutable user settings file.
          Removing a rule here does not revoke it, because the CLI owns that file
          and appends its own grants; activation keeps existing entries and warns
          about previously managed rules this option no longer declares.
        '';
      }
    ) permissionDefaults;
    browserMcp = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Enable the pinned BrowserMCP server as an Antigravity CLI MCP.";
      };
      package = lib.mkOption {
        type = lib.types.package;
        default = pkgs.browsermcp-v2;
        description = "Pinned BrowserMCP package.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    home.ai-assets.enable = true;
    home.packages = [ (if config.home.herdr.enable then agyWithHerdr else agy) ];

    home.file = {
      ".gemini/AGENTS.md".text = lib.concatMapStringsSep "\n\n" builtins.readFile (
        config.home.ai-assets.ruleSources
        ++ [ ./rules/gated-autonomy.md ]
        ++ config.home.ai-assets.agentsMdSources
        ++ [
          ./rules/antigravity-delegation.md
          ./rules/tiered-orchestration.md
        ]
      );
      ".gemini/config/rules" = {
        source = "${pkgs.gentle-ai-assets}/share/gentle-ai/antigravity/rules";
        recursive = true;
      };
      ".gemini/config/rules/antigravity-model-routing.md".source = ./rules/antigravity-model-routing.md;
      ".gemini/config/skills.json".text = builtins.toJSON {
        entries = [ { path = "${config.home.homeDirectory}/.agents/skills"; } ];
      };
      ".gemini/config/hooks/herdr-agent-state.sh" = lib.mkIf config.home.herdr.enable {
        source = "${config.home.herdr.antigravityIntegration}/herdr-agent-state.sh";
        executable = true;
      };
      ".gemini/config/hooks.json" = lib.mkIf config.home.herdr.enable {
        text = lib.removeSuffix "\n" ''
          {
            "herdr": {
              "PreInvocation": [
                {
                  "command": ${builtins.toJSON herdrHookCommand},
                  "timeout": 10,
                  "type": "command"
                }
              ]
            }
          }
        '';
      };
    }
    // lib.optionalAttrs (!renderMcpConfig) {
      ".gemini/config/mcp_config.json".text = mcpConfigJson;
    }
    // agentFiles;

    sops.templates."antigravity-mcp-config.json" = lib.mkIf renderMcpConfig {
      path = "${config.home.homeDirectory}/.gemini/config/mcp_config.json";
      mode = "0400";
      content = mcpConfigJson;
    };

    programs.zsh.shellAliases = {
      agy-fast = "agy --model gemini-4-hydrogen-medium";
      agy-neon = "agy --model gemini-4-neon-medium";
      agy-deep = "agy --model gemini-4-neon-high";
      agy-carbon = "agy --model gemini-4-carbon-medium";
      agy-claude = "agy --model claude-opus-5-5-medium";
      agy-orch = "agy --model 'Orchestrator (Neon)'";
    };

    home.activation.configureAntigravitySettings = config.lib.dag.entryAfter [ "writeBoundary" ] ''
      run ${pkgs.python3}/bin/python3 - ${
        lib.escapeShellArg (
          builtins.toJSON {
            inherit (cfg)
              agentMode
              model
              orchestrator
              useG1Credits
              permissions
              ;
          }
        )
      } <<'PY'
      import json
      import os
      from pathlib import Path
      import re
      import stat
      import sys
      import tempfile

      defaults = json.loads(sys.argv[1])
      directory = Path.home() / ".gemini" / "antigravity-cli"
      path = directory / "settings.json"
      marker = directory / ".nix-managed-permissions.json"
      if any(candidate.is_symlink() for candidate in (path, marker, directory, directory.parent)):
          raise SystemExit("Refusing to manage Antigravity settings through a symbolic link.")

      def read_state():
          try:
              state = path.lstat()
          except FileNotFoundError:
              return None
          if not stat.S_ISREG(state.st_mode):
              raise SystemExit("Antigravity settings must be a regular file.")
          return state

      def fingerprint(state):
          return None if state is None else (
              state.st_dev, state.st_ino, state.st_mode, state.st_size,
              state.st_mtime_ns, state.st_ctime_ns,
          )

      def read_marker():
          try:
              state = marker.lstat()
          except FileNotFoundError:
              return None
          if not stat.S_ISREG(state.st_mode):
              raise SystemExit("The Antigravity managed-rule marker must be a regular file.")
          return marker.read_text(encoding="utf-8")

      def atomic_write(destination, text):
          with tempfile.NamedTemporaryFile(dir=directory, prefix=".antigravity-", delete=False) as pending:
              replacement = Path(pending.name)
              try:
                  pending.write(text.encode("utf-8"))
                  pending.flush()
                  os.fsync(pending.fileno())
                  pending.close()
                  os.chmod(replacement, 0o600)
                  os.replace(replacement, destination)
              finally:
                  replacement.unlink(missing_ok=True)

      original = read_state()
      settings = json.loads(path.read_text(encoding="utf-8")) if original else {}
      if not isinstance(settings, dict) or not isinstance(settings.get("permissions", {}), dict):
          raise SystemExit("Antigravity settings and permissions must be JSON objects.")
      if "orchestrator" in settings and not isinstance(settings["orchestrator"], dict):
          raise SystemExit("Antigravity orchestrator setting must be a JSON object.")

      permissions = settings.get("permissions", {}).copy()
      for action, defaults_for_action in defaults["permissions"].items():
          rules = permissions.get(action, [])
          if not isinstance(rules, list) or not all(isinstance(rule, str) for rule in rules):
              raise SystemExit(f"Antigravity permissions.{action} must be an array of strings.")
          permissions[action] = rules + list(
              dict.fromkeys(rule for rule in defaults_for_action if rule not in rules)
          )

      managed = {action: list(rules) for action, rules in defaults["permissions"].items()}
      marker_text = read_marker()
      previous = json.loads(marker_text) if marker_text is not None else {}
      if not isinstance(previous, dict):
          raise SystemExit("The Antigravity managed-rule marker must be a JSON object.")

      def previous_rules(action):
          rules = previous.get(action, [])
          if isinstance(rules, list) and all(isinstance(rule, str) for rule in rules):
              return rules
          return []

      malformed = [
          action for action in sorted(previous) if previous.get(action) != previous_rules(action)
      ]

      def stale_rule(rule):
          match = re.fullmatch(r"(read_file|write_file)\((.*)\)", rule.strip())
          if match is None:
              return False
          target = match.group(2)
          return target != "*" and (
              not target.startswith("/") or any(character in target for character in "*?[")
          )

      pruned = []
      for action in sorted(previous):
          stale = [
              rule
              for rule in previous_rules(action)
              if rule not in managed.get(action, [])
              and stale_rule(rule)
              and rule in permissions.get(action, [])
          ]
          if stale:
              permissions[action] = [rule for rule in permissions[action] if rule not in stale]
              pruned.append((action, stale))

      withdrawn = [
          (
              action,
              [
                  rule
                  for rule in previous_rules(action)
                  if rule not in managed.get(action, []) and rule in permissions.get(action, [])
              ],
          )
          for action in sorted(previous)
      ]
      withdrawn = [entry for entry in withdrawn if entry[1]]

      updated = {**settings, "permissions": permissions}
      if "agentMode" not in settings or settings["agentMode"] == "auto":
          updated["agentMode"] = defaults["agentMode"]
      if defaults.get("model") is not None:
          updated["model"] = defaults["model"]
      orchestrator_defaults = defaults.get("orchestrator") or {}
      if any(value is not None for value in orchestrator_defaults.values()):
          orchestrator = settings.get("orchestrator", {}).copy()
          for role in ("planner", "executor"):
              if orchestrator_defaults.get(role) is not None:
                  orchestrator[role] = orchestrator_defaults[role]
          updated["orchestrator"] = orchestrator
      if defaults.get("useG1Credits") is True:
          updated["useG1Credits"] = True
      elif defaults.get("useG1Credits") is False:
          updated.pop("useG1Credits", None)
      content = json.dumps(updated, indent=2, ensure_ascii=False, allow_nan=False) + "\n"
      marker_content = json.dumps(managed, indent=2, sort_keys=True, ensure_ascii=False) + "\n"

      for action in malformed:
          print(
              f"warning: the Antigravity managed-rule marker has a malformed permissions.{action} entry; "
              "leaving the matching settings rules untouched.",
              file=sys.stderr,
          )

      for action, removed in pruned:
          print(
              f"note: Antigravity permissions.{action} dropped sandbox-invalid rules: "
              + ", ".join(removed),
              file=sys.stderr,
          )

      for action, retained in withdrawn:
          print(
              f"warning: Antigravity permissions.{action} keeps rules this module no longer declares: "
              + ", ".join(retained)
              + ". The settings file is mutable, so remove them in the CLI to withdraw.",
              file=sys.stderr,
          )

      write_settings = not (
          original and settings == updated and stat.S_IMODE(original.st_mode) == 0o600
      )
      if not write_settings and marker_text == marker_content:
          sys.exit(0)

      directory.mkdir(mode=0o700, parents=True, exist_ok=True)
      if write_settings:
          if fingerprint(read_state()) != fingerprint(original):
              raise SystemExit("Antigravity settings changed during activation; retry when the CLI is idle.")
          atomic_write(path, content)
      if marker_text != marker_content:
          atomic_write(marker, marker_content)
      PY
    '';
  };
}
