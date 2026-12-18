{
  lib,
  stdenvNoCC,
  unslop-src,
}:

stdenvNoCC.mkDerivation {
  pname = "unslop-assets";
  version = unslop-src.rev or "unstable";

  src = unslop-src;

  installPhase = ''
    mkdir -p "$out/share/unslop/skills"
    cp -r skills/unslop "$out/share/unslop/skills/"
  '';

  meta = with lib; {
    description = "Unslop agent skill: redline pass for AI-looking UI";
    homepage = "https://github.com/heydamir/unslop";
    license = licenses.ccBy40;
    platforms = platforms.all;
  };
}
