{ inputs }:

let
  baseModules = import ../../../darwin/home/shared-modules.nix { inherit inputs; };
in
baseModules
++ [
  ../../../darwin/home/opencode/provider.nix
  {
    home.omp = {
      enable = true;
      profile = "work";
    };
  }
  (
    { pkgs, ... }:
    let
      snes9xCore = pkgs.callPackage ../../../pkgs/retroarch-snes9x { };
    in
    {
      home.file."Library/Application Support/RetroArch/cores/snes9x_libretro.dylib".source =
        "${snes9xCore}/lib/retroarch/cores/snes9x_libretro.dylib";
    }
  )
]
