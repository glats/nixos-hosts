{ inputs }:
[
  ./base.nix
  ../../shared/sops.nix
  inputs.sops-nix.homeManagerModules.sops
]
