{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  versionCheckHook,
}:
let
  version = "19.6.0";

  sources = {
    x86_64-linux = {
      name = "omp-linux-x64";
      hash = "sha256-fipc6Df5kkt/fz+9X3RXf9zPCPl+QodtRIFHLifCbXw=";
    };
    aarch64-darwin = {
      name = "omp-darwin-arm64";
      hash = "sha256-d2Y1e4r8OPOVQ3G0+HOq1Mqwm4XEQXE7raA1w6035FM=";
    };
  };

  system = stdenv.hostPlatform.system;
  source = sources.${system} or (throw "omp: unsupported system ${system}");
in
stdenv.mkDerivation {
  pname = "omp";
  inherit version;

  strictDeps = true;
  __structuredAttrs = true;

  src = fetchurl {
    url = "https://github.com/can1357/oh-my-pi/releases/download/v${version}/${source.name}";
    inherit (source) hash;
  };

  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;

  nativeBuildInputs = lib.optionals stdenv.hostPlatform.isElf [ autoPatchelfHook ];
  buildInputs = lib.optionals stdenv.hostPlatform.isElf [ stdenv.cc.cc.lib ];

  installPhase = ''
    runHook preInstall

    install -Dm755 $src $out/bin/omp

    runHook postInstall
  '';

  nativeInstallCheckInputs = [ versionCheckHook ];
  versionCheckProgramArg = "--version";
  doInstallCheck = true;

  meta = {
    description = "Oh My Pi coding agent, official prebuilt release binary";
    homepage = "https://github.com/can1357/oh-my-pi";
    changelog = "https://github.com/can1357/oh-my-pi/releases/tag/v${version}";
    license = lib.licenses.mit;
    platforms = lib.attrNames sources;
    mainProgram = "omp";
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };
}
