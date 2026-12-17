{ inputs }:

let
  baseModules = import ../../../darwin/home/shared-modules.nix { inherit inputs; };
in
baseModules
++ [
  ../../../darwin/home/opencode/provider.nix
  {
    sops.secrets."opencode/rusty_teams_mcp_token".mode = "0400";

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
      home.packages = [ (pkgs.callPackage ../../../pkgs/markterm { }) ];
      home.file."Library/Application Support/RetroArch/cores/snes9x_libretro.dylib".source =
        "${snes9xCore}/lib/retroarch/cores/snes9x_libretro.dylib";
    }
  )
  (
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      applyLowercase = import ../../../shared/hex-lowercase.nix {
        inherit pkgs;
        hex = "/Applications/Hex.app/Contents/MacOS/hex";
        settingsPath = "${config.home.homeDirectory}/Library/Application Support/hex/settings.json";
      };
    in
    {
      home.activation.hexLowercase = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run ${lib.getExe applyLowercase}
      '';
    }
  )
]
