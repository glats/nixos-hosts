{
  self,
}:
let
  lib = self.inputs.nixpkgs.lib;
  base = self.homeConfigurations.macm5;
  empty = base.extendModules {
    modules = [
      {
        home.opencode.extraSkillSources = [ ];
        home.opencode.extraAgentsMdSources = [ ];
        home.opencode.extraPermissionRules = [ ];
      }
    ];
  };
  withExtraSkill = base.extendModules {
    modules = [
      {
        home.opencode.extraSkillSources = [ ./fixture/skills ];
      }
    ];
  };
  withExtraAgents = base.extendModules {
    modules = [
      {
        home.opencode.extraAgentsMdSources = [ ./fixture/extra-agents.md ];
      }
    ];
  };
  withExtraPermission = base.extendModules {
    modules = [
      {
        home.opencode.extraPermissionRules = [
          {
            action = "custom.marker";
            resource = "*";
            effect = "ask";
          }
        ];
      }
    ];
  };
  permissions =
    hm:
    import ../../shared/opencode/v2-permissions.nix {
      inherit lib;
      cfg = hm.config.home.opencode;
      disabledTools = hm.config.home.opencode.disabledTools;
    };
  configHash =
    hm:
    builtins.hashString "sha256" (
      builtins.readFile hm.config.home.file.".config/opencode/opencode.json".source
    );
  assetsScriptHash =
    hm: builtins.hashString "sha256" hm.config.home.activation.setupOpencodePluginRuntime.data;
  basePermissions = permissions base;
  extraPermissions = permissions withExtraPermission;
  extraRule = {
    action = "custom.marker";
    resource = "*";
    effect = "ask";
  };
  runtimeConfig = builtins.readFile ../../shared/opencode/runtime-config.nix;
  sharedOutputsUnchanged =
    hm:
    base.config.home.activation.deployClaudeCodeAssets.data
    == hm.config.home.activation.deployClaudeCodeAssets.data
    && base.config.home.file.".gemini/AGENTS.md".text == hm.config.home.file.".gemini/AGENTS.md".text;
in
{
  defaults = {
    inherit (base.config.home.opencode)
      extraSkillSources
      extraAgentsMdSources
      extraPermissionRules
      ;
    emptyConfigUnchanged = configHash base == configHash empty;
  };
  additions = {
    extraSkillSourceReachedOpenCode =
      withExtraSkill.config.home.opencode.extraSkillSources == [ ./fixture/skills ]
      && withExtraSkill.config.home.opencode.extraAgentsMdSources == [ ]
      && withExtraSkill.config.home.opencode.extraPermissionRules == [ ]
      && assetsScriptHash base != assetsScriptHash withExtraSkill
      && sharedOutputsUnchanged withExtraSkill;
    extraAgentsSourceReachedOpenCode =
      withExtraAgents.config.home.opencode.extraAgentsMdSources == [ ./fixture/extra-agents.md ]
      && withExtraAgents.config.home.opencode.extraSkillSources == [ ]
      && withExtraAgents.config.home.opencode.extraPermissionRules == [ ]
      && assetsScriptHash base != assetsScriptHash withExtraAgents
      && sharedOutputsUnchanged withExtraAgents;
    extraPermissionAppended =
      withExtraPermission.config.home.opencode.extraPermissionRules == [ extraRule ]
      && withExtraPermission.config.home.opencode.extraSkillSources == [ ]
      && withExtraPermission.config.home.opencode.extraAgentsMdSources == [ ]
      && lib.last extraPermissions.global == extraRule
      &&
        lib.take (builtins.length basePermissions.global) extraPermissions.global == basePermissions.global
      && configHash base != configHash withExtraPermission
      && sharedOutputsUnchanged withExtraPermission;
    openfangSkillSourcesRemainIsolated = lib.hasInfix "openfangAssets = assetTrees.tree \"openfang-owned-skills\" skillEntries;" runtimeConfig;
    skillSourcesReachOpenCodeOnly = lib.hasInfix "}) cfg.extraSkillSources;" runtimeConfig;
    agentsSourcesReachOpenCodeOnly = lib.hasInfix "++ cfg.extraAgentsMdSources" runtimeConfig;
  };
}
