{
  inputs,
  primaryUser,
  host,
  ...
}:
{
  home-manager.users.${primaryUser}.imports = import ../../hosts/${host}/home/default.nix {
    inherit inputs;
  };
}
