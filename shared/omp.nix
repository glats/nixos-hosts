{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.home.omp;
  isLinux = pkgs.stdenv.hostPlatform.isLinux;
  localConfig = "~/.omp/local.yml";
  yamlFormat = pkgs.formats.yaml { };

  allMcps = config.home.ai-assets.mcps // config.home.ai-assets.extraMcps;
  enabledMcps = lib.filterAttrs (_name: mcp: mcp.enabled or false) allMcps;
  envReference = builtins.replaceStrings [ "{env:" ] [ "\${" ];
  convertValues = lib.mapAttrs (_name: value: envReference (toString value));

  ompMcpServers = lib.mapAttrs (
    _name: mcp:
    if mcp.type == "local" then
      {
        type = "stdio";
        command = builtins.head mcp.command;
        args = builtins.tail mcp.command;
      }
      // lib.optionalAttrs (mcp ? environment) { env = convertValues mcp.environment; }
    else
      {
        type = "http";
        inherit (mcp) url;
      }
      // lib.optionalAttrs ((mcp.headers or { }) != { }) { headers = convertValues mcp.headers; }
  ) enabledMcps;

  browserMcpServer = {
    type = "stdio";
    command = "${cfg.browserMcp.package}/bin/mcp-server-browsermcp";
    args = [ ];
  };

  secretFile =
    name: lib.optionalString (config.sops.secrets ? ${name}) config.sops.secrets.${name}.path;
  secretEnv = lib.filterAttrs (_env: path: path != "") (
    lib.mapAttrs (_env: secretFile) cfg.secretEnvFiles
  );

  declarativeConfig = pkgs.writeText "omp-declarative.yml" (builtins.toJSON cfg.settings);

  launchOverlay = ''
    local_config="$HOME/.omp/local.yml"
    if [ ! -e "$local_config" ]; then
      mkdir -p "$(dirname "$local_config")"
      echo "# Mutable hot overrides for omp; outranks the declarative overlay." > "$local_config"
    fi
    export PI_CONFIG_FILES="''${PI_CONFIG_FILES-${declarativeConfig}:$local_config}"
    if [ -z "''${NODE_EXTRA_CA_CERTS-}" ] && [ -r "''${NIX_SSL_CERT_FILE-}" ]; then
      export NODE_EXTRA_CA_CERTS="$NIX_SSL_CERT_FILE"
    fi
  '';

  secretLaunch = lib.mapAttrsToList (
    env: path: ''if [ -r ${path} ]; then export ${env}="$(< ${path})"; fi''
  ) secretEnv;

  wrapped = pkgs.symlinkJoin {
    name = "${cfg.package.name}-wrapped";
    inherit (cfg.package) meta;
    paths = [ cfg.package ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/omp \
        ${
          lib.concatMapStringsSep " " (snippet: "--run ${lib.escapeShellArg snippet}") (
            [ launchOverlay ] ++ secretLaunch
          )
        } \
        ${lib.concatStringsSep " " (
          lib.mapAttrsToList (
            name: value: "--set-default ${name} ${lib.escapeShellArg value}"
          ) cfg.environment
        )}
    '';
  };

  chain = primary: fallbacks: { inherit primary fallbacks; };
  basePersonalRoles = {
    plan = chain "anthropic/claude-opus-5-5:high" [
      "openai-codex/gpt-6.3-astra"
      "openai-codex/gpt-6.2-sol"
      "ollama-cloud/deepseek-v4-pro"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "mistral/mistral-large-4"
      "nvidia/moonshotai/kimi-k3.1-pro"
      "google/gemini-3-flash-preview"
      "openrouter/openrouter/free"
    ];
    advisor = chain "anthropic/claude-sonnet-5-5" [
      "openai-codex/gpt-6.3-astra"
      "openai-codex/gpt-6.2-sol"
      "ollama-cloud/deepseek-v4-pro"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "mistral/mistral-large-4"
      "nvidia/moonshotai/kimi-k3.1-pro"
      "google/gemini-3-flash-preview"
      "openrouter/openrouter/free"
    ];
    default = chain "openai-codex/gpt-6.2-sol" [
      "anthropic/claude-sonnet-5-5"
      "ollama-cloud/deepseek-v4-pro"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "mistral/mistral-large-4"
      "mistral/devstral-medium-latest"
      "nvidia/moonshotai/kimi-k3.1-pro"
      "google/gemini-3-flash-preview"
      "openrouter/openrouter/free"
    ];
    task = chain "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium" [
      "ollama-cloud/deepseek-v4.1-flash:medium"
      "openai-codex/gpt-6.2-sol:medium"
      "anthropic/claude-sonnet-5-5:medium"
      "nvidia/minimaxai/minimax-m3.1-flash:medium"
      "mistral/devstral-medium-latest:medium"
      "google/gemini-3-flash-preview:medium"
      "google/gemini-3.1-flash-lite:medium"
      "openrouter/openrouter/free:medium"
    ];
    smol = chain "nvidia/minimaxai/minimax-m3.1-flash" [
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "google/gemini-3.1-flash-lite"
      "mistral/labs-devstral-small-2512"
      "openrouter/openrouter/free"
      "ollama-cloud/deepseek-v4.1-flash"
      "openai-codex/gpt-6-luna"
      "anthropic/claude-haiku-5-5"
    ];
  };
  basePersonalProviderChains = {
    "ollama-cloud/*" = [
      "openai-codex/gpt-6.2-sol"
      "anthropic/claude-sonnet-5-5"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "mistral/devstral-medium-latest"
      "nvidia/moonshotai/kimi-k3.1-pro"
      "google/gemini-3-flash-preview"
      "openrouter/openrouter/free"
    ];
    "anthropic/*" = [
      "openai-codex/gpt-6.3-astra"
      "openai-codex/gpt-6.2-sol"
      "ollama-cloud/deepseek-v4-pro"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "mistral/mistral-large-4"
      "nvidia/moonshotai/kimi-k3.1-pro"
      "google/gemini-3-flash-preview"
      "openrouter/openrouter/free"
    ];
    "openai-codex/*" = [
      "anthropic/claude-sonnet-5-5"
      "ollama-cloud/deepseek-v4-pro"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "mistral/devstral-medium-latest"
      "nvidia/moonshotai/kimi-k3.1-pro"
      "google/gemini-3-flash-preview"
      "openrouter/openrouter/free"
    ];
    "nvidia/minimaxai/minimax-m3.1-flash" = [
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "google/gemini-3.1-flash-lite"
      "mistral/labs-devstral-small-2512"
      "openrouter/openrouter/free"
      "ollama-cloud/deepseek-v4.1-flash"
      "openai-codex/gpt-6-luna"
      "anthropic/claude-haiku-5-5"
    ];
    "nvidia/*" = [
      "ollama-cloud/deepseek-v4.1-flash"
      "openai-codex/gpt-6.2-sol"
      "anthropic/claude-sonnet-5-5"
      "mistral/devstral-medium-latest"
      "google/gemini-3-flash-preview"
      "openrouter/openrouter/free"
    ];
    "mistral/*" = [
      "google/gemini-3-flash-preview"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "openrouter/openrouter/free"
      "ollama-cloud/deepseek-v4-pro"
      "openai-codex/gpt-6.2-sol"
      "anthropic/claude-sonnet-5-5"
    ];
    "google/*" = [
      "mistral/devstral-medium-latest"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "openrouter/openrouter/free"
      "ollama-cloud/deepseek-v4-pro"
      "openai-codex/gpt-6.2-sol"
      "anthropic/claude-sonnet-5-5"
    ];
    "openrouter/*" = [
      "mistral/devstral-medium-latest"
      "google/gemini-3-flash-preview"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "ollama-cloud/deepseek-v4-pro"
      "openai-codex/gpt-6.2-sol"
      "anthropic/claude-sonnet-5-5"
    ];
  };

  personalRoles =
    if cfg.googleGateways.enable then
      {
        plan = chain "antigravity-shield/gemini-4-neon-high" (
          [
            "antigravity-shield/gemini-4-carbon-medium"
            "agx/gemini-4-neon-xhigh"
            basePersonalRoles.plan.primary
          ]
          ++ basePersonalRoles.plan.fallbacks
        );
        advisor = chain "antigravity-shield/gemini-4-neon-medium" (
          [
            "agx/gemini-4-neon"
            "antigravity-shield/gemini-4-carbon-medium"
            basePersonalRoles.advisor.primary
          ]
          ++ basePersonalRoles.advisor.fallbacks
        );
        default = chain "antigravity-shield/gemini-4-neon-medium" (
          [
            "antigravity-shield/gemini-4-hydrogen-medium"
            basePersonalRoles.default.primary
          ]
          ++ basePersonalRoles.default.fallbacks
        );
        task = chain "antigravity-shield/gemini-4-hydrogen-medium" (
          [
            "antigravity-shield/gemini-4-neon-low"
            basePersonalRoles.task.primary
          ]
          ++ basePersonalRoles.task.fallbacks
        );
        smol = chain "antigravity-shield/gemini-4-hydrogen-low" (
          [
            basePersonalRoles.smol.primary
          ]
          ++ basePersonalRoles.smol.fallbacks
        );
      }
    else
      basePersonalRoles;

  googleProviderChains = {
    "antigravity-shield/*" = [
      "agx/gemini-4-neon"
      "openai-codex/gpt-6.2-sol"
      "anthropic/claude-sonnet-5-5"
      "ollama-cloud/deepseek-v4-pro"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "mistral/devstral-medium-latest"
      "google/gemini-3-flash-preview"
      "openrouter/openrouter/free"
    ];
    "agx/*" = [
      "antigravity-shield/gemini-4-neon-medium"
      "antigravity-shield/gemini-4-hydrogen-medium"
      "openai-codex/gpt-6.2-sol"
      "anthropic/claude-sonnet-5-5"
      "ollama-cloud/deepseek-v4-pro"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "mistral/devstral-medium-latest"
      "google/gemini-3-flash-preview"
      "openrouter/openrouter/free"
    ];
  };

  personalProviderChains =
    basePersonalProviderChains // lib.optionalAttrs cfg.googleGateways.enable googleProviderChains;

  shieldApiKeyScript = pkgs.writeShellScript "omp-shield-api-key" ''
    config_file="''${ANTIGRAVITY_SHIELD_DATA_DIR:-$HOME/.antigravity_shield}/gui_config.json"
    if [ -r "$config_file" ]; then
      ${pkgs.jq}/bin/jq -r '.proxy.api_key // empty' "$config_file"
    fi
  '';

  agxApiKeyScript = pkgs.writeShellScript "omp-agx-api-key" ''
    config_file="''${AGX_HOME:-''${XDG_CONFIG_HOME:-$HOME/.config}/agx}/gateway_config.json"
    if [ -r "$config_file" ]; then
      ${pkgs.jq}/bin/jq -r '(.keys // [] | map(select(.enabled != false and (.key // "") != "")) | .[0].key) // empty' "$config_file"
    fi
  '';

  mkGemini4Model = id: name: {
    inherit id name;
    reasoning = true;
    input = [
      "text"
      "image"
    ];
    cost = {
      input = 0;
      output = 0;
      cacheRead = 0;
      cacheWrite = 0;
    };
    contextWindow = 1048576;
    maxTokens = 65536;
  };

  gatewayCompat = {
    thinkingFormat = "openai";
    supportsStore = false;
    supportsDeveloperRole = false;
    supportsReasoningEffort = true;
    reasoningContentField = "reasoning_content";
    maxTokensField = "max_tokens";
  };

  googleModelsFile = yamlFormat.generate "omp-models.yml" {
    providers = {
      antigravity-shield = {
        baseUrl = "http://127.0.0.1:${toString cfg.googleGateways.shieldPort}/v1";
        api = "openai-completions";
        apiKey = "!${shieldApiKeyScript}";
        auth = "apiKey";
        compat = gatewayCompat;
        models = [
          (mkGemini4Model "gemini-4-neon-xhigh" "Gemini 4 Neon XHigh")
          (mkGemini4Model "gemini-4-neon-high" "Gemini 4 Neon High")
          (mkGemini4Model "gemini-4-neon-medium" "Gemini 4 Neon Medium")
          (mkGemini4Model "gemini-4-neon-low" "Gemini 4 Neon Low")
          (mkGemini4Model "gemini-4-carbon-high" "Gemini 4 Carbon High")
          (mkGemini4Model "gemini-4-carbon-medium" "Gemini 4 Carbon Medium")
          (mkGemini4Model "gemini-4-hydrogen-medium" "Gemini 4 Hydrogen Medium")
          (mkGemini4Model "gemini-4-hydrogen-low" "Gemini 4 Hydrogen Low")
        ];
      };
      agx = {
        baseUrl = "http://127.0.0.1:${toString cfg.googleGateways.agxPort}/v1";
        api = "openai-completions";
        apiKey = "!${agxApiKeyScript}";
        auth = "apiKey";
        compat = gatewayCompat;
        models = [
          (mkGemini4Model "gemini-4-neon-xhigh" "Gemini 4 Neon XHigh")
          (mkGemini4Model "gemini-4-neon" "Gemini 4 Neon")
          (mkGemini4Model "gemini-4-hydrogen" "Gemini 4 Hydrogen")
        ];
      };
    };
  };

  workRoles = {
    plan = chain "anthropic/claude-opus-5-5:high" [
      "github-copilot/claude-sonnet-5.5"
      "github-copilot/gpt-6.1-sol"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "mistral/mistral-large-4"
      "nvidia/moonshotai/kimi-k3.1-pro"
      "google/gemini-3-flash-preview"
      "openrouter/openrouter/free"
    ];
    advisor = chain "github-copilot/gpt-6.1-sol" [
      "anthropic/claude-sonnet-5-5"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "mistral/mistral-large-4"
      "nvidia/moonshotai/kimi-k3.1-pro"
      "google/gemini-3-flash-preview"
      "openrouter/openrouter/free"
    ];
    default = chain "anthropic/claude-sonnet-5-5" [
      "github-copilot/claude-sonnet-5.5"
      "github-copilot/gpt-6.1-sol"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "mistral/mistral-large-4"
      "mistral/devstral-medium-latest"
      "nvidia/moonshotai/kimi-k3.1-pro"
      "google/gemini-3-flash-preview"
      "openrouter/openrouter/free"
    ];
    task = chain "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium" [
      "github-copilot/claude-sonnet-5.5:medium"
      "github-copilot/gpt-6.1-sol:medium"
      "anthropic/claude-sonnet-5-5:medium"
      "nvidia/minimaxai/minimax-m3.1-flash:medium"
      "mistral/devstral-medium-latest:medium"
      "google/gemini-3-flash-preview:medium"
      "google/gemini-3.1-flash-lite:medium"
      "openrouter/openrouter/free:medium"
    ];
    smol = chain "nvidia/minimaxai/minimax-m3.1-flash" [
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "github-copilot/claude-haiku-5.5"
      "anthropic/claude-haiku-5-5"
      "google/gemini-3.1-flash-lite"
      "mistral/labs-devstral-small-2512"
      "openrouter/openrouter/free"
    ];
  };
  workProviderChains = {
    "anthropic/*" = [
      "github-copilot/claude-sonnet-5.5"
      "github-copilot/gpt-6.1-sol"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "mistral/mistral-large-4"
      "nvidia/moonshotai/kimi-k3.1-pro"
      "google/gemini-3-flash-preview"
      "openrouter/openrouter/free"
    ];
    "github-copilot/*" = [
      "anthropic/claude-sonnet-5-5"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "mistral/devstral-medium-latest"
      "nvidia/moonshotai/kimi-k3.1-pro"
      "google/gemini-3-flash-preview"
      "openrouter/openrouter/free"
    ];
    "nvidia/minimaxai/minimax-m3.1-flash" = [
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "github-copilot/claude-haiku-5.5"
      "anthropic/claude-haiku-5-5"
      "google/gemini-3.1-flash-lite"
      "mistral/labs-devstral-small-2512"
      "openrouter/openrouter/free"
    ];
    "nvidia/*" = [
      "github-copilot/claude-sonnet-5.5"
      "github-copilot/gpt-6.1-sol"
      "anthropic/claude-sonnet-5-5"
      "mistral/devstral-medium-latest"
      "google/gemini-3-flash-preview"
      "openrouter/openrouter/free"
    ];
    "mistral/*" = [
      "google/gemini-3-flash-preview"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "openrouter/openrouter/free"
      "github-copilot/gpt-6.1-sol"
      "anthropic/claude-sonnet-5-5"
    ];
    "google/*" = [
      "mistral/devstral-medium-latest"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "openrouter/openrouter/free"
      "github-copilot/gpt-6.1-sol"
      "anthropic/claude-sonnet-5-5"
    ];
    "openrouter/*" = [
      "mistral/devstral-medium-latest"
      "google/gemini-3-flash-preview"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b"
      "github-copilot/gpt-6.1-sol"
      "anthropic/claude-sonnet-5-5"
    ];
  };

  profiles = {
    personal = {
      roles = personalRoles;
      providerChains = personalProviderChains;
      disabledProviders = [ "groq" ];
    };
    work = {
      roles = workRoles;
      providerChains = workProviderChains;
      disabledProviders = [
        "groq"
        "openai-codex"
        "ollama-cloud"
      ];
    };
  };
  profile = profiles.${cfg.profile};
in
{
  imports = [ ./ai-assets.nix ];

  options.home.omp = {
    enable = lib.mkEnableOption "oh-my-pi (omp) with shared rules, skills, MCP servers and declarative model routing";

    profile = lib.mkOption {
      type = lib.types.enum [
        "personal"
        "work"
      ];
      default = "personal";
      description = ''
        Model routing profile. `personal`: depth roles on Anthropic and OpenAI Codex, workforce roles (`task`, `smol`) free-first (NVIDIA NIM and verified free tiers) before Ollama Cloud, OpenAI Codex and Anthropic.
        `work`: depth roles on Anthropic and GitHub Copilot, workforce roles (`task`, `smol`) NVIDIA-first before GitHub Copilot, Anthropic and emergency free tiers; OpenAI Codex and Ollama Cloud are disabled.
      '';
    };

    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ../pkgs/omp/package.nix { };
      description = "Unwrapped omp package (official prebuilt release binary).";
    };

    settings = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      defaultText = lib.literalExpression "profile-dependent model roles, fallback chains and disabled providers (see home.omp.profile), plus fixed UI and retry settings";
      default = {
        modelRoles = lib.mapAttrs (_role: spec: spec.primary) profile.roles;
        defaultThinkingLevel = "medium";
        symbolPreset = "nerd";
        composer.shape = "pi";
        theme = {
          dark = "titanium";
          light = "light";
        };
        advisor.enabled = false;
        disabledProviders = profile.disabledProviders;
        ask.timeout = 0;
        contextPromotion.enabled = false;
        mcp.allowedServers = [
          "nixos"
          "context7"
          "engram"
        ];
        plan = {
          autosave = true;
          autosaveDir = ".omp/plans";
        };
        prewalk = {
          enabled = true;
          from = "@default";
          into = "@task";
        };
        skills.manualSkills = [
          "caveman-compress"
          "caveman-discover"
          "caveman-evidence-review"
          "caveman-help"
          "caveman-learn"
          "caveman-manage"
          "caveman-optimize"
          "caveman-setup"
          "caveman-stats"
          "code-to-design"
          "design-md"
          "enhance-prompt"
          "extract-design-md"
          "extract-static-html"
          "frontend-design"
          "generate-design"
          "gentle-ai-bench"
          "gentle-ai-collab-perfect"
          "impeccable"
          "manage-design-system"
          "megacave"
          "ponytail-debt"
          "ponytail-gain"
          "ponytail-help"
          "rdd-advisory-transport"
          "rdd-defect-workflow"
          "react-components"
          "react-native"
          "react-vite-dashboard"
          "remotion"
          "shadcn-ui"
          "site-md"
          "socratic-tutor"
          "stitch-loop"
          "taste-design"
          "ultracave"
          "upload-to-stitch"
        ];
        retry = {
          enabled = true;
          maxRetries = 2;
          maxDelayMs = 5000;
          modelFallback = true;
          fallbackOn = "any";
          rateLimitWalksChain = true;
          fallbackRevertPolicy = "cooldown-expiry";
          waitForUsageReset = false;
          usageAwareFallback = true;
          usageReservePct = 10;
          usageReservePolicy = "confirm";
          fallbackChains = lib.mapAttrs (_role: spec: spec.fallbacks) profile.roles // profile.providerChains;
        };
      };
      description = ''
        Declarative omp settings, delivered as a read-only config overlay (PI_CONFIG_FILES).
        It outranks the mutable global config.yml, so keys set here are edited here; the mutable
        ${localConfig} outranks it for hot changes without a rebuild.
      '';
    };

    environment = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      example = {
        PI_NO_SYNC_OUTPUT = "1";
      };
      description = "Default environment for omp, overridable per invocation (for example terminal mitigations).";
    };

    secretEnvFiles = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = {
        OLLAMA_API_KEY = "opencode/ollama_api_key";
        OLLAMA_CLOUD_API_KEY = "opencode/ollama_api_key";
        NVIDIA_API_KEY = "opencode/nvidia_api_key";
        MISTRAL_API_KEY = "opencode/mistral_api_key";
        GEMINI_API_KEY = "opencode/gemini_api_key";
        OPENROUTER_API_KEY = "opencode/openrouter_api_key";
        CONTEXT7_API_KEY = "opencode/context7_api_key";
        STITCH_API_KEY = "opencode/stitch_api_key";
      };
      description = "Environment variable to sops secret name. The wrapper reads the file at launch; absent secrets are skipped.";
    };

    googleGateways = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = cfg.profile == "personal" && isLinux;
        description = "Enable Antigravity-Shield and agx Google Gemini 4 providers as primary omp routes with fallback to the existing chains.";
      };
      enableServices = lib.mkOption {
        type = lib.types.bool;
        default = isLinux;
        description = "Run Antigravity-Shield and agx gateway as systemd user services on Linux.";
      };
      shieldPort = lib.mkOption {
        type = lib.types.port;
        default = 8045;
        description = "Loopback port for Antigravity-Shield proxy gateway.";
      };
      agxPort = lib.mkOption {
        type = lib.types.port;
        default = 18080;
        description = "Loopback port for agx tri-protocol gateway.";
      };
      shieldPackage = lib.mkOption {
        type = lib.types.nullOr lib.types.package;
        default = if isLinux then pkgs.antigravity-shield else null;
        description = "Antigravity-Shield package (Linux only).";
      };
      agxPackage = lib.mkOption {
        type = lib.types.package;
        default = pkgs.agx;
        description = "agx package.";
      };
    };

    browserMcp = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Enable the pinned BrowserMCP server as an omp MCP.";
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
    home.packages = [
      wrapped
    ]
    ++ lib.optionals cfg.googleGateways.enable (
      [ cfg.googleGateways.agxPackage ]
      ++ lib.optionals (isLinux && cfg.googleGateways.shieldPackage != null) [
        cfg.googleGateways.shieldPackage
      ]
    );

    home.file.".omp/agent/models.yml" = lib.mkIf cfg.googleGateways.enable {
      source = googleModelsFile;
    };

    systemd.user.services =
      lib.mkIf (isLinux && cfg.googleGateways.enable && cfg.googleGateways.enableServices)
        {
          antigravity-shield = lib.mkIf (cfg.googleGateways.shieldPackage != null) {
            Unit = {
              Description = "Antigravity Shield local AI proxy gateway";
              After = [ "network-online.target" ];
            };
            Service = {
              Type = "simple";
              Environment = [
                "ABV_BIND_LOCAL_ONLY=1"
                "PORT=${toString cfg.googleGateways.shieldPort}"
              ];
              ExecStart = "${cfg.googleGateways.shieldPackage}/bin/antigravity-shield --headless";
              Restart = "on-failure";
              RestartSec = "5s";
            };
            Install = {
              WantedBy = [ "default.target" ];
            };
          };
          agx-gateway = {
            Unit = {
              Description = "agx Gemini Web Agent local tri-protocol gateway";
              After = [ "network-online.target" ];
            };
            Service = {
              Type = "simple";
              ExecStart = "${cfg.googleGateways.agxPackage}/bin/agx gateway start --host 127.0.0.1 --port ${toString cfg.googleGateways.agxPort}";
              Restart = "on-failure";
              RestartSec = "5s";
            };
            Install = {
              WantedBy = [ "default.target" ];
            };
          };
        };
    programs.git.ignores = [ ".omp/plans/" ];

    home.file.".omp/agent/AGENTS.md".text = lib.concatMapStringsSep "\n\n" builtins.readFile (
      config.home.ai-assets.ruleSources
      ++ config.home.ai-assets.agentsMdSources
      ++ [ ./rules/omp-delegation.md ]
    );
    home.file.".omp/agent/RULES.md".text = lib.concatMapStringsSep "\n\n" builtins.readFile [
      ./rules/authorization.md
      ./rules/code-comments.md
    ];
    home.file.".omp/agent/commands" = {
      source = ./omp/commands;
      recursive = true;
    };
    home.file.".omp/agent/mcp.json".text = builtins.toJSON {
      mcpServers =
        ompMcpServers
        // lib.optionalAttrs (cfg.browserMcp.enable && !(allMcps ? browsermcp)) {
          browsermcp = browserMcpServer;
        };
    };
    home.file.".omp/agent/extensions/rtk-rewrite.ts".source = ./omp/extensions/rtk-rewrite.ts;
    home.file.".omp/agent/extensions/herdr-omp-agent-state.ts" = lib.mkIf config.home.herdr.enable {
      source = "${config.home.herdr.ompIntegration}/herdr-omp-agent-state.ts";
    };
  };
}
