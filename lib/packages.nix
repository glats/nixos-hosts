{
  inputs,
  pkgsFor,
  ...
}:
let
  linuxPkgs = pkgsFor "x86_64-linux";
  aarch64DarwinPkgs = pkgsFor "aarch64-darwin";

  commonPackages =
    pkgs:
    let
      llmAgents = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system};
      self = rec {
        nixos-scripts = pkgs.callPackage ../pkgs/nixos-scripts { };
        gentle-ai = pkgs.callPackage ../pkgs/gentle-ai {
          inherit (inputs) gentle-ai-src;
        };
        engram = pkgs.callPackage ../pkgs/engram {
          inherit (inputs) engram-src;
        };
        gentle-ai-assets = pkgs.callPackage ../pkgs/gentle-ai-assets/default.nix {
          inherit (inputs) gentle-ai-src;
          inherit (self) gentle-ai;
        };
        caveman-assets = pkgs.callPackage ../pkgs/caveman-assets/default.nix {
          inherit (inputs) caveman-src;
        };
        socratic-tutor-assets = pkgs.callPackage ../pkgs/socratic-tutor-assets/default.nix {
          inherit (inputs) socratic-tutor-src;
        };
        ponytail-assets = pkgs.callPackage ../pkgs/ponytail-assets/default.nix {
          inherit (inputs) ponytail-src;
        };
        frontend-design-assets = pkgs.callPackage ../pkgs/frontend-design-assets {
          inherit (inputs) anthropic-skills-src;
        };
        impeccable-assets = pkgs.callPackage ../pkgs/impeccable-assets {
          inherit (inputs) impeccable-src;
        };
        stitch-skills-assets = pkgs.callPackage ../pkgs/stitch-skills-assets {
          inherit (inputs) stitch-skills-src;
        };
        archify-skill = pkgs.callPackage ../pkgs/archify-skill { };
        local-ai-assets = pkgs.callPackage ../pkgs/local-ai-assets {
          archifySkill = self.archify-skill;
        };
        engram-assets-vanilla = pkgs.callPackage ../pkgs/engram-assets/vanilla.nix {
          inherit (inputs) engram-src;
        };
        engram-assets = pkgs.callPackage ../pkgs/engram-assets/default.nix {
          inherit (self) engram;
          vanilla = self.engram-assets-vanilla;
        };
        opencode-npm-packages-v2 = pkgs.callPackage ../pkgs/opencode-npm-packages-v2 { };
        browsermcp-v2 = pkgs.callPackage ../pkgs/browsermcp-v2 { };
        opencode = pkgs.callPackage ../pkgs/opencode { };
        leaf = pkgs.callPackage ../pkgs/leaf { };
        termd = pkgs.callPackage ../pkgs/termd { };
        agx = pkgs.callPackage ../pkgs/agx { };
        rusty-teams = pkgs.callPackage ../pkgs/rusty-teams { };
        herdr = llmAgents.herdr;
        antigravity-cli = llmAgents.antigravity-cli;
        claude-code = pkgs.callPackage ../pkgs/claude-code {
          claude-code-unwrapped = llmAgents.claude-code;
        };
        inherit (pkgs) rtk;
      };
    in
    self;

  linuxPackages = commonPackages linuxPkgs // {
    antigravity-shield = linuxPkgs.callPackage ../pkgs/antigravity-shield { };
    openfang = linuxPkgs.callPackage ../pkgs/openfang { };
    hex = linuxPkgs.callPackage ../pkgs/hex { hex-src = inputs.hex; };
    mcp-supermercados-cl = linuxPkgs.callPackage ../pkgs/mcp-supermercados-cl { };
    thinkfan-ui = linuxPkgs.callPackage ../pkgs/thinkfan-ui {
      inherit (inputs) thinkfan-ui-src;
      wrapQtAppsHook = linuxPkgs.qt6.wrapQtAppsHook;
      qtbase = linuxPkgs.qt6.qtbase;
      qtsvg = linuxPkgs.qt6.qtsvg;
    };
  };

  aarch64DarwinPackages = commonPackages aarch64DarwinPkgs;
in
{
  inherit
    linuxPackages
    aarch64DarwinPackages
    ;
}
