{
  lib,
  pkgs,
  ...
}:

let
  cache = import ../../shared/nix-cache.nix;
  lanCache = "${cache.lanUrl}?priority=30";
in

{
  imports = [
    ./hardware-configuration.nix
    ./secrets.nix
    ./desktop.nix
    ./conky-config.nix

    ../../linux/system/base/cachix.nix
    ../../linux/system/base/users.nix
    ../../linux/system/base/zsh.nix
    ../../linux/system/base/sops.nix
    ../../linux/system/base/polkit.nix
    ../../linux/system/base/dconf.nix
    ../../linux/system/base/options.nix
    ../../linux/system/base/packages.nix
    ../../linux/system/base/home-manager.nix

    ../../linux/system/security/ca-blacklist.nix

    ../../linux/system/desktop/fonts.nix
    ../../linux/system/desktop/i18n.nix
    ../../linux/system/desktop/kmscon.nix

    ../../linux/system/hardware/keyring.nix

    ../../linux/system/networking/openssh.nix
    ../../linux/system/networking/firewall.nix
    ../../linux/system/networking/avahi.nix

    ../../linux/system/services/desktop/xrdp.nix
    ../../linux/system/services/network/adguardhome.nix
    ../../linux/system/services/network/wol-relay.nix

    ../../linux/system/features/boot.nix
    ../../linux/system/features/conky/options.nix
    ../../linux/system/features/gaming.nix

    ../../linux/system/virtualisation/docker.nix
  ];

  services.kmscon.extraConfig = "dpms-timeout=300";

  services.xrdp-custom.disableGlamor = true;

  services.wol-relay = {
    enable = true;
    allow = "172.16.0.5";
    mac = "88:d7:f6:22:10:fe";
  };

  networking = {
    hostName = "samsung";
    networkmanager = {
      enable = true;
      wifi.powersave = false;
      settings.main.autoconnect-retries-default = 0;
    };
  };

  systemd.services.NetworkManager.stopIfChanged = false;

  systemd.targets = {
    sleep.enable = false;
    suspend.enable = false;
    hibernate.enable = false;
    hybrid-sleep.enable = false;
  };

  boot-settings.enable = true;
  boot.kernelPackages = pkgs.linuxPackages_latest;
  boot.initrd.systemd.enable = true;
  boot.kernelParams = [
    "acpi_backlight=video"
    "i915.enable_guc=3"
  ];

  my.desktop.suite = "mate";
  my.gaming.enable = true;

  zramSwap.enable = true;

  nixpkgs.config = {
    allowUnfree = true;
    allowUnfreePackages = [ "joypixels" ];
    joypixels.acceptLicense = true;
  };

  nix = {
    settings = (import ../../shared/nix-resilience.nix) // {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      auto-optimise-store = true;
      trusted-users = [ "glats" ];
      substituters = lib.mkBefore [ lanCache ];
      trusted-substituters = [ lanCache ];
      trusted-public-keys = [
        cache.ncps.publicKey
        cache.harmonia.publicKey
      ];
    };
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 30d";
    };
  };

  system.stateVersion = "25.11";

  environment.systemPackages = [ pkgs.nixos-scripts ];
}
