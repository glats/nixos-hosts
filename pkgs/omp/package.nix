{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  versionCheckHook,
}:
let
  version = "19.4.9";

  sources = {
    x86_64-linux = {
      asset = "omp-linux-x64";
      hash = "sha256-x1Yg5HM/tdScstBpDFB1jCWUvOZObDBgS3rcPpy1wVY=";
    };
    aarch64-darwin = {
      asset = "omp-darwin-arm64";
      hash = "sha256-7RQcECEkINVLVkjbiqZGTG5FeEvo53PKzi9ttimaJoI=";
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
    url = "https://github.com/can1357/oh-my-pi/releases/download/v${version}/${source.asset}";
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
