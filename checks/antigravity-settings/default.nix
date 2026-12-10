{ pkgs, self }:
let
  rogCfg = self.homeConfigurations.rog.config;
  macCfg = self.homeConfigurations.macm5.config;

  activationSnippet = pkgs.writeText "antigravity-activation.sh" ''
    set -euo pipefail
    run() { "$@"; }
    ${rogCfg.home.activation.configureAntigravitySettings.data}
  '';

  manifest = pkgs.writeText "antigravity-check-manifest.json" (
    builtins.toJSON {
      activationScript = "${activationSnippet}";
      agentsMd = "${rogCfg.home.file.".gemini/AGENTS.md".source}";
      modelRoutingRule = "${rogCfg.home.file.".gemini/config/rules/antigravity-model-routing.md".source}";
      agents = {
        gentle-explore = "${rogCfg.home.file.".gemini/config/agents/gentle-explore/agent.md".source}";
        gentle-worker = "${rogCfg.home.file.".gemini/config/agents/gentle-worker/agent.md".source}";
        gentle-verify = "${rogCfg.home.file.".gemini/config/agents/gentle-verify/agent.md".source}";
      };
      rogAliases = rogCfg.programs.zsh.shellAliases;
      macAliases = macCfg.programs.zsh.shellAliases;
      macAntigravity = {
        inherit (macCfg.home.antigravity) model orchestrator useG1Credits;
        allowPermissions = macCfg.home.antigravity.permissions.allow;
        agentNames = builtins.attrNames macCfg.home.antigravity.agents;
      };
    }
  );
in
pkgs.runCommand "antigravity-settings-check"
  {
    nativeBuildInputs = [
      pkgs.bash
      pkgs.python3
    ];
  }
  ''
    python3 ${./test.py} ${manifest}
    touch $out
  ''
