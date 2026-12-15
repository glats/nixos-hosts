{
  lib,
  buildNpmPackage,
  importNpmLock,
  fetchurl,
  makeWrapper,
  nodejs,
  unzip,
}:

let
  package = lib.importJSON ./package.json;
  chromium = fetchurl {
    url = "https://cdn.playwright.dev/builds/cft/160.0.8195.19/mac-arm64/chrome-headless-shell-mac-arm64.zip";
    hash = "sha256-s9P2eTBRZN4VFBrm1H7ndoSuryffGDheDlEWAeOMo9o=";
  };
in
buildNpmPackage {
  pname = "markterm";
  inherit (package) version;
  src = ./.;
  npmDeps = importNpmLock { npmRoot = ./.; };
  inherit (importNpmLock) npmConfigHook;
  nativeBuildInputs = [
    makeWrapper
    unzip
  ];
  dontNpmBuild = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/lib/browsers" "$out/bin"
    cp -R node_modules "$out/lib/"
    cli="$out/lib/node_modules/markterm/dist/cli.js"
    substituteInPlace "$cli" \
      --replace-fail '      case "pagedown":' $'      case "d":\n      case "pagedown":' \
      --replace-fail '      case "pageup":' $'      case "u":\n      case "pageup":'
    unzip -q ${chromium} -d "$out/lib/browsers/chromium_headless_shell-1259"
    makeWrapper ${lib.getExe nodejs} "$out/bin/markterm" \
      --add-flags "$cli" \
      --set PLAYWRIGHT_BROWSERS_PATH "$out/lib/browsers"
    runHook postInstall
  '';

  meta = {
    description = "Interactive terminal Markdown viewer with Mermaid diagrams";
    homepage = "https://github.com/gospelo-dev/markterm";
    license = lib.licenses.mit;
    mainProgram = "markterm";
    platforms = [ "aarch64-darwin" ];
  };
}
