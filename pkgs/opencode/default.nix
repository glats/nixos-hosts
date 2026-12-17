{
  lib,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  stdenv,
}:

let
  version = "2.6.2";
  system = stdenvNoCC.hostPlatform.system;
  isLinux = lib.hasSuffix "linux" system;

  platformSrc =
    {
      x86_64-linux = {
        url = "https://registry.npmjs.org/@opencode/cli-linux-x64/-/cli-linux-x64-${version}.tgz";
        hash = "sha512-N+rM0+THR4bNfDzk6IZpTo519uOybNoaZ4GbTp9nMp+pLFzltNQ9tia1rNtO9+gg2n0ChNiZkNGYNvh16ocJ5Q==";
      };
      aarch64-linux = {
        url = "https://registry.npmjs.org/@opencode/cli-linux-arm64/-/cli-linux-arm64-${version}.tgz";
        hash = "sha512-Yrcs8svK0h3JbrK5JBixdR50iGXn/jrL2waeeOti5vAdNdlXNzOVq2TUcDAqUtz+nZjzooWp9dVIii1vmRmtxQ==";
      };
      x86_64-darwin = {
        url = "https://registry.npmjs.org/@opencode/cli-darwin-x64/-/cli-darwin-x64-${version}.tgz";
        hash = "sha512-S0xZUoecmavwyGjCllUiG3WuHq3aEizZKnMrjSCO0UL3og6uu181GjLW+eATLhQaWv5IsHnYgW2G8vuX3cCg8g==";
      };
      aarch64-darwin = {
        url = "https://registry.npmjs.org/@opencode/cli-darwin-arm64/-/cli-darwin-arm64-${version}.tgz";
        hash = "sha512-OYH2U6f+lweAdYPhvZ9Ls96BFqijvWMii/Mx5lkjX2oLiFY5EQ2GNOSUgDoM3pnBUSijML0/Fs9beuZ9yXu7KA==";
      };
    }
    .${system} or (throw "Unsupported system: ${system}");
in
stdenvNoCC.mkDerivation {
  pname = "opencode";
  inherit version;

  src = fetchurl {
    inherit (platformSrc) url hash;
  };

  sourceRoot = "package";

  nativeBuildInputs = lib.optionals isLinux [ autoPatchelfHook ];
  buildInputs = lib.optionals isLinux [ stdenv.cc.cc.lib ];
  dontStrip = true;

  installPhase = ''
    mkdir -p $out/bin
    install -m755 bin/opencode $out/bin/opencode
  '';

  meta = with lib; {
    description = "OpenCode native CLI";
    homepage = "https://opencode.ai";
    license = licenses.mit;
    sourceProvenance = [ binaryNativeCode ];
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "x86_64-darwin"
      "aarch64-darwin"
    ];
    mainProgram = "opencode";
  };
}
