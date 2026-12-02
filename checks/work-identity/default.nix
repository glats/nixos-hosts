{
  pkgs,
  inputs,
  self,
}:

let
  repo = self.outPath;
  hm = import (inputs.home-manager.outPath + "/modules");
  sopsHm = import (inputs.sops-nix.outPath + "/modules/home-manager/sops.nix");

  evalWork =
    platform: enabled:
    let
      cfg =
        (hm {
          inherit pkgs;
          extraSpecialArgs = {
            githubUser = null;
          };
          configuration = { ... }: {
            imports = [
              sopsHm
              (import (repo + "/shared/sops.nix"))
              (import (repo + "/shared/gpg.nix"))
              (import (repo + "/shared/ai-mcps.nix"))
              (import (repo + "/shared/github-mcp-wrapper.nix"))
              (import (repo + "/${platform}/home/git.nix"))
            ];
            home.username = "tester";
            home.homeDirectory = "/tmp/tester";
            home.stateVersion = "24.05";
            home.enableNixpkgsReleaseCheck = false;
            home.workProfile.enable = enabled;
          };
        }).config;
    in
    {
      secretNames = builtins.attrNames cfg.sops.secrets;
      templateNames = builtins.attrNames cfg.sops.templates;
      unlockTemplate = cfg.sops.templates."gpg-unlock-keys".content;
      gpgImport = cfg.home.activation.importGpgKeys.data;
      mcpNames = builtins.attrNames cfg.home.ai-assets.mcps;
      pkgNames = map (p: p.name) cfg.home.packages;
      gitConditions = map (i: i.condition or null) cfg.programs.git.includes;
      gitPaths = map (i: i.path or null) cfg.programs.git.includes;
      gitActivation = cfg.home.activation.writeGitIdentity.data;
    };

  workOptInPayload = pkgs.writeText "work-opt-in-payload.json" (
    builtins.unsafeDiscardStringContext (
      builtins.toJSON {
        off = evalWork "linux" false;
        on = evalWork "linux" true;
        darwinOff = evalWork "darwin" false;
      }
    )
  );
in
pkgs.runCommand "work-identity-check"
  {
    nativeBuildInputs = [
      pkgs.nix
      pkgs.python3
      pkgs.git
    ];
  }
  ''
    export HOME="$TMPDIR/home"
    export XDG_CACHE_HOME="$TMPDIR/cache"
    export NIX_STATE_DIR="$TMPDIR/state"
    export NIX_CONFIG="experimental-features = nix-command flakes"
    export WORK_OPT_IN_PAYLOAD="${workOptInPayload}"
    mkdir -p "$HOME" "$XDG_CACHE_HOME" "$NIX_STATE_DIR"

    cp -r ${repo} repo
    python3 repo/checks/work-identity/test.py

    touch $out
  ''
