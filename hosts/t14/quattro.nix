_: {
  omarchy.quattro.enable = true;
  security.pam.services.omarchy-lock-password = { };
  omarchy.quattro.shell = {
    enable = true;
    settings = {
      version = 1;
      bar = {
        id = "omarchy.bar";
        position = "top";
        transparent = false;
        centerAnchor = "omarchy.clock";
        layout = {
          left = [
            { id = "omarchy.menu"; }
            { id = "omarchy.workspaces"; }
          ];
          center = [
            {
              id = "omarchy.indicators";
              items = [
                "ScreenRecording"
                "NightLight"
                "Dnd"
                "StayAwake"
              ];
            }
            {
              id = "omarchy.clock";
              format = "dddd HH:mm";
            }
            { id = "omarchy.weather"; }
          ];
          right = [
            { id = "omarchy.media"; }
            { id = "omarchy.tray"; }
            { id = "omarchy.audio"; }
            { id = "omarchy.bluetooth"; }
            { id = "omarchy.network"; }
            { id = "omarchy.power"; }
            { id = "omarchy.keyboard-layout"; }
          ];
        };
      };
      idle = {
        screensaver = 150;
        lock = 151;
      };
      disabledPlugins = [
        "omarchy.nightlight"
        "omarchy.agents"
        "omarchy.monitor"
        "omarchy.tailscale"
        "omarchy.dropbox"
        "omarchy.speedtest"
        "omarchy.disk-speedtest"
        "omarchy.wifiqr"
      ];
      plugins = [ ];
    };
  };
}
