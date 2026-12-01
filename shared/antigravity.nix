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
in
{
  imports = [ ./ai-assets.nix ];

  options.home.antigravity.enable = lib.mkEnableOption "Antigravity CLI with shared rules, skills and MCP servers";

  config = lib.mkIf cfg.enable {
    home.ai-assets.enable = true;
    home.packages = [ (if config.home.herdr.enable then agyWithHerdr else agy) ];

    home.file.".gemini/AGENTS.md".text = lib.concatMapStringsSep "\n\n" builtins.readFile (
      config.home.ai-assets.ruleSources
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
      mcpServers = antigravityMcpServers;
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
  };
}
