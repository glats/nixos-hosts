{
  lib,
  stdenvNoCC,
  anthropic-skills-src,
}:

stdenvNoCC.mkDerivation {
  pname = "frontend-design-assets";
  version = anthropic-skills-src.rev or "unstable";

  src = anthropic-skills-src;

  installPhase = ''
    mkdir -p "$out/share/frontend-design/skills"
    cp -r "$src/skills/frontend-design" "$out/share/frontend-design/skills/"
  '';

  meta = with lib; {
    description = "Anthropic frontend-design agent skill";
    homepage = "https://github.com/anthropics/skills";
    license = licenses.asl20;
    platforms = platforms.all;
  };
}
