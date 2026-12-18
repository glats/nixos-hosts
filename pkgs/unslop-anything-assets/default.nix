{
  lib,
  stdenvNoCC,
  unslop-anything-src,
}:

stdenvNoCC.mkDerivation {
  pname = "unslop-anything-assets";
  version = unslop-anything-src.rev or "unstable";

  src = unslop-anything-src;

  installPhase = ''
    mkdir -p "$out/share/unslop-anything/skills"
    cp -r skills/unslop-anything "$out/share/unslop-anything/skills/"
    # CLI scripts are in skills/unslop-anything/scripts/ and referenced by the skill
    mkdir -p "$out/share/unslop-anything/scripts"
    cp -r skills/unslop-anything/scripts "$out/share/unslop-anything/scripts/"
  '';

  meta = with lib; {
    description = "Unslop Anything agent skill: 57-rule detector + treatment for mobile & web";
    homepage = "https://github.com/erkamyaman/unslop-anything";
    license = licenses.mit;
    platforms = platforms.all;
  };
}
