{ pkgs, ... }:
{
  hardware.i2c.enable = true;
  users.users.glats.extraGroups = [ "i2c" ];
  environment.systemPackages = with pkgs; [
    ddcutil
    ddcui
  ];
}
