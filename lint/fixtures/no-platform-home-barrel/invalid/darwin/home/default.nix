{ inputs, ... }:
{
  imports = import ./shared-modules.nix { inherit inputs; };
}
