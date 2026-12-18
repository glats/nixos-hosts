{ inputs }:

let
  baseModules = import ../../../linux/home/shared-modules.nix { inherit inputs; };
in
baseModules
++ [
  ../../../linux/home/remote-desktop.nix

  ../../../linux/home/suites/mate/default.nix
  ./hexchat.nix
  ../../../linux/home/conky.nix
  ../../../linux/home/openfang.nix
  ../../../linux/home/webcam.nix

  (_: {
    home.opencode.activeProviderName = "anthropic-openai";
    home.omp.enable = true;
    home.omp.environment.PI_NO_SYNC_OUTPUT = "1";
    home.ghostty.xrdp-optimized = true;
    home.xrdp.superPaste.enable = true;
  })

  ({ config, ... }: {
    home.file."Guacamole".source = config.lib.file.mkOutOfStoreSymlink "/srv/glats/guacamole/drive";
  })
]
