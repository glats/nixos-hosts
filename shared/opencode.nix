{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:

with lib;

let
  providers = import ./opencode/providers-base.nix {
    inherit lib;
    activeProviderName = config.home.opencode.activeProviderName;
  };

  githubRareTools = [
    "assign_copilot_to_issue"
    "create_repository"
    "fork_repository"
    "get_label"
    "get_latest_release"
    "get_release_by_tag"
    "get_tag"
    "get_team_members"
    "get_teams"
    "list_issue_types"
    "list_releases"
    "list_repository_collaborators"
    "list_tags"
    "request_copilot_review"
    "search_users"
    "sub_issue_write"
  ];

  mkRuntimeConfig = import ./opencode/runtime-config.nix;

  profileProviders = lib.unique (
    map (role: lib.head (lib.splitString "/" role)) (
      lib.attrValues (if providers.activeProvider == null then { } else providers.activeProvider.roles)
    )
  );
  secretEnvSources = [
    {
      env = "NVIDIA_API_KEY";
      secret = "opencode/nvidia_api_key";
      provider = null;
    }
    {
      env = "CONTEXT7_API_KEY";
      secret = "opencode/context7_api_key";
      provider = null;
    }
    {
      env = "OLLAMA_API_KEY";
      secret = "opencode/ollama_api_key";
      provider = "ollama-cloud";
    }
  ];
  secretEnv = listToAttrs (
    map (source: nameValuePair source.env config.sops.secrets.${source.secret}.path) (
      filter (source: source.provider == null || elem source.provider profileProviders) secretEnvSources
    )
  );
  openfangEnabled = config.home ? openfang && config.home.openfang.enable;
  nativeDiscovery = pkgs.runCommand "gentle-ai-native-discovery" { } ''
    mkdir -p "$out/bin"
    ln -s ${pkgs.opencode}/bin/opencode "$out/bin/opencode"
  '';
  gentleManaged =
    pkgs.runCommand "gentle-ai-managed"
      {
        nativeBuildInputs = [ pkgs.makeBinaryWrapper ];
      }
      ''
        mkdir -p "$out/bin"
        makeBinaryWrapper ${pkgs.gentle-ai}/bin/gentle-ai "$out/bin/gentle-ai" \
          --prefix PATH : ${
            lib.makeBinPath [
              nativeDiscovery
              pkgs.git
            ]
          }
      '';
  opencodePackage =
    pkgs.runCommand "opencode-managed"
      {
        nativeBuildInputs = [ pkgs.makeBinaryWrapper ];
      }
      ''
        mkdir -p "$out/bin"
        makeBinaryWrapper ${pkgs.opencode}/bin/opencode "$out/bin/opencode" \
          --set GPG_TTY "" \
          --set PINENTRY_USER_DATA opencode \
          --prefix PATH : ${
            lib.makeBinPath [
              gentleManaged
              pkgs.git
            ]
          }
      '';
in
{
  imports = [
    ./opencode/agents.nix
    ./ai-assets.nix
    ./opencode/permissions.nix
  ];

  options.home.opencode = {
    enable = mkEnableOption "OpenCode configuration with declarative JSON generation";
    browserMcp = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "Enable the pinned BrowserMCP server as a local MCP.";
      };
      package = mkOption {
        type = types.package;
        default = pkgs.browsermcp-v2;
        description = "Pinned BrowserMCP package.";
      };
      location = mkOption {
        type = types.enum [ "global" ];
        default = "global";
        readOnly = true;
        description = "BrowserMCP is emitted globally.";
      };
    };

    extraInitContent = mkOption {
      type = types.lines;
      default = "";
      description = "Extra zsh initContent appended after API key exports. Use for platform-specific shell setup.";
    };

    secretEnv = mkOption {
      type = types.attrsOf types.str;
      readOnly = true;
      default = secretEnv;
      description = ''
        Environment variable name to sops secret path for the API keys the
        active profile can use. A provider-bound key is exported only when the
        active profile in providers-base.nix routes a role to that provider,
        so unused providers are never registered by OpenCode.
      '';
    };

    activeProviderName = mkOption {
      type = types.str;
      default = lib.mkDefault "personal";
      description = ''
        Name of the active OpenCode profile in
        shared/opencode/providers-base.nix (one of its profile names, for
        example "personal", "anthropic" or "work"). Per-host plain assignments
        override this default without needing `mkForce`.
      '';
    };

    compactionBuffer = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "80%";
      description = ''
        OpenCode `compaction.buffer`: share of each model's context window kept
        free before automatic compaction. "80%" compacts a 1M-token window near
        200k tokens. null keeps the OpenCode default.
      '';
    };

    extraAllowedProviders = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = ''
        Provider IDs appended to the global `provider.use` allow list.
        Allowing a provider does not register it or select its models.
      '';
    };

    extraMcps = mkOption {
      type = types.attrsOf (types.submodule { freeformType = types.attrs; });
      default = { };
      description = "Additional MCP servers merged only into OpenCode's runtime configuration.";
    };

    extraSkillSources = mkOption {
      type = types.listOf types.path;
      default = [ ];
      description = "Additional skill sources appended only to OpenCode's skills tree.";
    };

    extraAgentsMdSources = mkOption {
      type = types.listOf types.path;
      default = [ ];
      description = "Additional AGENTS.md sources appended only to OpenCode's AGENTS.md.";
    };

    extraPermissionRules = mkOption {
      type = types.listOf (
        types.submodule {
          options = {
            action = mkOption {
              type = types.str;
            };
            resource = mkOption {
              type = types.str;
            };
            effect = mkOption {
              type = types.enum [
                "allow"
                "ask"
                "deny"
              ];
            };
          };
        }
      );
      default = [ ];
      description = "Additional OpenCode permission rules appended after defaults.";
    };

    quotaPlugin = mkOption {
      type = types.nullOr types.package;
      default = pkgs.callPackage ../pkgs/opencode-quota-patched { };
      description = ''
        Local opencode-quota plugin directory loaded instead of the npm
        `@slkiser/opencode-quota@5.0.3` spec. Defaults to the pinned package
        with passive Anthropic response-header quota. null keeps the npm spec.
      '';
    };

    disabledTools = mkOption {
      type = types.listOf types.str;
      default = concatMap (server: map (tool: "${server}_${tool}") githubRareTools) (
        [ "github-personal" ] ++ optional config.home.workProfile.enable "github-work"
      );
      description = ''
        Fully-qualified tool names disabled globally (serialized as
        tools."name" = false). OpenCode removes disabled tools from the
        provider request entirely, so their schemas stop costing tokens
        on every turn. Default prunes rarely-used GitHub tool families
        (releases, tags, teams, collaborators, repo creation/fork,
        Copilot, sub-issues) from both GitHub MCP servers.
      '';
    };

  };

  config = mkMerge [
    (mkIf config.home.opencode.enable {
      home.activation.migrateOpencodeLayout = config.lib.dag.entryBefore [ "checkLinkTargets" ] ''
        ${pkgs.nixos-scripts}/bin/opencode-layout-migrate ${
          lib.optionalString (!openfangEnabled) "--retire-openfang-skills"
        }
      '';

      home.ai-tools.enable = true;
      home.ai-tools.gentlePackage = gentleManaged;
      home.packages = [ opencodePackage ];

      programs.zsh.initContent = lib.mkAfter ''
        ${concatStringsSep "\n" (
          mapAttrsToList (env: path: ''
            if [ -f "${path}" ]; then
              export ${env}="$(cat ${path})"
            fi
          '') config.home.opencode.secretEnv
        )}
        ${config.home.opencode.extraInitContent}
      '';
    })

    (mkIf config.home.opencode.enable (mkRuntimeConfig {
      inherit
        config
        lib
        pkgs
        providers
        gentleManaged
        openfangEnabled
        ;
      cfg = config.home.opencode;
      assetRevision = inputs.gentle-ai-src.rev;
    }))
  ];
}
