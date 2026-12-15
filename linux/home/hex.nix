{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.hex;
  pactlOnly = pkgs.runCommandLocal "pactl" { } ''
    mkdir -p "$out/bin"
    ln -s "${pkgs.pulseaudio}/bin/pactl" "$out/bin/pactl"
  '';
  installModel = pkgs.writeShellApplication {
    name = "hex-install-model";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.systemd
    ];
    text = ''
      for _ in $(seq 60); do
        systemctl --system is-active --quiet network-online.target && break
        sleep 2
      done
      exec ${lib.getExe cfg.package} model install ${lib.escapeShellArg cfg.model}
    '';
  };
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

  systemd.user.services = lib.mkIf (cfg.enable && cfg.installModel && cfg.model != null) {
    hex-model.Service.ExecStart = lib.mkForce (lib.getExe installModel);
  };
}
