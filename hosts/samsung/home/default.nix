{ inputs }:

let
  baseModules = import ../../../linux/home/shared-modules.nix { inherit inputs; };
in
baseModules
++ [
  ../../../linux/home/remote-desktop.nix
  ../../../linux/home/conky.nix
  ../../../linux/home/suites/mate/default.nix

  ./wallpaper.nix

  { home.opencode.activeProviderName = "personal"; }
  {
    home.ghostty.xrdp-optimized = true;
    home.xrdp.superPaste.enable = true;
    programs.hex.enable = false;
    programs.hex.settings = {
      microphone = null;
      release_microphone_while_idle = true;
    };
  }
  {
    home.omp.enable = true;
    home.omp.environment.PI_NO_DESKTOP_NOTIFY = "0";
  }
]
