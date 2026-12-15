{ inputs }:
[
  ./base.nix
  ./theme.nix
  ./ghostty.nix
  ./superfile.nix
  ./git.nix
  ./gpg.nix
  ./ssh.nix

  ./packages.nix
  ./flameshot.nix
  ./neovim.nix
  ./shell.nix
  ../../shared/starship.nix
  ./tmux.nix
  inputs.omarchy-nix.homeManagerModules.btop
  ../../shared/vscode.nix

  ./remote-desktop.nix
  ./edge-home-app.nix
  ./rusty-teams.nix
  ../../shared/shell-aliases.nix
  ../../shared/leaf.nix
  ../../shared/leaf-theme.nix
  ../../shared/termd.nix
  ../../shared/opencode.nix
  ../../shared/opencode-profile.nix
  ./opencode/mcps-extra.nix
  ../../shared/herdr.nix
  ../../shared/claude-code.nix
  ../../shared/claude-code-profile.nix
  ../../shared/antigravity.nix
  ../../shared/omp.nix
  ../../shared/shell-gpt.nix
  { home.shell-gpt.enable = true; }
  ../../shared/sops.nix
  ../../shared/github-mcp-wrapper.nix
  ../../shared/gh-default-account.nix
  inputs.sops-nix.homeManagerModules.sops
]
