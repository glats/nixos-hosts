{
  config,
  lib,
  pkgs,
  ...
}:

let
  workEnabled = config.home.workProfile.enable or false;
in
{
  options.home.github.defaultAccount = lib.mkOption {
    type = lib.types.str;
    default = if pkgs.stdenv.hostPlatform.isDarwin && workEnabled then "" else "glats";
    description = ''
      Existing github.com `gh` login selected as the active account
      after Home Manager activation. Defaults to the personal account
      (`glats`) unless `home.workProfile.enable` is set on a Darwin host,
      in which case an empty account selects the work account from
      `home.github.defaultAccountFile`.

      This option is a host policy, not an authentication option. It
      only changes the active marker via `gh auth switch`; the
      `users:` map in `~/.config/gh/hosts.yml` and the keyring-backed
      tokens remain managed by `gh` and the user.

      Account selection is best-effort: activation continues with a warning
      if the command fails or exceeds five seconds, with a two-second
      forced-termination grace period. On Linux, activation only attempts the
      switch when a user session bus exists (so boot-time activation never
      waits on a locked keyring). The Linux user service attempts the switch
      once and retries at most five times, waiting 60 seconds after each
      failure before retrying. If the retries are exhausted, you can still
      run `gh auth switch` manually after unlocking the keyring.

      Example per-host override:
        { home.github.defaultAccount = "glats"; }
    '';
  };

  options.home.github.defaultAccountFile = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default =
      if pkgs.stdenv.hostPlatform.isDarwin && workEnabled && config.home.github.defaultAccount == "" then
        config.sops.secrets."github/work_account".path
      else
        null;
    description = ''
      Runtime file containing an existing GitHub CLI login. When set, this
      takes precedence over defaultAccount. Missing or empty files follow
      the same warning and retry policy as an unavailable account switch.
    '';
  };

  config =
    let
      account = config.home.github.defaultAccount;
      accountFile = config.home.github.defaultAccountFile;
      isLinux = pkgs.stdenv.hostPlatform.isLinux;
      switchAccount = onFailure: ''
        if ${
          if accountFile == null then
            "account=${lib.escapeShellArg account}"
          else
            ''account=$(${pkgs.coreutils}/bin/cat ${lib.escapeShellArg accountFile} 2>/dev/null) && [ -n "$account" ]''
        }; then
        if [ -f "$HOME/.config/gh/hosts.yml" ] \
           && grep -qE "^[[:space:]]+$account:" "$HOME/.config/gh/hosts.yml"; then
          if ! ${pkgs.coreutils}/bin/timeout --signal=TERM --kill-after=2s 5s \
            ${pkgs.gh}/bin/gh auth switch --hostname github.com --user "$account" >/dev/null 2>&1; then
            ${onFailure}
          fi
        fi
        else
          ${onFailure}
        fi
      '';
      warn = ''echo "Warning: GitHub default account selection failed or timed out; continuing activation. Select the account manually after unlocking the keyring." >&2'';
      sessionGuard = ''
        if [ -e "''${XDG_RUNTIME_DIR:-/run/user/$(${pkgs.coreutils}/bin/id -u)}/bus" ]; then
      '';
    in
    {
      home.activation.ghDefaultAccount = lib.hm.dag.entryAfter [ "writeBoundary" "sops-nix" ] (
        if isLinux then sessionGuard + switchAccount warn + "fi\n" else switchAccount warn
      );
    }
    // {
      systemd.user.services.gh-default-account = lib.mkIf isLinux {
        Unit = {
          Description = "Select the default GitHub CLI account once the keyring is available";
          StartLimitIntervalSec = "infinity";
          StartLimitBurst = 6;
        };
        Service = {
          Type = "oneshot";
          ExecStart = "${pkgs.writeShellScript "gh-default-account" (switchAccount "exit 1")}";
          Restart = "on-failure";
          RestartSec = "60s";
        };
        Install.WantedBy = [ "default.target" ];
      };
    };
}
