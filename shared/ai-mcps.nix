{
  config,
  lib,
  ...
}:

with lib;

let
  defaultMcps = {
    "github-personal" = {
      type = "local";
      command = [
        "github-mcp-server-personal"
        "stdio"
      ];
      enabled = true;
    };

    "github-work" = {
      type = "local";
      command = [
        "github-mcp-server-work"
        "stdio"
      ];
      enabled = true;
    };

    nixos = {
      type = "local";
      command = [
        "docker"
        "run"
        "--rm"
        "-i"
        "ghcr.io/utensils/mcp-nixos"
      ];
      enabled = true;
    };

    context7 = {
      type = "remote";
      url = "https://mcp.context7.com/mcp";
      enabled = true;
      oauth = false;
      headers = {
        "CONTEXT7_API_KEY" = "{env:CONTEXT7_API_KEY}";
      };
    };

    engram = {
      type = "local";
      command = [
        "engram"
        "mcp"
        "--tools=agent"
      ];
      enabled = true;
    };

    exa = {
      type = "remote";
      url = "https://mcp.exa.ai/mcp";
      enabled = true;
    };
  };
in
{
  options.home.ai-assets.extraMcps = mkOption {
    type = types.attrsOf (types.submodule { freeformType = types.attrs; });
    default = { };
    description = "Extra MCP servers merged with home.ai-assets.mcps.";
  };

  options.home.ai-assets.mcps = mkOption {
    type = types.attrsOf (
      types.submodule {
        freeformType = types.attrs;
      }
    );
    default =
      if config.home.workProfile.enable then defaultMcps else removeAttrs defaultMcps [ "github-work" ];
    description = ''
      MCP (Model Context Protocol) server configurations.
      Each MCP entry defines a server that provides tools to agents.

      Supported types:
      - local: Runs locally with a command array
      - remote: Connects to a remote URL

      Example:
      {
        my-mcp = {
          type = "local";
          command = [ "my-server" "arg1" "arg2" ];
          enabled = true;
        };
      }
    '';
  };
}
