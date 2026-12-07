{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.home.antigravity;
  agy = pkgs.callPackage ../pkgs/antigravity-cli/package.nix { };
  agyWithHerdr = agy.overrideAttrs (previous: {
    nativeBuildInputs = previous.nativeBuildInputs ++ [ pkgs.makeWrapper ];
    postFixup = ''
      wrapProgram "$out/bin/agy" --prefix PATH : "${
        lib.makeBinPath [
          pkgs.python3
          pkgs.bash
        ]
      }"
    '';
  });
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
    ++ commandRules [
      "git status"
      "git diff"
      "git log"
      "git show"
      "git branch"
      "git rev-parse"
      "git worktree list"
      "rg"
      "fd"
      "ls"
      "cat"
      "head"
      "tail"
      "wc"
      "which"
      "readlink"
      "stat"
      "file"
      "tree"
      "go test"
      "go vet"
      "go list"
      "nix eval"
      "nix fmt"
      "nix build"
      "nix flake check"
      "nix flake show"
      "herdr status"
      "herdr integration status"
      "herdr worktree list"
      "rtk"
      "jq"
      "gh pr view"
      "gh pr list"
      "gh issue view"
      "gh issue list"
    ];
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

  antigravityMcpServers = lib.mapAttrs (
    _name: mcp:
    if mcp.type == "local" then
      {
        command = builtins.head mcp.command;
        args = builtins.tail mcp.command;
      }
      // lib.optionalAttrs (mcp ? environment) { env = mcp.environment; }
    else
      {
        serverUrl = mcp.url;
      }
      // lib.optionalAttrs (withoutEnvPlaceholders (mcp.headers or { }) != { }) {
        headers = withoutEnvPlaceholders mcp.headers;
      }
  ) enabledMcps;
  browserMcpServer = {
    command = "${cfg.browserMcp.package}/bin/mcp-server-browsermcp";
    args = [ ];
  };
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

    home.file.".gemini/AGENTS.md".text = lib.concatMapStringsSep "\n\n" builtins.readFile (
      config.home.ai-assets.ruleSources
      ++ [ ./rules/gated-autonomy.md ]
      ++ config.home.ai-assets.agentsMdSources
      ++ [
        ./rules/antigravity-delegation.md
        ./rules/tiered-orchestration.md
      ]
    );
    home.file.".gemini/config/rules" = {
      source = "${pkgs.gentle-ai-assets}/share/gentle-ai/antigravity/rules";
      recursive = true;
    };
    home.file.".gemini/config/mcp_config.json".text = builtins.toJSON {
      mcpServers =
        antigravityMcpServers
        // lib.optionalAttrs (cfg.browserMcp.enable && !(allMcps ? browsermcp)) {
          browsermcp = browserMcpServer;
        };
    };
    home.file.".gemini/config/skills.json".text = builtins.toJSON {
      entries = [ { path = "${config.home.homeDirectory}/.agents/skills"; } ];
    };
    home.file.".gemini/config/hooks/herdr-agent-state.sh" = lib.mkIf config.home.herdr.enable {
      source = "${config.home.herdr.antigravityIntegration}/herdr-agent-state.sh";
      executable = true;
    };
    home.file.".gemini/config/hooks.json" = lib.mkIf config.home.herdr.enable {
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
    home.activation.configureAntigravitySettings = config.lib.dag.entryAfter [ "writeBoundary" ] ''
      run ${pkgs.python3}/bin/python3 - ${
        lib.escapeShellArg (builtins.toJSON { inherit (cfg) agentMode permissions; })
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
