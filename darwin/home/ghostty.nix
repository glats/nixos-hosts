{ config, ... }:
let
  ghostty = import ../../shared/ghostty.nix {
    inherit (config) colorScheme;
    selectionForegroundPalette = "base00";
    extraSettings = {
      macos-option-as-alt = "left";
      font-size = 13;
      font-thicken = true;
      font-thicken-strength = 63;
    };
  };
in
{
  programs.ghostty = {
    enable = true;
    package = null;
    inherit (ghostty) settings;
    themes = ghostty.theme;
  };
}
