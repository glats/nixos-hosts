{ inputs }:
[
  ./base.nix
  ./sops.nix
  inputs.sops-nix.homeManagerModules.sops
]
