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
        "nix"
        "run"
        "github:utensils/mcp-nixos/v3.1.1"
        "--"
      ];
      enabled = false;
    };

    gopls = {
      type = "local";
      command = [
        "gopls"
        "mcp"
      ];
      enabled = false;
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
  options.home.ai-assets.stitchMcp.enable = mkEnableOption ''
    Google Stitch remote MCP server (https://stitch.googleapis.com/mcp).
    Requires opencode/stitch_api_key in secrets/user/opencode.yaml before enabling.
  '';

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
      (if config.home.workProfile.enable then defaultMcps else removeAttrs defaultMcps [ "github-work" ])
      // optionalAttrs config.home.ai-assets.stitchMcp.enable {
        stitch = {
          type = "remote";
          url = "https://stitch.googleapis.com/mcp";
          enabled = true;
          oauth = false;
          headers = {
            "X-Goog-Api-Key" = "{env:STITCH_API_KEY}";
          };
        };
      };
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

  config = mkIf config.home.ai-assets.stitchMcp.enable {
    sops.secrets."opencode/stitch_api_key" = {
      sopsFile = ../secrets/user/opencode.yaml;
      mode = "0400";
    };
  };
}
