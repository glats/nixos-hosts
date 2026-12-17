{
  lib,
  pkgs,
  ...
}:

let
  probe = "${lib.getExe' pkgs.systemd "busctl"} --user call org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop org.freedesktop.DBus.Properties Get ss org.freedesktop.portal.GlobalShortcuts version";
  script = pkgs.writeShellApplication {
    name = "portal-globalshortcuts-fix";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.systemd
    ];
    text = ''
      wayland_display=""
      for _ in $(seq 60); do
        wayland_display="$(systemctl --user show-environment | sed -n 's/^WAYLAND_DISPLAY=//p')"
        if [ -n "$wayland_display" ]; then
          break
        fi
        sleep 1
      done
      if [ -z "$wayland_display" ]; then
        exit 0
      fi
      export WAYLAND_DISPLAY="$wayland_display"

      if ${probe} >/dev/null 2>&1; then
        exit 0
      fi

      systemctl --user start xdg-desktop-portal-hyprland.service
      systemctl --user restart xdg-desktop-portal.service

      ${probe} >/dev/null 2>&1
    '';
  };
in
{
  systemd.user.services.portal-globalshortcuts-fix = {
    Unit = {
      Description = "Restore missing portal GlobalShortcuts interface after session start";
      After = [ "graphical-session-pre.target" ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      Type = "simple";
      ExecStart = lib.getExe script;
    };
    Install = {
      WantedBy = [ "graphical-session.target" ];
    };
  };
}
