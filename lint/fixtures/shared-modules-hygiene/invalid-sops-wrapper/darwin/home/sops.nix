{ inputs, ... }:
{
  imports = [
    inputs.sops-nix.homeManagerModules.sops
    ../../shared/sops.nix
  ];
}
