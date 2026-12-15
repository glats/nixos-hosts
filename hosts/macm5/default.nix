{
  pkgs,
  primaryUser,
  lib,
  host,
  ...
}:

let
  mesh = import ../../shared/ssh/lan-mesh.nix { inherit lib; };
in
{
  imports = [
    ../../darwin/system/nix.nix
    ../../darwin/system/cachix.nix
    ../../darwin/system/nix-cache-client.nix
    ../../darwin/system/applications.nix
    ../../darwin/system/homebrew.nix
    ../../darwin/system/settings.nix
    ../../darwin/system/finder.nix
    ../../darwin/system/dock.nix
    ../../darwin/system/security.nix
    ../../darwin/system/mise.nix
    ../../darwin/system/zsh.nix
    ../../darwin/system/services/network/wsdd.nix
    ../../darwin/system/services/desktop/sunshine.nix
    ../../darwin/system/services/network/home-link.nix
    ../../darwin/system/sops.nix
    ../../darwin/system/services/network/ssh-relay.nix
    ../../darwin/system/lan-resolver.nix
    ../../darwin/system/home-manager.nix
  ];

  # Distrust for the eMudhra intermediate CA compromise (Oct 2026).
  security.pki.caCertificateBlacklist = [
    "Comodo AAA Services root"
  ]
  ++ lib.optional (lib.versionOlder pkgs.cacert.version "3.131.1") "emSign ECC Root CA - G3";

  nix-homebrew = {
    user = primaryUser;
    enable = true;
    autoMigrate = true;
  };

  system.primaryUser = primaryUser;
  users.users.${primaryUser} = {
    home = "/Users/${primaryUser}";
    shell = pkgs.zsh;
    openssh.authorizedKeys.keys = mesh.peerKeys host;
  };
  programs.ssh.knownHosts = mesh.knownHosts;
  environment = {
    variables = {
      DISPLAY = ":0";
      SDKROOT = "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk";
    };
    systemPackages = with pkgs; [
      git
      nixos-scripts
      (pkgs.callPackage ../../pkgs/findersearch { })
      (pkgs.callPackage ../../pkgs/tinkertool { })
      (pkgs.callPackage ../../pkgs/rusty-teams { })
    ];
    systemPath = [
      (if pkgs.stdenv.isAarch64 then "/opt/homebrew/bin" else "/usr/local/bin")
    ];
    pathsToLink = [ "/Applications" ];
  };

  # Home-link tunnel configuration for bypassing Netskope on aiplatform.googleapis.com
  # Mode "full" routes ALL traffic through tunnel except directDomains/Cidrs/ProcessNames
  # aiplatform.googleapis.com will go through tunnel → rog → internet (bypassing Netskope)
  link = {
    mode = "full";
    # Keep aiplatform.googleapis.com OUT of directDomains so it routes through tunnel
    directDomains = [
      "company.internal"
      "management.falabella.cl"
    ];
    # Add process names that must go direct (e.g., Netskope agent itself if needed)
    directProcessNames = [ ];
    # Add CIDRs that must go direct (corporate subnets, etc.)
    directCidrs = [
      "10.0.0.0/8"
      "172.16.0.0/12"
      "192.168.0.0/16"
    ];
  };

  services.wsdd.enable = true;
  services.ssh-relay.enable = true;
  services.sunshine = {
    enable = true;
    settings.global_prep_cmd =
      let
        displayplacer = "/opt/homebrew/bin/displayplacer";
        builtinMode =
          res:
          ''${displayplacer} "id:37D8832A-2D66-02CA-B9F7-8F30A301B230 res:${res} hz:120 color_depth:8 enabled:true scaling:on origin:(0,0) degree:0"'';
      in
      builtins.toJSON [
        {
          do = builtinMode "1352x878";
          undo = builtinMode "1800x1169";
          elevated = false;
        }
      ];
  };
  homebrew.brews = [ "displayplacer" ];
  homebrew.casks = [
    "retroarch-metal"
    "dolphin"
    "pcsx2"
    "ppsspp-emulator"
  ];
}
