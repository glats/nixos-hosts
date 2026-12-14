{
  lib,
  appimageTools,
  fetchurl,
}:
let
  pname = "antigravity-shield";
  version = "6.9.0";

  src = fetchurl {
    url = "https://github.com/antigravity-hub/Antigravity-Shield/releases/download/v${version}/Antigravity.Shield_${version}_amd64.AppImage";
    hash = "sha256-HCG+f8v45w59wlQ2q1d/Pqx5Txt6ukwa+F5hmH8Y+So=";
  };

  appimageContents = appimageTools.extractType2 {
    inherit pname version src;
  };
in
appimageTools.wrapType2 {
  inherit pname version src;

  extraInstallCommands = ''
    desktopFile="$(find ${appimageContents} -maxdepth 2 -name '*.desktop' | head -n 1)"
    if [ -n "$desktopFile" ]; then
      install -Dm644 "$desktopFile" $out/share/applications/antigravity-shield.desktop
      substituteInPlace $out/share/applications/antigravity-shield.desktop \
        --replace-quiet 'Exec=AppRun' 'Exec=antigravity-shield' \
        --replace-quiet 'Exec=antigravity-shield' 'Exec=antigravity-shield %U'
    fi
    if [ -d ${appimageContents}/usr/share/icons ]; then
      mkdir -p $out/share/icons
      cp -r ${appimageContents}/usr/share/icons/* $out/share/icons/
    else
      iconFile="$(find ${appimageContents} -maxdepth 1 -name '*.png' | head -n 1)"
      if [ -n "$iconFile" ]; then
        install -Dm644 "$iconFile" $out/share/icons/hicolor/256x256/apps/antigravity-shield.png
      fi
    fi
  '';

  meta = {
    description = "Hardened Antigravity multi-account manager and local OpenAI/Anthropic/Gemini proxy gateway";
    homepage = "https://github.com/antigravity-hub/Antigravity-Shield";
    license = lib.licenses.cc-by-nc-sa-40;
    platforms = [ "x86_64-linux" ];
    mainProgram = "antigravity-shield";
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };
}
