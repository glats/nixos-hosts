{
  lib,
  stdenvNoCC,
  socratic-tutor-src,
}:

stdenvNoCC.mkDerivation {
  pname = "socratic-tutor-assets";
  version = socratic-tutor-src.rev or "unstable";

  src = socratic-tutor-src;

  installPhase = ''
    mkdir -p $out/share/socratic-tutor/skills
    cp -r $src/socratic-tutor $out/share/socratic-tutor/skills/
  '';

  meta = {
    description = "Jane Street Socratic tutoring skill";
    homepage = "https://github.com/janestreet/agent_skills";
    platforms = lib.platforms.all;
  };
}
