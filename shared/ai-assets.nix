{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:

with lib;

let
  assetTrees = import ./ai-assets-tree.nix { inherit lib pkgs; };
  sharedSkills = assetTrees.tree "agents-owned-skills" (
    map (source: {
      target = "skills";
      inherit source;
    }) config.home.ai-assets.skillSources
  );
in
{
  imports = [
    ./ai-mcps.nix
    ./ai-tools.nix
  ];

  options.home.ai-assets = {
    enable = mkEnableOption "Gentle AI ecosystem assets";

    skillSources = mkOption {
      type = types.listOf types.path;
      default = [
        "${pkgs.gentle-ai-assets}/share/gentle-ai/skills"
        "${pkgs.caveman-assets}/share/caveman/skills"
        "${pkgs.socratic-tutor-assets}/share/socratic-tutor/skills"
        "${pkgs.ponytail-assets}/share/ponytail/skills"
        "${pkgs.frontend-design-assets}/share/frontend-design/skills"
        "${pkgs.impeccable-assets}/share/impeccable/skills"
        "${pkgs.stitch-skills-assets}/share/stitch-skills/skills"
        "${pkgs.local-ai-assets}/share/local-ai/skills"
      ];
      description = "Ordered skill source directories (later wins on conflict).";
    };

    ruleSources = mkOption {
      type = types.listOf types.path;
      default = [
        ./rules/authorization.md
        ./rules/explore-mcp.md
        ./rules/output-format.md
        ./rules/code-comments.md
        ./rules/guided-delivery.md
      ];
      description = "User rules included in every harness's global prompt (OpenCode, Claude Code, Codex).";
    };

    agentsMdSources = mkOption {
      type = types.listOf types.path;
      default = [ ];
      description = "Extra global AGENTS.md/CLAUDE.md fragments appended after the managed prompt. Keep project facts in the project's own AGENTS.md.";
    };

    engramConfig = mkOption {
      type = types.attrsOf types.anything;
      default = { };
      description = "Engram configuration shared across Gentle AI tools.";
    };
  };

  config = mkIf config.home.ai-assets.enable {
    home.ai-tools.enable = true;
    home.sessionVariables.ARCHIFY_UPDATE_CHECK_DISABLED = "1";
    home.activation.deploySharedAgentSkills = config.lib.dag.entryAfter [ "linkGeneration" ] ''
      ${pkgs.nixos-scripts}/bin/ai-assets-reconcile "${config.home.homeDirectory}/.agents" ${sharedSkills} ${assetTrees.none} ${inputs.gentle-ai-src.rev}
    '';
  };
}
