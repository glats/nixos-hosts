{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  versionCheckHook,
}:
let
  version = "19.5.1";

  sources = {
    x86_64-linux = {
      name = "omp-linux-x64";
      hash = "sha256-yH1FUgjiuweH9e3ik4QnKv8LG+gz/jA8xTwNSUqJMUg=";
    };
    aarch64-darwin = {
      name = "omp-darwin-arm64";
      hash = "sha256-Gu2Xj7/4/o5zXwvllXS+FO2XMQN9/OCcFslHDKl0QB8=";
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
