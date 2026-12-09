{ inputs }:

let
  baseModules = import ../../../linux/home/shared-modules.nix { inherit inputs; };
in
baseModules
++ [
  ../../../linux/home/remote-desktop.nix

  ../../../linux/home/suites/mate/default.nix
  ./hexchat.nix
  ../../../linux/home/conky.nix
  ../../../linux/home/openfang.nix
  ../../../linux/home/gastown-native.nix
  ../../../linux/home/webcam.nix

  (
    { pkgs, ... }:
    {
      home.opencode.activeProviderName = "anthropic-openai";
      home.gastown.towns.maquilinux = {
        autostart = false;
        repo = "/home/glats/Project/maquilinux";
        doltPort = 45902;
        maxPolecats = 2;
        checks = [
          "USER=agent bats tests/*.bats"
          "for f in mql scripts/*.sh lib/*.sh; do [ -f \"$f\" ] && { bash -n \"$f\" || exit 1; }; done"
        ];
      };
      home.gastown.towns.reimbursement = {
        autostart = false;
        repo = "/home/glats/Project/reimbursement-web";
        doltPort = 45912;
        maxPolecats = 2;
        checks = [ "sh scripts/check" ];
        toolchain = [ pkgs.go ];
        protect = [
          "AGENTS.md"
          "README.md"
          "docs/provenance.md"
          "Makefile"
          ".golangci.yml"
          "scripts/check"
          "scripts/test-check.sh"
          "scripts/test-check-contracts.sh"
          "internal/architecture/boundaries_test.go"
        ];
      };
      home.omp.enable = true;
      home.omp.environment.PI_NO_SYNC_OUTPUT = "1";
      home.ghostty.xrdp-optimized = true;
    }
  )

  ({ config, ... }: {
    home.file."Guacamole".source = config.lib.file.mkOutOfStoreSymlink "/srv/glats/guacamole/drive";
  })
]
