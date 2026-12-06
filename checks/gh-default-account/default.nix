{ pkgs }:
let
  fakeGh = pkgs.writeShellScriptBin "gh" ''
    printf '%s\n' "$@" > "$GH_TEST_LOG"
    case "$GH_TEST_MODE" in
      success) printf '%s\n' "$6" > "$HOME/selected-account" ;;
      failure) echo 'private backend error' >&2; exit 1 ;;
      hang) trap "" TERM; while :; do sleep 1; done ;;
    esac
  '';
  lib = pkgs.lib;
  evaluated = lib.evalModules {
    specialArgs = {
      pkgs = pkgs // {
        gh = fakeGh;
      };
      lib = lib // {
        hm.dag.entryAfter = _: text: text;
      };
    };
    modules = [
      ../../shared/gh-default-account.nix
      {
        options.home.activation = lib.mkOption { type = lib.types.attrs; };
        options.systemd.user.services = lib.mkOption { type = lib.types.attrsOf lib.types.attrs; };
        config.home.github.defaultAccount = "glats";
        config.home.github.defaultAccountFile = null;
      }
    ];
  };
  service = evaluated.config.systemd.user.services.gh-default-account;
  script = pkgs.writeShellScript "test-gh-default-account" evaluated.config.home.activation.ghDefaultAccount;
in
assert
  !pkgs.stdenv.hostPlatform.isLinux
  || lib.assertMsg (
    (service.Unit.StartLimitIntervalSec or null) == "infinity"
    && (service.Unit.StartLimitBurst or null) == 6
    && service.Service.Type == "oneshot"
    && service.Service.Restart == "on-failure"
    && service.Service.RestartSec == "60s"
    && service.Install.WantedBy == [ "default.target" ]
  ) "gh-default-account.service must allow one start and at most five 60-second failure retries.";
pkgs.runCommand "gh-default-account-check" { } ''
  ${pkgs.bash}/bin/bash ${./test.sh} ${script} ${pkgs.coreutils}/bin/timeout ${pkgs.bash}/bin/bash ${
    if pkgs.stdenv.hostPlatform.isLinux then "linux" else ""
  }
  touch $out
''
