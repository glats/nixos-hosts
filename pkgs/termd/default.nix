{
  lib,
  stdenvNoCC,
  fetchurl,
}:

let
  version = "0.3.0";
  assets = {
    x86_64-linux = {
      suffix = "linux_amd64";
      hash = "sha256-UoXluHOx7szlO9jT0nqka9i9r3N4MhO3a0frqqAh8EI=";
    };
    aarch64-darwin = {
      suffix = "darwin_arm64";
      hash = "sha256-EvpDUNO2/wUX0A8poiB2ldESUjtDnMyI+FopfZjHE5E=";
    };
  };
  asset = assets.${stdenvNoCC.hostPlatform.system};
in
stdenvNoCC.mkDerivation {
  pname = "termd";
  inherit version;

  src = fetchurl {
    url = "https://github.com/ekalinin/termd/releases/download/v${version}/termd_${version}_${asset.suffix}.tar.gz";
    inherit (asset) hash;
  };

  sourceRoot = ".";
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 termd "$out/bin/termd"
    runHook postInstall
  '';

  meta = {
    description = "Terminal Markdown viewer with text rendering for Mermaid diagrams";
    homepage = "https://github.com/ekalinin/termd";
    license = lib.licenses.mit;
    mainProgram = "termd";
    platforms = builtins.attrNames assets;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
