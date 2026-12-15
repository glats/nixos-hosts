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

  # Runtime check if home-link tunnel (sing-box) is active
  # Returns 0 if tunnel is up, 1 if down
  tunnelCheckScript = pkgs.writeShellScript "omp-tunnel-check" ''
    #!/usr/bin/env bash
    set -euo pipefail
    # Check if sing-box daemon is running via launchctl
    if launchctl print system/org.nixos.sing-box 2>/dev/null | grep -q 'state = running'; then
      # Additional check: verify the TUN interface is up
      if ifconfig 2>/dev/null | grep -q 'inet 172\.19\.0\.1 '; then
        exit 0
      fi
    fi
    exit 1
  '';

  launchOverlay = ''
        declarative_config="$HOME/.omp/declarative.yml"
        if [ ! -e "$declarative_config" ]; then
          declarative_config="${declarativeConfig}"
        fi
        local_config="$HOME/.omp/local.yml"
        if [ ! -e "$local_config" ]; then
          mkdir -p "$(dirname "$local_config")"
          echo "# Mutable hot overrides for omp; outranks the declarative overlay." > "$local_config"
        fi
        export PI_CONFIG_FILES="''${PI_CONFIG_FILES-$declarative_config:$local_config}"
        if [ -z "''${NODE_EXTRA_CA_CERTS-}" ] && [ -r "''${NIX_SSL_CERT_FILE-}" ]; then
          export NODE_EXTRA_CA_CERTS="$NIX_SSL_CERT_FILE"
        fi

        # Dynamic google-vertex models based on tunnel status
        # If tunnel (home-link/sing-box) is up, generate models.yml with google-vertex
        # If tunnel is down, generate models.yml WITHOUT google-vertex
        if ${tunnelCheckScript}; then
          echo "omp: home-link tunnel is UP - enabling google-vertex models" >&2
          cat > "$HOME/.omp/agent/models.yml" <<'YAML'
    providers:
      google-vertex:
        baseUrl: "https://$${GOOGLE_CLOUD_LOCATION:-global}-aiplatform.googleapis.com/v1beta1/projects/$${GOOGLE_CLOUD_PROJECT}/locations/$${GOOGLE_CLOUD_LOCATION:-global}/publishers/google/models"
        api: "google-vertex"
        auth: "gcp"
        models:
          - id: "gemini-4-neon"
            name: "Gemini 4 Neon (via Vertex AI)"
            reasoning: true
            input: ["text", "image"]
            cost: {input: 0, output: 0, cacheRead: 0, cacheWrite: 0}
            contextWindow: 1048576
            maxTokens: 65536
          - id: "gemini-4-hydrogen"
            name: "Gemini 4 Hydrogen (via Vertex AI)"
            reasoning: true
            input: ["text", "image"]
            cost: {input: 0, output: 0, cacheRead: 0, cacheWrite: 0}
            contextWindow: 1048576
            maxTokens: 65536
          - id: "gemini-4-carbon"
            name: "Gemini 4 Carbon (via Vertex AI)"
            reasoning: true
            input: ["text", "image"]
            cost: {input: 0, output: 0, cacheRead: 0, cacheWrite: 0}
            contextWindow: 1048576
            maxTokens: 65536
    YAML
        else
          echo "omp: home-link tunnel is DOWN - google-vertex models disabled" >&2
          # Create empty models.yml (or just don't create it - omp will use declarative)
          cat > "$HOME/.omp/agent/models.yml" <<'YAML'
    providers: {}
    YAML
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
      "openai-codex/gpt-6.3-astra:high"
      "openai-codex/gpt-6.2-sol:medium"
      "ollama-cloud/deepseek-v4-pro:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "mistral/mistral-large-4:medium"
      "nvidia/stepfun-ai/step-5-preview:medium"
      "google/gemini-3-flash-preview:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    advisor = chain "anthropic/claude-sonnet-5-5:medium" [
      "openai-codex/gpt-6.2-sol:medium"
      "ollama-cloud/deepseek-v4-pro:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "mistral/mistral-large-4:medium"
      "nvidia/stepfun-ai/step-5-preview:medium"
      "google/gemini-3-flash-preview:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    default = chain "openai-codex/gpt-6.2-sol:medium" [
      "anthropic/claude-sonnet-5-5:medium"
      "ollama-cloud/deepseek-v4-pro:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "mistral/mistral-large-4:medium"
      "mistral/devstral-medium-latest:medium"
      "nvidia/stepfun-ai/step-5-preview:medium"
      "google/gemini-3-flash-preview:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    task = chain "nvidia/mistralai/mistral-large-4-1t-a52b:medium" [
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "nvidia/stepfun-ai/step-5-preview:medium"
      "ollama-cloud/deepseek-v4.1-flash:medium"
      "openai-codex/gpt-6.2-sol:medium"
      "anthropic/claude-sonnet-5-5:medium"
      "nvidia/minimaxai/minimax-m3.1-flash:medium"
      "mistral/devstral-medium-latest:medium"
      "google/gemini-3-flash-preview:medium"
      "google/gemini-3.1-flash-lite:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    smol = chain "nvidia/minimaxai/minimax-m3.1-flash:medium" [
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "google/gemini-3.1-flash-lite:medium"
      "mistral/labs-devstral-small-2512:medium"
      "openrouter/openrouter/free:medium"
      "ollama-cloud/deepseek-v4.1-flash:medium"
      "openai-codex/gpt-6-luna:medium"
      "anthropic/claude-haiku-5-5:medium"
      "opencode-zen/mimo-v2.6-flash-free:medium"
    ];
  };
  basePersonalProviderChains = {
    "ollama-cloud/*" = [
      "openai-codex/gpt-6.2-sol:medium"
      "anthropic/claude-sonnet-5-5:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "mistral/devstral-medium-latest:medium"
      "nvidia/stepfun-ai/step-5-preview:medium"
      "google/gemini-3-flash-preview:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    "anthropic/claude-opus-5-5" = [
      "openai-codex/gpt-6.3-astra:high"
      "openai-codex/gpt-6.2-sol:medium"
      "ollama-cloud/deepseek-v4-pro:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "mistral/mistral-large-4:medium"
      "nvidia/stepfun-ai/step-5-preview:medium"
      "google/gemini-3-flash-preview:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    "anthropic/*" = [
      "openai-codex/gpt-6.2-sol:medium"
      "ollama-cloud/deepseek-v4-pro:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "mistral/mistral-large-4:medium"
      "nvidia/stepfun-ai/step-5-preview:medium"
      "google/gemini-3-flash-preview:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    "openai-codex/*" = [
      "anthropic/claude-sonnet-5-5:medium"
      "ollama-cloud/deepseek-v4-pro:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "mistral/devstral-medium-latest:medium"
      "nvidia/stepfun-ai/step-5-preview:medium"
      "google/gemini-3-flash-preview:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    "nvidia/mistralai/mistral-large-4-1t-a52b" = [
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "nvidia/stepfun-ai/step-5-preview:medium"
      "ollama-cloud/deepseek-v4.1-flash:medium"
      "openai-codex/gpt-6.2-sol:medium"
      "anthropic/claude-sonnet-5-5:medium"
      "mistral/devstral-medium-latest:medium"
      "google/gemini-3-flash-preview:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    "nvidia/minimaxai/minimax-m3.1-flash" = [
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "google/gemini-3.1-flash-lite:medium"
      "mistral/labs-devstral-small-2512:medium"
      "openrouter/openrouter/free:medium"
      "ollama-cloud/deepseek-v4.1-flash:medium"
      "openai-codex/gpt-6-luna:medium"
      "anthropic/claude-haiku-5-5:medium"
      "opencode-zen/mimo-v2.6-flash-free:medium"
    ];
    "nvidia/*" = [
      "ollama-cloud/deepseek-v4.1-flash:medium"
      "openai-codex/gpt-6.2-sol:medium"
      "anthropic/claude-sonnet-5-5:medium"
      "mistral/devstral-medium-latest:medium"
      "google/gemini-3-flash-preview:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    "mistral/*" = [
      "google/gemini-3-flash-preview:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "openrouter/openrouter/free:medium"
      "ollama-cloud/deepseek-v4-pro:medium"
      "openai-codex/gpt-6.2-sol:medium"
      "anthropic/claude-sonnet-5-5:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    "google/*" = [
      "mistral/devstral-medium-latest:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "openrouter/openrouter/free:medium"
      "ollama-cloud/deepseek-v4-pro:medium"
      "openai-codex/gpt-6.2-sol:medium"
      "anthropic/claude-sonnet-5-5:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    "openrouter/*" = [
      "mistral/devstral-medium-latest:medium"
      "google/gemini-3-flash-preview:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "ollama-cloud/deepseek-v4-pro:medium"
      "openai-codex/gpt-6.2-sol:medium"
      "anthropic/claude-sonnet-5-5:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    "opencode-zen/*" = [
      "openrouter/openrouter/free:medium"
      "mistral/devstral-medium-latest:medium"
      "google/gemini-3-flash-preview:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "ollama-cloud/deepseek-v4-pro:medium"
      "openai-codex/gpt-6.2-sol:medium"
      "anthropic/claude-sonnet-5-5:medium"
    ];
  };

  personalRoles =
    if cfg.googleGateways.enable then
      {
        plan = chain "agx/gemini-4-neon-xhigh" (
          [
            "agx/gemini-4-neon:high"
            basePersonalRoles.plan.primary
          ]
          ++ basePersonalRoles.plan.fallbacks
        );
        advisor = chain "agx/gemini-4-neon:medium" (
          [
            basePersonalRoles.advisor.primary
          ]
          ++ basePersonalRoles.advisor.fallbacks
        );
        default = basePersonalRoles.default;
        task = chain basePersonalRoles.task.primary (
          [
            "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
            "nvidia/stepfun-ai/step-5-preview:medium"
            "antigravity-shield/gemini-3-flash:medium"
          ]
          ++ builtins.tail (builtins.tail basePersonalRoles.task.fallbacks)
        );
        smol = chain basePersonalRoles.smol.primary (
          [
            "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
            "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
            "antigravity-shield/gemini-3-flash:low"
          ]
          ++ builtins.tail (builtins.tail basePersonalRoles.smol.fallbacks)
        );
      }
    else
      basePersonalRoles;

  googleProviderChains = {
    "antigravity-shield/*" = [
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "nvidia/stepfun-ai/step-5-preview:medium"
      "ollama-cloud/deepseek-v4.1-flash:medium"
      "openai-codex/gpt-6.2-sol:medium"
      "anthropic/claude-sonnet-5-5:medium"
      "mistral/devstral-medium-latest:medium"
      "google/gemini-3-flash-preview:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    "agx/gemini-4-neon-xhigh" = [
      "agx/gemini-4-neon:high"
      "anthropic/claude-opus-5-5:high"
      "openai-codex/gpt-6.3-astra:high"
      "openai-codex/gpt-6.2-sol:medium"
      "anthropic/claude-sonnet-5-5:medium"
      "ollama-cloud/deepseek-v4-pro:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "mistral/mistral-large-4:medium"
      "google/gemini-3-flash-preview:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    "agx/*" = [
      "anthropic/claude-sonnet-5-5:medium"
      "openai-codex/gpt-6.2-sol:medium"
      "ollama-cloud/deepseek-v4-pro:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "mistral/mistral-large-4:medium"
      "google/gemini-3-flash-preview:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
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

  mkGoogleModel = id: name: {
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
          (mkGoogleModel "gemini-3-flash" "Gemini 3 Flash")
        ];
      };
      agx = {
        baseUrl = "http://127.0.0.1:${toString cfg.googleGateways.agxPort}/v1";
        api = "openai-completions";
        apiKey = "!${agxApiKeyScript}";
        auth = "apiKey";
        compat = gatewayCompat;
        models = [
          (mkGoogleModel "gemini-4-neon-xhigh" "Gemini 4 Neon XHigh")
          (mkGoogleModel "gemini-4-neon" "Gemini 4 Neon")
          (mkGoogleModel "gemini-4-hydrogen" "Gemini 4 Hydrogen")
        ];
      };
    };
  };

  workRoles = {
    plan = chain "anthropic/claude-opus-5-5:high" [
      "github-copilot/claude-sonnet-5.5:high"
      "github-copilot/gpt-6.2-sol:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "mistral/mistral-large-4:medium"
      "nvidia/stepfun-ai/step-5-preview:medium"
      "google/gemini-3-flash-preview:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    advisor = chain "github-copilot/gpt-6.2-sol:medium" [
      "anthropic/claude-sonnet-5-5:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "mistral/mistral-large-4:medium"
      "nvidia/stepfun-ai/step-5-preview:medium"
      "google/gemini-3-flash-preview:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    default = chain "anthropic/claude-sonnet-5-5:medium" [
      "github-copilot/claude-sonnet-5.5:medium"
      "github-copilot/gpt-6.2-sol:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "mistral/mistral-large-4:medium"
      "mistral/devstral-medium-latest:medium"
      "nvidia/stepfun-ai/step-5-preview:medium"
      "google/gemini-3-flash-preview:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    task = chain "nvidia/mistralai/mistral-large-4-1t-a52b:medium" [
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "nvidia/stepfun-ai/step-5-preview:medium"
      "github-copilot/claude-sonnet-5.5:medium"
      "github-copilot/gpt-6.2-sol:medium"
      "anthropic/claude-sonnet-5-5:medium"
      "nvidia/minimaxai/minimax-m3.1-flash:medium"
      "mistral/devstral-medium-latest:medium"
      "google/gemini-3-flash-preview:medium"
      "google/gemini-3.1-flash-lite:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    smol = chain "nvidia/minimaxai/minimax-m3.1-flash:medium" [
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "github-copilot/claude-haiku-5.5:medium"
      "anthropic/claude-haiku-5-5:medium"
      "google/gemini-3.1-flash-lite:medium"
      "mistral/labs-devstral-small-2512:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/mimo-v2.6-flash-free:medium"
    ];
  };
  workProviderChains = {
    "anthropic/claude-opus-5-5" = [
      "github-copilot/claude-sonnet-5.5:high"
      "github-copilot/gpt-6.2-sol:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "mistral/mistral-large-4:medium"
      "nvidia/stepfun-ai/step-5-preview:medium"
      "google/gemini-3-flash-preview:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    "anthropic/*" = [
      "github-copilot/claude-sonnet-5.5:medium"
      "github-copilot/gpt-6.2-sol:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "mistral/mistral-large-4:medium"
      "nvidia/stepfun-ai/step-5-preview:medium"
      "google/gemini-3-flash-preview:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    "github-copilot/*" = [
      "anthropic/claude-sonnet-5-5:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "mistral/devstral-medium-latest:medium"
      "nvidia/stepfun-ai/step-5-preview:medium"
      "google/gemini-3-flash-preview:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    "nvidia/mistralai/mistral-large-4-1t-a52b" = [
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "nvidia/stepfun-ai/step-5-preview:medium"
      "github-copilot/claude-sonnet-5.5:medium"
      "github-copilot/gpt-6.2-sol:medium"
      "anthropic/claude-sonnet-5-5:medium"
      "mistral/devstral-medium-latest:medium"
      "google/gemini-3-flash-preview:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    "nvidia/minimaxai/minimax-m3.1-flash" = [
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "github-copilot/claude-haiku-5.5:medium"
      "anthropic/claude-haiku-5-5:medium"
      "google/gemini-3.1-flash-lite:medium"
      "mistral/labs-devstral-small-2512:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/mimo-v2.6-flash-free:medium"
    ];
    "nvidia/*" = [
      "github-copilot/claude-sonnet-5.5:medium"
      "github-copilot/gpt-6.2-sol:medium"
      "anthropic/claude-sonnet-5-5:medium"
      "mistral/devstral-medium-latest:medium"
      "google/gemini-3-flash-preview:medium"
      "openrouter/openrouter/free:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    "mistral/*" = [
      "google/gemini-3-flash-preview:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "openrouter/openrouter/free:medium"
      "github-copilot/gpt-6.2-sol:medium"
      "anthropic/claude-sonnet-5-5:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    "google/*" = [
      "mistral/devstral-medium-latest:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "openrouter/openrouter/free:medium"
      "github-copilot/gpt-6.2-sol:medium"
      "anthropic/claude-sonnet-5-5:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    "openrouter/*" = [
      "mistral/devstral-medium-latest:medium"
      "google/gemini-3-flash-preview:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "github-copilot/gpt-6.2-sol:medium"
      "anthropic/claude-sonnet-5-5:medium"
      "opencode-zen/deepseek-v4.1-flash-free:medium"
    ];
    "opencode-zen/*" = [
      "openrouter/openrouter/free:medium"
      "mistral/devstral-medium-latest:medium"
      "google/gemini-3-flash-preview:medium"
      "nvidia/mistralai/mistral-large-4-1t-a52b:medium"
      "nvidia/nvidia/nemotron-3-ultra-550b-a55b:medium"
      "github-copilot/gpt-6.2-sol:medium"
      "anthropic/claude-sonnet-5-5:medium"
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
        plan = {
          autosave = true;
          autosaveDir = ".omp/plans";
        };
        prewalk = {
          enabled = true;
          from = "@default";
          into = "@task";
        };
        task.maxEffort = "medium";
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
        description = "Enable agx (Gemini 4 for plan/advisor) and Antigravity-Shield (Gemini 3 Flash for task/smol) as primary omp routes with fallback to the existing chains.";
      };
      enableServices = lib.mkOption {
        type = lib.types.bool;
        default = isLinux;
        description = "Run Antigravity-Shield and agx gateway as systemd user services on Linux.";
      };
      agxBrowser = lib.mkOption {
        type = lib.types.str;
        default = "brave";
        description = "Browser profile source persisted in agx config.json for cookie authentication.";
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

    home.activation.configureOmpGoogleGateways = lib.mkIf cfg.googleGateways.enable (
      config.lib.dag.entryAfter [ "writeBoundary" ] ''
        run ${pkgs.python3}/bin/python3 - ${
          lib.escapeShellArg (
            builtins.toJSON {
              agx = {
                auth = {
                  browser = cfg.googleGateways.agxBrowser;
                  auto_refresh = true;
                };
                gateway = {
                  host = "127.0.0.1";
                  port = cfg.googleGateways.agxPort;
                };
              };
              manageShield = isLinux && cfg.googleGateways.shieldPackage != null;
              shield = {
                language = "en";
                auto_launch = false;
                overlay_notifications_enabled = false;
                v6_migrated = true;
                proxy = {
                  enabled = true;
                  auto_start = true;
                  allow_lan_access = false;
                  auth_mode = "all_except_health";
                  port = cfg.googleGateways.shieldPort;
                };
              };
            }
          )
        } <<'PY'
        import copy
        import json
        import os
        from pathlib import Path
        import stat
        import sys
        import tempfile

        spec = json.loads(sys.argv[1])

        def ensure_no_symlink(paths):
            for candidate in paths:
                if candidate.is_symlink():
                    raise SystemExit(f"Refusing to manage gateway config through a symbolic link: {candidate}")

        def deep_merge(base, overrides):
            merged = copy.deepcopy(base)
            for key, value in overrides.items():
                if isinstance(value, dict):
                    existing = merged.get(key)
                    if existing is None:
                        existing = {}
                    if not isinstance(existing, dict):
                        raise SystemExit(f"Expected JSON object at key '{key}'.")
                    merged[key] = deep_merge(existing, value)
                else:
                    merged[key] = value
            return merged

        def atomic_write(path, content):
            with tempfile.NamedTemporaryFile(dir=path.parent, prefix=f".{path.name}-", delete=False) as pending:
                replacement = Path(pending.name)
                try:
                    pending.write(content.encode("utf-8"))
                    pending.flush()
                    os.fsync(pending.fileno())
                    pending.close()
                    os.chmod(replacement, 0o600)
                    os.replace(replacement, path)
                finally:
                    replacement.unlink(missing_ok=True)

        def sync_json(path, overrides, create_if_missing):
            ensure_no_symlink((path, path.parent, path.parent.parent))
            try:
                st = path.lstat()
            except FileNotFoundError:
                if not create_if_missing:
                    return
                path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
                original_text = None
                current = {}
            else:
                if not stat.S_ISREG(st.st_mode):
                    raise SystemExit(f"Gateway config must be a regular file: {path}")
                original_text = path.read_text(encoding="utf-8")
                current = json.loads(original_text) if original_text.strip() else {}
                if not isinstance(current, dict):
                    raise SystemExit(f"Gateway config must be a JSON object: {path}")
            updated = deep_merge(current, overrides)
            if original_text is not None and updated == current:
                return
            atomic_write(path, json.dumps(updated, indent=2, ensure_ascii=False) + "\n")

        agx_home = os.environ.get("AGX_HOME")
        if agx_home:
            agx_dir = Path(agx_home)
        else:
            xdg_config = os.environ.get("XDG_CONFIG_HOME")
            agx_dir = (Path(xdg_config) if xdg_config else Path.home() / ".config") / "agx"
        sync_json(agx_dir / "config.json", spec["agx"], create_if_missing=True)

        if spec["manageShield"]:
            shield_dir_env = os.environ.get("ANTIGRAVITY_SHIELD_DATA_DIR")
            shield_dir = Path(shield_dir_env) if shield_dir_env else Path.home() / ".antigravity_shield"
            sync_json(shield_dir / "gui_config.json", spec["shield"], create_if_missing=False)
        PY
      ''
    );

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

    home.file.".omp/declarative.yml".source = declarativeConfig;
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
