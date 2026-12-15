{
  inputs,
  lib,
  pkgs,
  ...
}:
let
  pactlOnly = pkgs.runCommandLocal "pactl" { } ''
    mkdir -p "$out/bin"
    ln -s "${pkgs.pulseaudio}/bin/pactl" "$out/bin/pactl"
  '';
in
{
  imports = [
    inputs.hex.homeManagerModules.hex
  ];

  home.packages = [
    pactlOnly
  ];

  programs.hex = {
    enable = lib.mkDefault true;
    package = pkgs.hex;
    autostart = lib.mkDefault true;
    model = lib.mkDefault "parakeet_v3";
    shortcut = lib.mkDefault "control+shift+space";
    installModel = lib.mkDefault true;
  };
}
