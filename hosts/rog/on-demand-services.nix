{
  config,
  lib,
  pkgs,
  ...
}:

let
  systemctl = "${config.systemd.package}/bin/systemctl";

  systemEntry = title: units: {
    inherit title units;
    ctl = [ systemctl ];
    user = false;
  };

  userEntry = title: units: {
    inherit title units;
    ctl = [
      systemctl
      "--user"
    ];
    user = true;
  };

  entries = [
    (systemEntry "Jellyfin" [ "docker-jellyfin" ])
    (systemEntry "RomM" [
      "docker-romm"
      "docker-romm-db"
    ])
    (systemEntry "FileShelter" [ "docker-fileshelter" ])
    (systemEntry "Gonic" [ "gonic" ])
    (systemEntry "code-server" [ "code-server" ])
    (systemEntry "qBittorrent" [ "qbittorrent" ])
    (systemEntry "Arr stack" [
      "flaresolverr"
      "prowlarr"
      "radarr"
      "sonarr"
      "bazarr"
    ])
    (userEntry "OpenFang" [ "openfang" ])
  ];

  entityFile = "/run/olivetin/entities/services.json";

  ctlLine = entry: lib.concatStringsSep " " entry.ctl;

  unitLine = entry: lib.concatStringsSep " " (map (unit: "${unit}.service") entry.units);

  entityLine = entry: ''
    state=$(${ctlLine entry} is-active ${builtins.head entry.units}.service || true)
    jq -nc --arg title ${lib.escapeShellArg entry.title} \
      --arg units ${lib.escapeShellArg (unitLine entry)} \
      --arg ctl ${lib.escapeShellArg (ctlLine entry)} \
      --arg state "$state" \
      '{title: $title, units: $units, ctl: $ctl, state: (if $state == "active" then "🟢 Running" elif $state == "activating" then "🟡 Starting" elif $state == "failed" then "🔴 Failed" else "⚪ Stopped" end)}'
  '';

  refreshCommand = ''
    {
    ${lib.concatMapStrings entityLine entries}
    } > ${entityFile}
  '';

  refreshTitle = "Refresh service states";
in
{
  systemd.services = {
    olivetin.preStart = ''
      mkdir -p ${builtins.dirOf entityFile}
      : > ${entityFile}
    '';
  }
  // lib.genAttrs (lib.concatMap (entry: entry.units) (lib.filter (entry: !entry.user) entries)) (_: {
    wantedBy = lib.mkForce [ ];
  });

  services.olivetin = {
    path = [
      pkgs.jq
      config.systemd.package
    ];

    settings = {
      actions = [
        {
          title = "Start {{ svc.title }}";
          entity = "svc";
          icon = "&#9654;&#65039;";
          shell = "{{ svc.ctl }} start {{ svc.units }}";
          timeout = 300;
          triggers = [ refreshTitle ];
        }
        {
          title = "Stop {{ svc.title }}";
          entity = "svc";
          icon = "&#9209;&#65039;";
          shell = "{{ svc.ctl }} stop {{ svc.units }}";
          timeout = 300;
          triggers = [ refreshTitle ];
        }
        {
          title = refreshTitle;
          hidden = true;
          acls = [ "scheduler" ];
          execOnStartup = true;
          timeout = 15;
          execOnCron = [ "* * * * *" ];
          shell = refreshCommand;
        }
      ];

      entities = [
        {
          name = "svc";
          file = entityFile;
        }
      ];

      dashboards = [
        {
          title = "Services";
          contents = [
            {
              title = "{{ svc.title }}";
              type = "fieldset";
              entity = "svc";
              contents = [
                {
                  title = "{{ svc.state }}";
                  type = "display";
                }
                { title = "Start {{ svc.title }}"; }
                { title = "Stop {{ svc.title }}"; }
              ];
            }
          ];
        }
      ];
    };
  };
}
