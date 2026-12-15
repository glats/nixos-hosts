{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.home.xrdp.superPaste;
  superPaste = pkgs.writeShellApplication {
    name = "xrdp-super-paste";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.xdotool
      pkgs.xprop
    ];
    text = ''
      sleep 0.08

      wid="$(xdotool getactivewindow 2>/dev/null || true)"
      if [ -z "$wid" ]; then
        exit 0
      fi

      wm_class="$(xprop -id "$wid" WM_CLASS 2>/dev/null || true)"
      if printf '%s\n' "$wm_class" | grep -qiE 'ghostty|kitty|alacritty|mate-terminal|konsole|gnome-terminal|xterm|uxterm|urxvt|"rxvt"|wezterm|"foot"|tilix|terminator|xfce4-terminal|st-256color|"st"'; then
        exec xdotool key --clearmodifiers ctrl+shift+v
      fi

      exec xdotool key --clearmodifiers ctrl+v
    '';
  };
in
{
  options.home.xrdp.superPaste.enable =
    lib.mkEnableOption "translate Super+V to Ctrl+V or Ctrl+Shift+V over XRDP";

  config = lib.mkIf cfg.enable {
    xdg.configFile."sxhkd/xrdp-super-paste.conf".text = ''
      super + v
          ${lib.getExe superPaste}
    '';

    systemd.user.services.xrdp-super-paste = {
      Unit = {
        Description = "Translate Super+V to smart Ctrl+V or Ctrl+Shift+V paste over XRDP";
        After = [ "graphical-session.target" ];
        PartOf = [ "graphical-session.target" ];
        ConditionEnvironment = "DISPLAY";
      };
      Service = {
        Environment = [ "SXHKD_SHELL=${pkgs.bash}/bin/sh" ];
        ExecStart = "${pkgs.sxhkd}/bin/sxhkd -c ${config.xdg.configHome}/sxhkd/xrdp-super-paste.conf";
        Restart = "on-failure";
        RestartSec = 2;
      };
      Install = {
        WantedBy = [ "graphical-session.target" ];
      };
    };
  };
}
