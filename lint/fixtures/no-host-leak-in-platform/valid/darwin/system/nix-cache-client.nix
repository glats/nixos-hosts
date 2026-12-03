{ host, ... }:
{
  sops.secrets."nix-cache/netrc".sopsFile = ../../secrets/host/${host}/nix-cache.yaml;
}
