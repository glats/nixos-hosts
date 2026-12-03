{
  outputs =
    inputs:
    let
      baseHomeConfig = cfg: cfg;
    in
    {
      homeConfigurations = {
        macm5 = baseHomeConfig {
          hostname = "macm5";
          system = "aarch64-darwin";
          username = "juan";
          extraModules = import ./hosts/macm5/home/default.nix { inherit inputs; };
        };
      };
    };
}
