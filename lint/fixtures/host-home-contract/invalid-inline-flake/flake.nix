{
  outputs =
    inputs:
    let
      baseHomeConfig = cfg: cfg;
    in
    {
      homeConfigurations = {
        t14 = baseHomeConfig {
          hostname = "t14";
          system = "x86_64-linux";
          username = "glats";
          extraModules = import ./hosts/t14/home/default.nix { inherit inputs; } ++ [
            { omarchy.theme = "glats"; }
          ];
        };
      };
    };
}
