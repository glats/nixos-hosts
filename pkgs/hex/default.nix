{
  lib,
  stdenv,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  autoAddDriverRunpath,
  makeWrapper,
  symlinkJoin,
  runCommandLocal,
  vulkan-loader,
  openblas,
  alsa-lib,
  alsa-plugins,
  pipewire,
  pulseaudio,
  libva,
  ffmpeg-headless,
  openssl,
  libxkbcommon,
  wayland,
  fontconfig,
  freetype,
  curl,
  wl-clipboard,
  wtype,
  libx11,
  libxcb,
  libxcursor,
  libxrandr,
  libxi,
  zlib,
  hex-src,
}:
let
  version = "3.8.1";
  system = stdenvNoCC.hostPlatform.system;
  platformSrc =
    {
      x86_64-linux = {
        url = "https://github.com/anomalyco/hex/releases/download/v${version}/hex-${version}-linux-x64";
        sha256 = "95f8b500691be908c9e501f2ba20cc875debd729abd9f74bab2aa457cb2cc7e5";
      };
      aarch64-linux = {
        url = "https://github.com/anomalyco/hex/releases/download/v${version}/hex-${version}-linux-arm64";
        sha256 = "60733e20d879cfe44ada96ee476768c6061d27dc683183b7efb361104a32c792";
      };
    }
    .${system} or (throw "Unsupported system: ${system}");

  pactlOnly = runCommandLocal "pactl" { } ''
    mkdir -p "$out/bin"
    ln -s "${pulseaudio}/bin/pactl" "$out/bin/pactl"
  '';

  alsaPluginDir = symlinkJoin {
    name = "hex-alsa-plugins";
    paths = [
      "${pipewire}/lib/alsa-lib"
      "${alsa-plugins}/lib/alsa-lib"
    ];
  };

  runtimeLibs = [
    vulkan-loader
    openblas
    alsa-lib
    wayland
    libxkbcommon
    fontconfig
    libxcb
    libx11
    libxcursor
    libxi
    pipewire
    libva
  ];

  runtimePackages = [
    curl
    wl-clipboard
    wtype
    ffmpeg-headless
    pactlOnly
  ];
in
stdenvNoCC.mkDerivation {
  pname = "hex";
  inherit version;

  src = fetchurl {
    inherit (platformSrc) url sha256;
  };

  dontUnpack = true;
  dontStrip = true;

  nativeBuildInputs = [
    autoPatchelfHook
    autoAddDriverRunpath
    makeWrapper
  ];

  buildInputs = [
    stdenv.cc.cc.lib
    openssl
    zlib
    libxrandr
    freetype
  ]
  ++ runtimeLibs;

  installPhase = ''
    runHook preInstall
    install -Dm755 "$src" "$out/bin/hex"
    install -Dm644 "${hex-src}/packaging/anomaly.hex.desktop" "$out/share/applications/anomaly.hex.desktop"
    install -Dm644 "${hex-src}/THIRD_PARTY_NOTICES.md" "$out/share/licenses/hex/THIRD_PARTY_NOTICES.md"
    mkdir -p "$out/share/icons"
    cp -R "${hex-src}/packaging/linux/icons/hicolor" "$out/share/icons/hicolor"
    substituteInPlace "$out/share/applications/anomaly.hex.desktop" \
      --replace-fail '@HEX_BIN@' "$out/bin/hex"
    runHook postInstall
  '';

  postFixup = ''
    wrapProgram "$out/bin/hex" \
      --prefix PATH : "${lib.makeBinPath runtimePackages}" \
      --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath runtimeLibs}" \
      --set ALSA_PLUGIN_DIR "${alsaPluginDir}"
  '';

  meta = {
    description = "Local-first voice dictation";
    homepage = "https://anoma.ly/hex/";
    license = lib.licenses.mit;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "hex";
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
  };
}
