{
  inputs,
  self,
  primaryUser,
  githubUser,
  javaVersion,
  host,
  ...
}:

{
  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "backup";
    extraSpecialArgs = {
      inherit
        inputs
        self
        primaryUser
        githubUser
        javaVersion
        host
        ;
      hostName = host;
      username = primaryUser;
    };
    users.${primaryUser}.imports = import ../../hosts/${host}/home/default.nix {
      inherit inputs;
    };
  };
}
