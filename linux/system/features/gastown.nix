{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.gastown;
in
{
  options.gastown = {
    enable = lib.mkEnableOption "the pinned Gas Town toolchain";
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ pkgs.gastown ];
  };
}
