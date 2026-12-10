{
  lib,
  stdenvNoCC,
  impeccable-src,
}:

stdenvNoCC.mkDerivation {
  pname = "impeccable-assets";
  version = impeccable-src.rev or "unstable";

  src = impeccable-src;

  installPhase = ''
    mkdir -p "$out/share/impeccable/skills" "$out/share/impeccable/commands"
    cp -r "$src/.agents/skills/impeccable" "$out/share/impeccable/skills/"
    chmod -R u+w "$out/share/impeccable"
    rm -f "$out/share/impeccable/skills/impeccable/scripts/impeccable" \
          "$out/share/impeccable/skills/impeccable/scripts/impeccable.cmd"
    sed -E '/^(agent|subtask):/d' "$src/.opencode/commands/impeccable.md" \
      > "$out/share/impeccable/commands/impeccable.md"
  '';

  meta = with lib; {
    description = "Impeccable UI/UX critique and design craft skill";
    homepage = "https://github.com/pbakaus/impeccable";
    license = licenses.asl20;
    platforms = platforms.all;
  };
}
