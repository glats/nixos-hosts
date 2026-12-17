{
  pkgs,
  hex,
  settingsPath,
}:
pkgs.writeShellApplication {
  name = "hex-apply-lowercase";
  runtimeInputs = [ pkgs.jq ];
  text = ''
    hex=${pkgs.lib.escapeShellArg hex}
    settings=${pkgs.lib.escapeShellArg settingsPath}
    if [[ ! -x "$hex" ]]; then
      printf 'Hex lowercase: executable not found: %s\n' "$hex" >&2
      exit 0
    fi
    if [[ -f "$settings" ]]; then
      payload=$(jq -ec '
        (.dictation_processing.default_mode // {})
        | .transformations = ((.transformations // []) | map(select(. != "lowercase")) + ["lowercase"])
        | {"dictation_processing.default_mode": .}
      ' "$settings")
    else
      payload='{"dictation_processing.default_mode":{"transformations":["lowercase"]}}'
    fi
    printf '%s\n' "$payload" | "$hex" settings apply -
  '';
}
