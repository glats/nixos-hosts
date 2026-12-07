{
  pkgs,
  self,
}:
let
  result = import ./probe.nix { inherit self; };
  manifest = pkgs.writeText "opencode-extra-options-manifest.json" (builtins.toJSON result);
in
pkgs.runCommand "opencode-extra-options-check"
  {
    nativeBuildInputs = [ pkgs.python3 ];
  }
  ''
    OPENCODE_EXTRA_OPTIONS_MANIFEST=${manifest} python3 ${./test.py}
    touch $out
  ''
