{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.xrdp-custom;

  xorgConfNoGlamor = pkgs.runCommand "xorgxrdp-no-glamor.conf" { } ''
    cp ${pkgs.xrdp.xorgxrdp}/etc/X11/xrdp/xorg.conf $out
    sed -i 's|"/dev/dri/renderD128"|"/dev/dri/renderDxxx"|' $out
  '';

  xrdpMateSession =
    pkgs.runCommand "xrdp-mate-session"
      {
        script = pkgs.replaceVars ./xrdp-session.sh {
          inherit (pkgs) dbus systemd xset;
          "mate-session-manager" = pkgs.mate-session-manager;
        };
      }
      ''
        cp "$script" "$out"
        chmod +x "$out"
      '';
in

{
  options.services.xrdp-custom = {
    enable = lib.mkEnableOption "XRDP remote desktop with MATE session" // {
      default = true;
    };
    disableGlamor = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Disable glamor/EGL in xorgxrdp by pointing DRMDevice to a nonexistent render node, falling back to software rendering. Works around a black framebuffer on hybrid-GPU hosts where logind denies the DRM devices.";
    };
  };

  config = lib.mkIf config.services.xrdp-custom.enable {
    security.rtkit.enable = lib.mkDefault true;
    services.pulseaudio.enable = lib.mkDefault false;
    services.pipewire = {
      enable = lib.mkDefault true;
      alsa.enable = lib.mkDefault true;
      pulse.enable = lib.mkDefault true;
    };

    services.xserver = {
      enable = true;
      updateDbusEnvironment = true;
      desktopManager.mate.enable = true;
      displayManager.lightdm.enable = false;
    };

    services.xrdp = {
      enable = true;
      defaultWindowManager = "${xrdpMateSession}";
      extraConfDirCommands = ''
        substituteInPlace "$out/xrdp.ini" \
          --replace-fail EnableSyslog=false EnableSyslog=true
        sed -i \
          -e '/^\[Logging\]/,/^\[/{s/^LogLevel=.*/LogLevel=DEBUG/;s/^#EnableConsole=.*/EnableConsole=true/;s/^#ConsoleLevel=.*/ConsoleLevel=DEBUG/}' \
          $out/xrdp.ini $out/sesman.ini
        substituteInPlace $out/xrdp.ini \
          --replace-fail "security_layer=negotiate" "security_layer=tls" \
          --replace-fail "crypt_level=high" "crypt_level=medium"
        sed -i \
          -e '/^\[ChansrvLogging\]/,/^\[/s/^LogLevel=.*/LogLevel=DEBUG/' \
          $out/sesman.ini
        ${lib.optionalString cfg.disableGlamor ''
          sed -i 's|param=.*/etc/X11/xrdp/xorg.conf|param=${xorgConfNoGlamor}|' $out/sesman.ini
        ''}
      '';
    };

    environment.systemPackages = with pkgs; [
      mate-polkit
      xset
      zenity
    ];

    systemd.user.targets.xrdp-mate-session = {
      description = "XRDP MATE graphical session";
      bindsTo = [ "graphical-session.target" ];
      wants = [ "graphical-session-pre.target" ];
      after = [ "graphical-session-pre.target" ];
    };
  };
}
