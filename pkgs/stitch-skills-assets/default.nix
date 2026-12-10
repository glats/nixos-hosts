{
  lib,
  stdenvNoCC,
  stitch-skills-src,
}:

stdenvNoCC.mkDerivation {
  pname = "stitch-skills-assets";
  version = stitch-skills-src.rev or "unstable";

  src = stitch-skills-src;

  installPhase = ''
    mkdir -p "$out/share/stitch-skills/skills"
    for plugin_dir in "$src"/plugins/*/skills/*; do
      [ -d "$plugin_dir" ] || continue
      cp -r "$plugin_dir" "$out/share/stitch-skills/skills/"
    done
    chmod -R u+w "$out/share/stitch-skills/skills"
    for skill_file in "$out"/share/stitch-skills/skills/*/SKILL.md; do
      sed -i -E 's/^name:[[:space:]]*stitch::/name: /' "$skill_file"
    done
  '';

  meta = with lib; {
    description = "Google Labs Stitch design and build agent skills";
    homepage = "https://github.com/google-labs-code/stitch-skills";
    license = licenses.asl20;
    platforms = platforms.all;
  };
}
