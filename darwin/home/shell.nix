{
  config,
  pkgs,
  lib,
  primaryUser,
  ...
}:
let
  teamsToken = config.sops.secrets."opencode/rusty_teams_mcp_token" or null;
in
{
  home.packages = [
    pkgs.nixos-scripts
  ];

  programs.zsh = {
    enable = true;
    enableCompletion = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;

    prezto = {
      enable = true;
      pmodules = [
        "environment"
        "terminal"
        "editor"
        "history"
        "directory"
        "spectrum"
        "utility"
        "completion"
        "history-substring-search"
        "ssh"
        "syntax-highlighting"
        "git"
        "fasd"
        "autosuggestions"
      ];
    };

    shellAliases = {
      spf = "superfile";
    };

    sessionVariables = {
      SOPS_AGE_KEY_FILE = "$HOME/.config/sops/age/keys.txt";
    };

    initContent = lib.mkAfter ''
      # Activate mise (tool version manager) for zsh so shims resolve.
      MISE_BIN="${pkgs.mise}/bin/mise"
      if [ ! -x "$MISE_BIN" ] && command -v mise >/dev/null 2>&1; then
        MISE_BIN="$(command -v mise)"
      fi
      if [ -x "$MISE_BIN" ]; then
        export PATH="$HOME/.local/share/mise/shims:$PATH"
        eval "$("$MISE_BIN" activate zsh)"
      fi

      ${lib.optionalString (teamsToken != null) (
        let
          tokenPath = lib.escapeShellArg teamsToken.path;
        in
        ''
          if [ -r ${tokenPath} ] && [ -s ${tokenPath} ]; then
            export RUSTY_TEAMS_MCP_TOKEN="$(< ${tokenPath})"
          fi
        ''
      )}

      COLIMA_SOCKET="$HOME/.colima/default/docker.sock"
      if [ -S "$COLIMA_SOCKET" ]; then
        export DOCKER_HOST="unix://$COLIMA_SOCKET"
        export TESTCONTAINERS_DOCKER_SOCKET_OVERRIDE="$COLIMA_SOCKET"
        export DOCKER_CONTEXT=colima
        export TESTCONTAINERS_RYUK_DISABLED=true
      fi

      # Prezto options
      zstyle ':prezto:*:*' color 'yes'
      zstyle ':prezto:module:editor' key-bindings 'emacs'
      zstyle ':prezto:module:terminal' auto-title 'yes'

      # NOTE: no `mise install` / `mise reshim` here — mise reshim runs
      # automatically on tool install/update/remove, and per-shell invocations
      # cost ~150ms of startup each.

      path=(
        /etc/profiles/per-user/${primaryUser}/bin
        /run/current-system/sw/bin
        /nix/var/nix/profiles/default/bin
        $HOME/.nix-profile/bin
        $HOME/.local/share/mise/shims
        ''${path[@]}
      )
      export PATH
    '';
  };
}
