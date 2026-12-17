{ config, lib, ... }:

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

  unitArgs = entry: map (unit: "${unit}.service") entry.units;

  actionsFor = entry: [
    {
      title = "Start ${entry.title}";
      exec = entry.ctl ++ [ "start" ] ++ unitArgs entry;
      timeout = 300;
    }
    {
      title = "Stop ${entry.title}";
      exec = entry.ctl ++ [ "stop" ] ++ unitArgs entry;
      timeout = 300;
    }
    {
      title = "Status ${entry.title}";
      exec =
        entry.ctl
        ++ [
          "show"
          "--no-pager"
          "-p"
          "Id"
          "-p"
          "ActiveState"
          "-p"
          "SubState"
          "-p"
          "MemoryCurrent"
        ]
        ++ unitArgs entry;
    }
  ];
in
{
  systemd.services =
    lib.genAttrs (lib.concatMap (entry: entry.units) (lib.filter (entry: !entry.user) entries))
      (_: {
        wantedBy = lib.mkForce [ ];
      });

  services.olivetin.settings = {
    actions = lib.concatMap actionsFor entries;
    dashboards = [
      {
        title = "On-demand services";
        contents = map (entry: {
          inherit (entry) title;
          type = "fieldset";
          contents = map (action: { inherit (action) title; }) (actionsFor entry);
        }) entries;
      }
    ];
  };
}
