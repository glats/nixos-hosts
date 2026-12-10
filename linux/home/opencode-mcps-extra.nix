{ lib, pkgs, ... }:

{
  home.ai-assets.extraMcps.supermercados = {
    type = "local";
    command = [ (lib.getExe pkgs.mcp-supermercados-cl) ];
    enabled = true;
  };

  home.ai-assets.extraMcps.playwright = {
    type = "local";
    command = [
      (lib.getExe pkgs.playwright-mcp)
      "--headless"
      "--isolated"
    ];
    enabled = true;
  };
}
