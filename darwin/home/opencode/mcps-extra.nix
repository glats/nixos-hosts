{
  config,
  ...
}:

let
  extraMcps = {
    atlassian = {
      type = "remote";
      url = "https://mcp.atlassian.com/v2/mcp";
      enabled = true;
    };

    drawio = {
      type = "remote";
      url = "https://mcp.draw.io/mcp";
      enabled = true;
    };

    playwright = {
      type = "local";
      command = [
        "npx"
        "-y"
        "@playwright/mcp@latest"
      ];
      enabled = true;
    };

    gcloud = {
      type = "local";
      command = [
        "npx"
        "-y"
        "@google-cloud/gcloud-mcp"
      ];
      enabled = true;
    };

    chrome-devtools = {
      type = "local";
      command = [
        "npx"
        "-y"
        "chrome-devtools-mcp@latest"
        "--autoConnect"
        "--userDataDir=${config.home.homeDirectory}/Library/Application Support/Microsoft Edge"
      ];
      enabled = true;
    };

    teams = {
      type = "remote";
      url = "http://127.0.0.1:${toString config.home.rustyTeams.mcp.port}/mcp";
      enabled = true;
      oauth = false;
      headers.Authorization = "Bearer {env:RUSTY_TEAMS_MCP_TOKEN}";
    };

    mcp-xlsx = {
      type = "local";
      command = [
        "npx"
        "-y"
        "mcp-xlsx"
      ];
      enabled = true;
    };

  };
in
{
  home.ai-assets.extraMcps = extraMcps;
}
