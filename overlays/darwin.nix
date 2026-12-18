{ self, ... }:
final: prev:
let
  system = final.stdenv.hostPlatform.system;
in
{
  mise = prev.mise.overrideAttrs (_: {
    doCheck = false;
  });

  sdl3 = prev.sdl3.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      (prev.fetchpatch {
        name = "sdl3-cocoa-clipboard-mimetype.patch";
        url = "https://github.com/libsdl-org/SDL/commit/f17fc121aaa7814d5686f9d18ba6edf0b9c06a15.patch?full_index=1";
        hash = "sha256-YMn1QghbYrvIKYghoYFiPCMXt/NMGMr1URO6801ggd8=";
      })
      ../patches/sdl3/cocoa-poll-clipboard.patch
    ];
  });

  freerdp = prev.freerdp.overrideAttrs (old: {
    buildInputs = builtins.map (
      dependency: if (dependency.pname or "") == "sdl3" then final.sdl3 else dependency
    ) old.buildInputs;
    cmakeFlags = old.cmakeFlags ++ [
      "-DWITH_VIDEOTOOLBOX=ON"
    ];
    patches = (old.patches or [ ]) ++ [
      ../patches/freerdp/sdl-macos-window-free-display-query.patch
      ../patches/freerdp/sdl-macos-cmake.patch
    ];
  });

  shell-gpt = prev.shell-gpt.overridePythonAttrs (old: {
    dependencies = builtins.filter (d: d.pname != "litellm") old.dependencies;
  });

  relay-transport = final.callPackage ../pkgs/relay-transport { };

  rtk = prev.rtk.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ../patches/rtk/sigpipe-default.patch ];
  });

  inherit (self.packages.${system})
    nixos-scripts
    gentle-ai
    engram
    gentle-ai-assets
    caveman-assets
    socratic-tutor-assets
    ponytail-assets
    frontend-design-assets
    impeccable-assets
    stitch-skills-assets
    local-ai-assets
    engram-assets-vanilla
    engram-assets
    opencode-npm-packages-v2
    browsermcp-v2
    opencode
    leaf
    termd
    agx
    herdr
    antigravity-cli
    claude-code
    ;
}
