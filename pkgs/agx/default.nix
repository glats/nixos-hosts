{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
  python3,
  makeWrapper,
  openssl,
  libsecret,
}:
let
  pythonEnv = python3.withPackages (ps: [ ps.prompt-toolkit ]);
  runtimePath = lib.makeBinPath (
    [ openssl ] ++ lib.optionals stdenvNoCC.hostPlatform.isLinux [ libsecret ]
  );
in
stdenvNoCC.mkDerivation {
  pname = "agx";
  version = "0-unstable-2026-12-13";

  src = fetchFromGitHub {
    owner = "xsser";
    repo = "agx";
    rev = "55a4a36a705bd7d74e47cc98bd340e796ab08709";
    hash = "sha256-Dk0fFV/PHavLvuDQD1q67Oy9u+P8clsW1BrX6CLN7Y0=";
  };

  nativeBuildInputs = [ makeWrapper ];

  buildPhase = ''
    runHook preBuild
    ${python3}/bin/python3 -B scripts/pack.py
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 bin/agx $out/libexec/agx/agx.pyz
    mkdir -p $out/bin
    makeWrapper ${pythonEnv}/bin/python3 $out/bin/agx \
      --add-flags "$out/libexec/agx/agx.pyz" \
      --prefix PATH : "${runtimePath}"
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    $out/bin/agx --help >/dev/null
    runHook postInstallCheck
  '';

  meta = {
    description = "Bridge Gemini Web Agent pool into OpenAI/Anthropic/Vertex gateways, MCP servers, and terminal TUI";
    homepage = "https://github.com/xsser/agx";
    license = lib.licenses.mit;
    platforms = lib.platforms.unix;
    mainProgram = "agx";
  };
}
