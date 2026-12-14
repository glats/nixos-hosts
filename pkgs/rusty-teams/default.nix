{
  lib,
  stdenvNoCC,
  fetchurl,
  fetchzip,
  fetchFromGitHub,
  _7zz,
  clangStdenv,
  makeRustPlatform,
  cargo,
  rustc,
  mold,
  pkg-config,
  makeBinaryWrapper,
  writeText,
  alsa-lib,
  fontconfig,
  glib,
  libdrm,
  libgbm,
  libpulseaudio,
  libva,
  libv4l,
  libxkbcommon,
  libx11,
  libxcb,
  libxext,
  libxfixes,
  libxdamage,
  libxrandr,
  libxcomposite,
  wayland,
  pipewire,
  vulkan-loader,
  libGL,
  mesa,
  mpv-unwrapped,
}:

let
  pname = "rusty-teams";
  version = "0.9.0";
  meta = {
    description = "Native Microsoft Teams chat client";
    homepage = "https://github.com/danieldaeschle/rusty-teams";
    license = lib.licenses.mit;
  };
  host = stdenvNoCC.hostPlatform;
  clangEnvConfig = writeText "rusty-teams-clang-env.toml" ''
    [env]
    HOST_CC = { value = "${clangStdenv.cc}/bin/clang", force = true }
    HOST_CXX = { value = "${clangStdenv.cc}/bin/clang++", force = true }
    CC_x86_64_unknown_linux_gnu = { value = "${clangStdenv.cc}/bin/clang", force = true }
    CXX_x86_64_unknown_linux_gnu = { value = "${clangStdenv.cc}/bin/clang++", force = true }
  '';
  clangRustPlatform = makeRustPlatform {
    inherit cargo rustc;
    stdenv = clangStdenv;
  };
in
if host.system == "aarch64-darwin" then
  stdenvNoCC.mkDerivation {
    inherit pname version;
    src = fetchurl {
      url = "https://github.com/danieldaeschle/rusty-teams/releases/download/v${version}/rusty-teams-${version}-macos-arm64.zip";
      hash = "sha256-b6ihgTzzl3KSCETrh8RqaElC0fIMaJNjrpspzo2tz8M=";
    };
    nativeBuildInputs = [ _7zz ];
    unpackPhase = ''
      runHook preUnpack
      7zz x -sns- "$src"
      runHook postUnpack
    '';
    dontBuild = true;
    dontFixup = true;
    installPhase = ''
      runHook preInstall
      mkdir -p "$out/Applications"
      cp -R "Rusty Teams.app" "$out/Applications/"
      runHook postInstall
    '';
    meta = meta // {
      platforms = [ "aarch64-darwin" ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  }
else if host.system == "x86_64-linux" then
  clangRustPlatform.buildRustPackage {
    inherit pname version;
    src = fetchFromGitHub {
      owner = "danieldaeschle";
      repo = "rusty-teams";
      tag = "v${version}";
      hash = "sha256-jztwmEJ5G9Rjm7P5Da9j+4U5scy3JWdu75512jsoWZE=";
    };
    cargoHash = "sha256-+00qOx7zMWm9nVTZ8VEW97AgMPHni2DTihrdI3z+fec=";
    cargoBuildFlags = [
      "-p"
      "app"
      "--config"
      "${clangEnvConfig}"
    ];
    doCheck = false;

    nativeBuildInputs = [
      mold
      pkg-config
      makeBinaryWrapper
      clangRustPlatform.bindgenHook
    ];
    buildInputs = [
      alsa-lib
      fontconfig
      glib
      libpulseaudio
      libva
      libv4l
      libxkbcommon
      libx11
      libxcb
      libxext
      libxfixes
      libxdamage
      libxrandr
      libxcomposite
      wayland
      pipewire
    ];
    env = {
      LK_CUSTOM_WEBRTC = fetchzip {
        url = "https://github.com/livekit/rust-sdks/releases/download/webrtc-89d790b/webrtc-linux-x64-release.zip";
        hash = "sha256-qsjhLygyCqIJrk0PMxoP2aoUdd3DPvtFtYrlIOBLpx0=";
      };
    };

    postInstall = ''
      mv "$out/bin/teams" "$out/bin/rusty-teams"
      wrapProgram "$out/bin/rusty-teams" --suffix LD_LIBRARY_PATH : ${
        lib.makeLibraryPath [
          vulkan-loader
          libGL
          mesa
          mpv-unwrapped
          libdrm
          libgbm
          libva
          libx11
          libxcomposite
          libxdamage
          libxext
          libxfixes
          libxrandr
          pipewire
          libpulseaudio
        ]
      }
      install -Dm644 packaging/linux/rusty-teams.desktop "$out/share/applications/rusty-teams.desktop"
      substituteInPlace "$out/share/applications/rusty-teams.desktop" \
        --replace-fail 'Exec=teams' 'Exec=rusty-teams'
      mkdir -p "$out/share/icons"
      cp -r packaging/linux/hicolor "$out/share/icons/"
    '';
    meta = meta // {
      platforms = [ "x86_64-linux" ];
      mainProgram = "rusty-teams";
      sourceProvenance = [
        lib.sourceTypes.fromSource
        lib.sourceTypes.binaryNativeCode
      ];
    };
  }
else
  throw "rusty-teams: unsupported platform ${host.system}"
