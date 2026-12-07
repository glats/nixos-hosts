{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (lib)
    mkIf
    mkMerge
    mkOption
    types
    ;

  cfg = config.home.gastown;

  providers = import ../../shared/opencode/providers-base.nix {
    inherit lib;
    activeProviderName = cfg.providerProfile;
  };

  homeDir = config.home.homeDirectory;
  stateRoot = "${homeDir}/.local/state/gastown";
  agentHome = "${stateRoot}/agent-home";

  gastownPkg = pkgs.gastown.override { tmux = isolatedTmux; };
  beadsPkg = pkgs.callPackage ../../pkgs/beads { };
  doltPkg = pkgs.callPackage ../../pkgs/dolt { };
  scriptsPkg = pkgs.nixos-scripts;
  bwrapPkg = pkgs.bubblewrap;
  opencodePkg = pkgs.opencode;
  claudePkg = pkgs.claude-code;

  bridgePkg = pkgs.runCommand "gastown-native-gt-bridge" { } ''
    mkdir -p "$out/bin"
    ln -s ${scriptsPkg}/bin/gt-bridge "$out/bin/gt-bridge"
  '';

  coreutilsPkg = pkgs.coreutils;
  gnugrepPkg = pkgs.gnugrep;
  jqPkg = pkgs.jq;
  pythonPkg = pkgs.python3;

  isolatedTmux = pkgs.writeShellScriptBin "tmux" ''
    exec ${pkgs.tmux}/bin/tmux -f /dev/null "$@"
  '';

  mkSystemPath =
    toolchain:
    lib.makeBinPath (
      [
        gastownPkg
        beadsPkg
        doltPkg
        bridgePkg
        bwrapPkg
        bwrapExec
        opencodePkg
        claudePkg
        isolatedTmux
        pkgs.git
        pkgs.procps
        pkgs.which
        pkgs.curl
        jqPkg
        pythonPkg
      ]
      ++ pkgs.stdenv.initialPath
      ++ toolchain
    );

  contractFile = "${../../shared/assets/gastown/polecat-odd.md}";

  patrolRole = "gastown-patrol";
  profileModels =
    lib.attrValues (providers.activeProvider.roles or { })
    ++ lib.concatLists (lib.attrValues (providers.activeProvider.tiers or { }));
  patrolModel =
    if lib.any (lib.hasPrefix "anthropic/") profileModels then
      "anthropic/claude-haiku-5-5"
    else
      providers.getModelForRole "gentle-ai-worker" providers.activeProvider;

  defaultRoles = {
    mayor = "gentle-ai-explore";
    deacon = patrolRole;
    witness = patrolRole;
    refinery = patrolRole;
    polecat = "gentle-ai-worker";
    crew = "gentle-ai-worker";
    boot = "gentle-ai-worker";
    dog = "gentle-ai-worker";
  };

  slug = text: lib.replaceStrings [ "/" "." ":" "_" ] [ "-" "-" "-" "-" ] text;

  splitModel =
    id:
    let
      provider = lib.head (lib.splitString "/" id);
    in
    {
      inherit provider;
      model = lib.removePrefix "${provider}/" id;
    };

  # The Anthropic models run on Claude Code; every other provider runs on
  # OpenCode with an inline provider configuration.
  runtimeOf = provider: if provider == "anthropic" then "claude" else "opencode";

  claudeAlias =
    model:
    let
      matched = builtins.match "claude-([a-z]+)-.*" model;
    in
    if matched == null then model else lib.head matched;

  providerBlock =
    provider: model:
    if provider == "nvidia" then
      {
        inherit (providers.nvidiaProvider.nvidia) name models;
        env = [ "NVIDIA_API_KEY" ];
        package = "@opencode/ai/providers/openai-compatible";
        settings = {
          inherit (providers.nvidiaProvider.nvidia.options) baseURL apiKey;
        };
      }
    else if provider == "ollama-cloud" then
      {
        name = "Ollama Cloud";
        env = [ "OLLAMA_API_KEY" ];
        package = "@opencode/ai/providers/openai-compatible";
        settings = {
          baseURL = "https://ollama.com/v1";
          apiKey = "{env:OLLAMA_API_KEY}";
        };
        models = {
          ${model} = {
            name = model;
          };
        };
      }
    else
      { };

  opencodeConfig =
    provider: model:
    let
      block = providerBlock provider model;
    in
    {
      update = "disable";
      model = "${provider}/${model}";
      providers = if block == { } then { } else { ${provider} = block; };
      experimental.policies = [
        {
          effect = "deny";
          action = "provider.use";
          resource = "*";
        }
        {
          effect = "allow";
          action = "provider.use";
          resource = provider;
        }
      ];
    };

  # One agent preset per distinct model. The preset never names a store path:
  # it invokes gt-bwrap-exec and a bare runtime name.
  agentPreset =
    modelId:
    let
      parts = splitModel modelId;
      inherit (parts) provider model;
      runtime = runtimeOf provider;
      name = "${runtime}-${provider}-${slug model}";
    in
    {
      inherit name;
      value =
        if runtime == "claude" then
          {
            inherit name;
            command = "gt-bwrap-exec";
            args = [
              "claude"
              "--dangerously-skip-permissions"
              "--model"
              (claudeAlias model)
            ];
            process_names = [
              "claude"
              "node"
              "bwrap"
            ];
            prompt_mode = "arg";
            ready_prompt_prefix = "❯ ";
            ready_delay_ms = 5000;
            instructions_file = "CLAUDE.md";
          }
        else
          {
            inherit name;
            command = "gt-bwrap-exec";
            args = [
              "opencode"
              "--standalone"
              "--auto"
            ];
            process_names = [
              "opencode"
              "bwrap"
              "bun"
              "node"
            ];
            env = {
              OPENCODE_PERMISSION = "{\"*\":\"allow\"}";
              OPENCODE_CONFIG_CONTENT = builtins.toJSON (opencodeConfig provider model);
            };
            prompt_mode = "arg";
            ready_delay_ms = 8000;
            instructions_file = "AGENTS.md";
          };
    };

  # The Claude subscription token lives in the desktop OpenCode credential
  # store. The native town reads it from there and hands it to the agent
  # through the environment; it never writes ANTHROPIC_API_KEY and never
  # mounts ~/.claude.
  claudeTokenLookup = pkgs.writeText "gastown-native-claude-token.py" ''
    import json
    import os
    import sqlite3

    db = os.path.expanduser("~/.local/share/opencode/opencode.db")
    try:
        con = sqlite3.connect("file:" + db + "?mode=ro", uri=True)
        row = con.execute(
            "select value from credential where label = ? and active = 1", ("Anthropic",)
        ).fetchone()
        value = row[0] if row else ""
        try:
            value = json.loads(value).get("key", "")
        except Exception:
            pass
        if value.startswith("sk-ant-oat"):
            print(value)
    except Exception:
        pass
  '';

  openaiCredentialHelper = pkgs.writeText "gastown-native-openai-cred.py" ''
    import os
    import sqlite3
    import subprocess
    import sys
    import urllib.parse

    QUERY = (
        "SELECT id, integration_id, label, value, connector_id, method_id, active, time_created, time_updated "
        "FROM credential "
        "WHERE (integration_id = 'openai' OR lower(label) = 'openai') "
        "AND active = 1 AND length(trim(value)) > 0 "
        "ORDER BY time_updated DESC LIMIT 1"
    )


    def ro_uri(db_path):
        return "file:" + urllib.parse.quote(db_path, safe="/") + "?mode=ro"


    def read_active(db_path):
        if not db_path or not os.path.isfile(db_path):
            return None
        try:
            con = sqlite3.connect(ro_uri(db_path), uri=True, timeout=5.0)
            try:
                return con.execute(QUERY).fetchone()
            finally:
                con.close()
        except Exception:
            return None


    def has_credential_table(db_path):
        if not db_path or not os.path.isfile(db_path):
            return False
        try:
            con = sqlite3.connect(ro_uri(db_path), uri=True, timeout=5.0)
            try:
                row = con.execute(
                    "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'credential'"
                ).fetchone()
                return row is not None
            finally:
                con.close()
        except Exception:
            return False


    def init_agent_db(opencode_bin, agent_home):
        for sub in (".local/share", ".config", ".local/state", ".cache"):
            os.makedirs(os.path.join(agent_home, sub), exist_ok=True)
        env = dict(os.environ)
        env["HOME"] = agent_home
        env["XDG_DATA_HOME"] = os.path.join(agent_home, ".local/share")
        env["XDG_CONFIG_HOME"] = os.path.join(agent_home, ".config")
        env["XDG_STATE_HOME"] = os.path.join(agent_home, ".local/state")
        env["XDG_CACHE_HOME"] = os.path.join(agent_home, ".cache")
        subprocess.run(
            [opencode_bin, "--standalone", "auth", "list"],
            env=env,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )


    def cmd_check(paths):
        for path in paths:
            if read_active(path) is not None:
                return 0
        return 1


    def cmd_sync(desktop_db, agent_db, opencode_bin, agent_home):
        desktop_row = read_active(desktop_db)
        if desktop_row is None:
            return 0
        if not has_credential_table(agent_db):
            init_agent_db(opencode_bin, agent_home)
        if not has_credential_table(agent_db):
            return 1
        agent_row = read_active(agent_db)
        if agent_row is not None and (agent_row[8] or 0) >= (desktop_row[8] or 0):
            return 0
        con = sqlite3.connect(agent_db, timeout=15.0, isolation_level=None)
        try:
            con.execute("BEGIN IMMEDIATE")
            con.execute(
                "UPDATE credential SET active = 0 "
                "WHERE (integration_id = 'openai' OR lower(label) = 'openai') AND id != ?",
                (desktop_row[0],),
            )
            con.execute(
                "INSERT INTO credential "
                "(id, integration_id, label, value, connector_id, method_id, active, time_created, time_updated) "
                "VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?) "
                "ON CONFLICT(id) DO UPDATE SET "
                "integration_id = excluded.integration_id, "
                "label = excluded.label, "
                "value = excluded.value, "
                "connector_id = excluded.connector_id, "
                "method_id = excluded.method_id, "
                "active = 1, "
                "time_created = excluded.time_created, "
                "time_updated = excluded.time_updated",
                (
                    desktop_row[0],
                    desktop_row[1],
                    desktop_row[2],
                    desktop_row[3],
                    desktop_row[4],
                    desktop_row[5],
                    desktop_row[7],
                    desktop_row[8],
                ),
            )
            con.commit()
        except Exception:
            try:
                con.rollback()
            except Exception:
                pass
            raise
        finally:
            con.close()
        os.chmod(agent_db, 0o600)
        return 0


    def main():
        if len(sys.argv) < 3:
            return 2
        mode = sys.argv[1]
        if mode == "check":
            return cmd_check(sys.argv[2:])
        if mode == "sync" and len(sys.argv) == 6:
            return cmd_sync(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5])
        return 2


    if __name__ == "__main__":
        sys.exit(main())
  '';

  secretPath =
    name:
    if config ? sops && config.sops.secrets ? ${name} then config.sops.secrets.${name}.path else "";

  bwrapExec = pkgs.writeShellApplication {
    name = "gt-bwrap-exec";
    runtimeInputs = [
      bwrapPkg
      coreutilsPkg
    ];
    text = ''
      if [ "$#" -eq 0 ]; then
        echo "gt-bwrap-exec: no command to run" >&2
        exit 64
      fi

      host_home="''${HOME:-}"
      gastown_root="''${GASTOWN_ROOT:-$host_home/.local/state/gastown}"
      agent_home="''${GASTOWN_AGENT_HOME:-$gastown_root/agent-home}"
      town_state="''${GASTOWN_TOWN_STATE:-}"
      system_path="''${GASTOWN_SYSTEM_PATH:-$PATH}"
      contract="''${GASTOWN_POLECAT_CONTRACT:-}"

      mkdir -p \
        "$agent_home/.config/opencode" \
        "$agent_home/.config/claude" \
        "$agent_home/.local/share" \
        "$agent_home/.local/state" \
        "$agent_home/.cache"

      bwrap_args=(
        --unshare-all
        --share-net
        --die-with-parent
        --cap-drop ALL
        --ro-bind /nix/store /nix/store
        --ro-bind-try /run/current-system/sw/bin /run/current-system/sw/bin
        --symlink /run/current-system/sw/bin /bin
        --dir /usr
        --symlink /run/current-system/sw/bin /usr/bin
        --dev /dev
        --proc /proc
        --tmpfs /tmp
        --ro-bind-try /etc/ssl /etc/ssl
        --ro-bind-try /etc/resolv.conf /etc/resolv.conf
        --ro-bind-try /etc/hosts /etc/hosts
        --ro-bind-try /etc/nsswitch.conf /etc/nsswitch.conf
        --ro-bind-try /etc/localtime /etc/localtime
        --setenv HOME "$agent_home"
        --setenv XDG_DATA_HOME "$agent_home/.local/share"
        --setenv XDG_CONFIG_HOME "$agent_home/.config"
        --setenv XDG_STATE_HOME "$agent_home/.local/state"
        --setenv XDG_CACHE_HOME "$agent_home/.cache"
        --setenv PATH "$system_path"
        --setenv TMPDIR /tmp
        --unsetenv TMUX
        --unsetenv SSH_AUTH_SOCK
        --unsetenv SSH_AGENT_PID
      )

      if [ -n "$host_home" ] && [ "$host_home" != "/" ]; then
        bwrap_args+=(--tmpfs "$host_home")
      fi

      bwrap_args+=(--bind "$gastown_root" "$gastown_root")

      if [ -n "$contract" ] && [ -f "$contract" ]; then
        bwrap_args+=(--ro-bind "$contract" "$agent_home/.config/opencode/AGENTS.md")
        bwrap_args+=(--ro-bind "$contract" "$agent_home/.config/claude/CLAUDE.md")
      fi

      if [ -n "$town_state" ] && [ -f "$town_state/home/.gitconfig" ]; then
        bwrap_args+=(--ro-bind "$town_state/home/.gitconfig" "$agent_home/.gitconfig")
      fi

      # Answer Claude Code's first-run dialogs for the isolated agent home so a
      # headless patrol never stops at onboarding, theme or workspace trust.
      # The project is the physical working directory Claude Code will see.
      ${scriptsPkg}/bin/gt-bwrap-prepare "$agent_home" "$(pwd -P)" || true

      if [ "$1" = opencode ] && [ "$#" -gt 3 ]; then
        last="''${!#}"
        case "$last" in
          -*) ;;
          *[[:space:]]*) set -- "''${@:1:$(($# - 1))}" --prompt "$last" ;;
          *) ;;
        esac
      fi

      exec ${bwrapPkg}/bin/bwrap "''${bwrap_args[@]}" -- "$@"
    '';
  };

  agentLogin = pkgs.writeShellApplication {
    name = "gastown-agent-login";
    runtimeInputs = [
      coreutilsPkg
      opencodePkg
    ];
    text = ''
      provider="''${1:-openai}"

      export HOME=${agentHome}
      export XDG_DATA_HOME="$HOME/.local/share"
      export XDG_CONFIG_HOME="$HOME/.config"
      export XDG_STATE_HOME="$HOME/.local/state"
      export XDG_CACHE_HOME="$HOME/.cache"

      mkdir -p \
        "$XDG_DATA_HOME" \
        "$XDG_CONFIG_HOME" \
        "$XDG_STATE_HOME" \
        "$XDG_CACHE_HOME"

      echo "gastown-agent-login: signing in to $provider with the isolated agent home $HOME" >&2
      exec ${opencodePkg}/bin/opencode --standalone auth login "$provider"
    '';
  };

  mkTown =
    name: town:
    let
      cfgTown = town;
      state = "${stateRoot}/towns/${name}";
      townRoot = "${state}/town";
      rig =
        if cfgTown.rig != "" then
          cfgTown.rig
        else
          lib.replaceStrings [ "-" "." " " ] [ "_" "_" "_" ] (lib.baseNameOf cfgTown.repo);

      roleModels = lib.mapAttrs (
        _: baseRole:
        if baseRole == patrolRole then
          patrolModel
        else
          providers.getModelForRole baseRole providers.activeProvider
      ) cfgTown.roles;

      resolvedRoles = lib.filterAttrs (_: model: model != null) roleModels;

      presets = lib.map agentPreset (lib.unique (lib.attrValues resolvedRoles));

      agentNames = lib.map (preset: preset.name) presets;

      roleAgents = lib.mapAttrs (_: agentNameFor) resolvedRoles;

      agentNameFor =
        modelId:
        let
          parts = splitModel modelId;
        in
        "${runtimeOf parts.provider}-${parts.provider}-${slug parts.model}";

      defaultAgent = roleAgents.polecat or (lib.head agentNames);

      usedProviders = lib.unique (
        map (model: (splitModel model).provider) (lib.attrValues resolvedRoles)
      );
      usesAnthropic = lib.elem "anthropic" usedProviders;
      usesOpenAI = lib.elem "openai" usedProviders;

      agentsJson = pkgs.writeText "gastown-agents-${name}.json" (
        builtins.toJSON {
          version = 1;
          agents = lib.listToAttrs (map (preset: lib.nameValuePair preset.value.name preset.value) presets);
        }
      );

      townSettingsJson = pkgs.writeText "gastown-town-settings-${name}.json" (
        builtins.toJSON {
          role_agents = roleAgents;
          disabled_patrols = cfgTown.disabledPatrols;
          default_agent = defaultAgent;
          scheduler = if cfgTown.maxPolecats != null then { max_polecats = cfgTown.maxPolecats; } else null;
        }
      );

      rigSettingsJson = pkgs.writeText "gastown-rig-settings-${name}.json" (
        builtins.toJSON {
          merge_queue = {
            enabled = true;
            on_conflict = "assign_back";
            run_tests = false;
            gates = lib.listToAttrs (
              (lib.imap1 (
                index: check:
                lib.nameValuePair "10-checks-${toString index}" {
                  cmd = check;
                  phase = "pre-merge";
                }
              ) cfgTown.checks)
              ++ [
                (lib.nameValuePair "00-protect" {
                  cmd = lib.concatStringsSep " " (
                    [
                      "gt-bridge protect"
                      "--repo"
                      "."
                      "--base"
                      cfgTown.baseBranch
                    ]
                    ++ lib.concatMap (path: [
                      "--protect"
                      path
                    ]) cfgTown.protect
                  );
                  phase = "post-squash";
                })
              ]
            );
          };
        }
      );

      launcher = pkgs.writeShellApplication {
        name = "gastown-town-${name}-launch";
        runtimeInputs = [
          coreutilsPkg
          jqPkg
          pythonPkg
        ];
        text = ''
          town=${lib.escapeShellArg name}
          unit="gastown-town-${name}.service"
          state=${lib.escapeShellArg state}
          town_root="$state/town"
          origin="$state/origin.git"
          tmux_dir="$state/tmux"
          rig=${lib.escapeShellArg rig}
          repo=${lib.escapeShellArg cfgTown.repo}
          dolt_port=${lib.escapeShellArg (toString cfgTown.doltPort)}
          profile=${lib.escapeShellArg cfg.providerProfile}
          agent_home="''${GASTOWN_AGENT_HOME-${lib.escapeShellArg agentHome}}"
          desktop_opencode_db="''${OPENCODE_DESKTOP_DB-$HOME/.local/share/opencode/opencode.db}"
          providers=${lib.escapeShellArg (lib.concatStringsSep " " usedProviders)}
          agents_file="''${GASTOWN_AGENTS_FILE-${lib.escapeShellArg agentsJson}}"
          town_settings_file="''${GASTOWN_TOWN_SETTINGS_FILE-${lib.escapeShellArg townSettingsJson}}"
          rig_settings_file="''${GASTOWN_RIG_SETTINGS_FILE-${lib.escapeShellArg rigSettingsJson}}"
          ollama_key_file="''${OLLAMA_KEY_FILE-${lib.escapeShellArg (secretPath "opencode/ollama_api_key")}}"
          nvidia_key_file="''${NVIDIA_KEY_FILE-${lib.escapeShellArg (secretPath "opencode/nvidia_api_key")}}"
          ${lib.optionalString usesAnthropic ''
            claude_token_file="''${CLAUDE_TOKEN_FILE-${
              lib.escapeShellArg (if cfgTown.claudeTokenFile != null then cfgTown.claudeTokenFile else "")
            }}"
          ''}
          max_polecats=${
            lib.escapeShellArg (if cfgTown.maxPolecats != null then toString cfgTown.maxPolecats else "null")
          }

          refuse() {
            echo "gastown-town-$town: $*" >&2
            exit 78
          }

          load_secret() {
            name="''${1:-}"
            file="''${2:-}"
            if [ -z "$name" ] || [ -z "$file" ] || [ ! -r "$file" ]; then
              return 0
            fi
            value="$(cat "$file")"
            if [ -n "$value" ]; then
              export "$name=$value"
            fi
          }

          load_credentials() {
            load_secret OLLAMA_API_KEY "$ollama_key_file"
            load_secret NVIDIA_API_KEY "$nvidia_key_file"
            ${lib.optionalString usesAnthropic ''
              if [ -z "''${CLAUDE_CODE_OAUTH_TOKEN:-}" ]; then
                load_secret CLAUDE_CODE_OAUTH_TOKEN "$claude_token_file"
              fi
              if [ -z "''${CLAUDE_CODE_OAUTH_TOKEN:-}" ]; then
                token="$(${pythonPkg}/bin/python3 ${claudeTokenLookup} || true)"
                if [ -n "$token" ]; then
                  export CLAUDE_CODE_OAUTH_TOKEN="$token"
                fi
              fi
            ''}
            ${lib.optionalString usesOpenAI ''
              if [ "''${1:-}" != "--read-only" ]; then
                ${pythonPkg}/bin/python3 ${openaiCredentialHelper} sync \
                  "$desktop_opencode_db" \
                  "$agent_home/.local/share/opencode/opencode.db" \
                  ${opencodePkg}/bin/opencode \
                  "$agent_home" || true
              fi
            ''}
          }

          preflight() {
            missing=0
            for provider in $providers; do
              case "$provider" in
                ollama-cloud)
                  if [ -z "''${OLLAMA_API_KEY:-}" ]; then
                    echo "gastown-town-$town: the $profile profile uses ollama-cloud but OLLAMA_API_KEY is not available" >&2
                    missing=1
                  fi
                  ;;
                nvidia)
                  if [ -z "''${NVIDIA_API_KEY:-}" ]; then
                    echo "gastown-town-$town: the $profile profile uses nvidia but NVIDIA_API_KEY is not available" >&2
                    missing=1
                  fi
                  ;;
                anthropic)
                  if [ -z "''${CLAUDE_CODE_OAUTH_TOKEN:-}" ]; then
                    echo "gastown-town-$town: the $profile profile uses anthropic but no Claude subscription token is available" >&2
                    missing=1
                  fi
                  ;;
                openai)
                  if [ "''${1:-}" = "--read-only" ]; then
                    if ! ${pythonPkg}/bin/python3 ${openaiCredentialHelper} check \
                      "$agent_home/.local/share/opencode/opencode.db" \
                      "$desktop_opencode_db"; then
                      echo "gastown-town-$town: the $profile profile uses openai but neither the isolated agent home nor desktop OpenCode has an active OpenAI credential; sign in with opencode or run gastown-agent-login openai" >&2
                      missing=1
                    fi
                  elif ! ${pythonPkg}/bin/python3 ${openaiCredentialHelper} check \
                    "$agent_home/.local/share/opencode/opencode.db"; then
                    echo "gastown-town-$town: the $profile profile uses openai but the isolated agent home has no active OpenAI credential; sign in with opencode or run gastown-agent-login openai" >&2
                    missing=1
                  fi
                  ;;
              esac
            done
            if [ "$missing" -ne 0 ]; then
              exit 78
            fi
          }

          sync_town() {
            local settings rig_settings

            mkdir -p "$town_root/settings" "$town_root/$rig"
            install -m 0644 "$agents_file" "$town_root/settings/agents.json"

            settings="$town_root/settings/config.json"
            if [ ! -f "$settings" ]; then
              printf '{}\n' > "$settings"
            fi
            ${townSyncScript}/bin/gastown-town-sync "$town_settings_file" "$settings" > "$settings.nix"
            mv "$settings.nix" "$settings"

            rig_settings="$town_root/$rig/config.json"
            if [ ! -f "$rig_settings" ]; then
              printf '{}\n' > "$rig_settings"
            fi
            ${jqPkg}/bin/jq \
              --slurpfile owned "$rig_settings_file" \
              '. + $owned[0]' "$rig_settings" > "$rig_settings.nix"
            mv "$rig_settings.nix" "$rig_settings"
          }

          if [ "''${1:-}" = "--preflight-only" ]; then
            load_credentials --read-only
            preflight --read-only
            echo "gastown-town-$town: credentials for profile $profile are present" >&2
            exit 0
          fi

          if [ "''${GASTOWN_NATIVE_SERVICE:-}" != "1" ]; then
            refuse "refusing to start outside $unit: GASTOWN_NATIVE_SERVICE is not 1"
          fi
          if ! ${cgroupUnitScript}/bin/gastown-cgroup-unit "$unit"; then
            refuse "refusing to start outside $unit: /proc/self/cgroup has no $unit path component"
          fi

          load_credentials

          preflight

          mkdir -p "$state" "$tmux_dir" "$state/home"

          export GIT_CONFIG_GLOBAL="$state/home/.gitconfig"
          cat > "$state/home/.gitconfig" <<'GITCONFIG'
          [user]
            name = gastown
            email = gastown@localhost
          [init]
            defaultBranch = main
          [beads]
            role = maintainer
          [safe]
            directory = *
          GITCONFIG

          if [ ! -d "$origin" ]; then
            ${pkgs.git}/bin/git clone --bare "$repo" "$origin"
          fi

          if [ ! -d "$town_root" ]; then
            ${gastownPkg}/bin/gt install "$town_root" --name "$town" --dolt-port "$dolt_port"
          fi

          if [ ! -d "$town_root/.git" ]; then
            ${pkgs.git}/bin/git init -q "$town_root"
          fi

          cd "$town_root"
          if ! ${jqPkg}/bin/jq -e --arg rig "$rig" '(.rigs // {}) | has($rig)' "$town_root/mayor/rigs.json" >/dev/null 2>&1; then
            ${gastownPkg}/bin/gt dolt start
            ${gastownPkg}/bin/gt rig add "$rig" "file://$origin"
          fi

          ${gastownPkg}/bin/gt doctor --fix --no-start || echo "gastown-town-$town: gt doctor --fix reported a problem; continuing" >&2

          sync_town

          printf '{"profile": "%s", "maxPolecats": %s, "appliedAt": "%s"}\n' \
            "$profile" "$max_polecats" "$(date -Iseconds)" > "$state/applied-spec.json"

          ${gastownPkg}/bin/gt dolt start

          dolt_ready=0
          for _ in $(seq 1 60); do
            if (exec 3<>"/dev/tcp/127.0.0.1/$dolt_port") 2>/dev/null; then
              dolt_ready=1
              break
            fi
            sleep 1
          done
          if [ "$dolt_ready" -ne 1 ]; then
            echo "gastown-town-$town: Dolt did not accept connections on port $dolt_port within 60s" >&2
            exit 1
          fi

          rm -f -- /tmp/beads-circuit/beads-dolt-circuit-127-0-0-1-"$dolt_port"-*.json

          exec ${gastownPkg}/bin/gt daemon run
        '';
      };

      stopScript = pkgs.writeShellApplication {
        name = "gastown-town-${name}-down";
        runtimeInputs = [
          coreutilsPkg
          isolatedTmux
        ];
        text = ''
          town_root=${lib.escapeShellArg townRoot}
          if [ ! -d "$town_root" ]; then
            exit 0
          fi
          cd "$town_root"
          status=0
          ${gastownPkg}/bin/gt down --quiet || status=$?
          for socket in ${lib.escapeShellArg state}/tmux/tmux-*/*; do
            if [ -S "$socket" ]; then
              tmux -S "$socket" kill-server 2>/dev/null || true
            fi
          done
          exit "$status"
        '';
      };
    in
    {
      inherit
        cfgTown
        name
        state
        launcher
        stopScript
        agentsJson
        townSettingsJson
        rigSettingsJson
        usedProviders
        rig
        ;
      unit = "gastown-town-${name}";
    };

  towns = lib.filterAttrs (_: town: town.enable) cfg.towns;

  townUnits = lib.mapAttrsToList mkTown towns;

  nativePorts = lib.map (town: town.cfgTown.doltPort) townUnits;

  # The declarative town settings sync. It replaces the keys Nix owns and
  # leaves every other key of town/settings/config.json untouched. The
  # scheduler object is merged field by field, so a field Gas Town wrote
  # survives a sync.
  townSyncProgram = pkgs.writeText "gastown-town-sync.jq" ''
    ($owned[0]) as $o
    | . + ($o | del(.scheduler))
    | if $o.scheduler == null
      then del(.scheduler.max_polecats)
      else .scheduler = ((.scheduler // {}) + $o.scheduler)
      end
  '';

  # The declarative town settings sync. It prints the merged result on stdout
  # and writes nothing, so the sync can be exercised against a throwaway file
  # without touching a town.
  townSyncScript = pkgs.writeShellApplication {
    name = "gastown-town-sync";
    runtimeInputs = [
      jqPkg
    ];
    text = ''
      owned="''${1:?usage: gastown-town-sync <owned-settings> <town-settings>}"
      settings="''${2:?usage: gastown-town-sync <owned-settings> <town-settings>}"

      exec ${jqPkg}/bin/jq --slurpfile owned "$owned" -f ${townSyncProgram} "$settings"
    '';
  };

  # The service identity guard. It compares the unit name with every path
  # component of the cgroup path of the process, so a component that merely
  # contains or resembles the unit name never matches.
  cgroupUnitScript = pkgs.writeShellApplication {
    name = "gastown-cgroup-unit";
    text = ''
      wanted="''${1:?usage: gastown-cgroup-unit <unit-name> [cgroup-file]}"
      file="''${2:-/proc/self/cgroup}"
      parts=()

      while IFS= read -r line; do
        path="''${line#*:*:}"
        IFS='/' read -ra parts <<< "$path"
        for part in "''${parts[@]}"; do
          if [ "$part" = "$wanted" ]; then
            exit 0
          fi
        done
      done < "$file"

      exit 1
    '';
  };

  townModule = types.submodule {
    options = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "Run this native town as a systemd user service.";
      };
      repo = mkOption {
        type = types.str;
        description = "Git repository that holds the base ready commits. The town works on a bare mirror of it.";
      };
      baseBranch = mkOption {
        type = types.str;
        default = "main";
        description = "Base branch of the repository and of the mirror.";
      };
      rig = mkOption {
        type = types.str;
        default = "";
        description = "Name of the rig inside the town. Defaults to the repository directory name.";
      };
      doltPort = mkOption {
        type = types.port;
        description = "Dolt port of this town. It must be unique across native towns and legacy campaigns.";
      };
      checks = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Commands the refinery runs before the merge (pre-merge gates).";
      };
      toolchain = mkOption {
        type = types.listOf types.package;
        default = [ ];
        description = "Packages put on the PATH of the town service and of its agent sandboxes, so the town gates and agents can run the project's own tooling.";
      };
      protect = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Paths the refinery must never accept (post-squash gate, checked by gt-bridge protect).";
      };
      disabledPatrols = mkOption {
        type = types.listOf types.str;
        default = [ ];
        example = [ "wisp_reaper" ];
        description = "Gas Town daemon patrols turned off in town/settings/config.json. Empty keeps every patrol enabled.";
      };
      maxPolecats = mkOption {
        type = types.nullOr types.ints.positive;
        default = null;
        description = ''
          Maximum concurrent polecats of this town, counted across all of its rigs.
          The value is written to scheduler.max_polecats in town/settings/config.json,
          which the native scheduler reads for polecat admission. Null removes the
          key again, which leaves the native default: direct dispatch without a cap.
        '';
      };
      roles = mkOption {
        type = types.attrsOf types.str;
        default = defaultRoles;
        description = ''
          Map Gas Town roles to roles from the active provider profile.
          gastown-patrol selects Claude Haiku when the profile includes Anthropic,
          or the profile's gentle-ai-worker otherwise.
        '';
      };
      claudeTokenFile = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = ''
          File holding the Claude subscription token, used only when an effective
          role uses Anthropic. If neither the environment nor this file supplies
          a token, the launcher checks the desktop OpenCode credential store.
        '';
      };
      autostart = mkOption {
        type = types.bool;
        default = true;
        description = "Start this town at boot. When false the unit exists and you start it with systemctl --user start gastown-town-<name>.";
      };
    };
  };
in
{
  options.home.gastown = {
    providerProfile = mkOption {
      type = types.str;
      default = config.home.opencode.activeProviderName;
      description = ''
        Name of the provider profile in shared/opencode/providers-base.nix that every
        native town inherits. It defaults to the active OpenCode profile and is
        changed in one line; the town applies it on the next start.
      '';
    };

    towns = mkOption {
      type = types.attrsOf townModule;
      default = { };
      description = "Native Gas Town towns. Each town owns its own state directory, systemd unit and Dolt port.";
    };
  };

  config = mkMerge [
    {
      home.packages = [
        bwrapExec
        agentLogin
        bridgePkg
      ];
    }

    (mkIf (townUnits != [ ]) {
      systemd.user.enable = true;

      systemd.user.services = lib.listToAttrs (
        map (
          town:
          lib.nameValuePair town.unit {
            Unit = {
              Description = "Native Gas Town town ${town.name}";
              X-RestartIfChanged = false;
              After = [ "network-online.target" ];
              Wants = [ "network-online.target" ];
            };
            Service = {
              Type = "simple";
              ExecStart = "${town.launcher}/bin/gastown-town-${town.name}-launch";
              ExecStop = "${town.stopScript}/bin/gastown-town-${town.name}-down";
              Environment = [
                "GASTOWN_NATIVE_SERVICE=1"
                "GASTOWN_PROVIDER_PROFILE=${cfg.providerProfile}"
                "GASTOWN_ROOT=${stateRoot}"
                "GASTOWN_AGENT_HOME=${agentHome}"
                "GASTOWN_TOWN_STATE=${town.state}"
                "GASTOWN_POLECAT_CONTRACT=${contractFile}"
                "GASTOWN_SYSTEM_PATH=${mkSystemPath town.cfgTown.toolchain}"
                "GASTOWN_AGENTS_FILE=${town.agentsJson}"
                "GASTOWN_TOWN_SETTINGS_FILE=${town.townSettingsJson}"
                "GASTOWN_RIG_SETTINGS_FILE=${town.rigSettingsJson}"
                "PATH=${mkSystemPath town.cfgTown.toolchain}"
                "TMUX_TMPDIR=${town.state}/tmux"
              ]
              ++ lib.optional (
                town.cfgTown.maxPolecats != null
              ) "GASTOWN_MAX_POLECATS=${toString town.cfgTown.maxPolecats}";
              Restart = "on-failure";
              RestartSec = "30s";
              RestartPreventExitStatus = "78";
              KillMode = "control-group";
              TimeoutStopSec = "120s";
            };
            Install.WantedBy = lib.optional town.cfgTown.autostart "default.target";
          }
        ) townUnits
      );
    })

    {
      assertions = [
        {
          assertion = providers.activeProvider != null;
          message = "home.gastown.providerProfile: unknown profile in shared/opencode/providers-base.nix.";
        }
        {
          assertion = builtins.all (town: town.cfgTown.repo != "") townUnits;
          message = "home.gastown.towns: every town needs a repository.";
        }
        {
          assertion = builtins.all (town: builtins.match "[A-Za-z0-9_]+" town.rig != null) townUnits;
          message = "home.gastown.towns: rig name must match [A-Za-z0-9_]+ (gt forbids hyphens, dots, spaces and slashes).";
        }
        {
          assertion = builtins.length (lib.unique nativePorts) == builtins.length nativePorts;
          message = "home.gastown.towns: doltPort must be unique per native town.";
        }
      ];
    }
  ];
}
