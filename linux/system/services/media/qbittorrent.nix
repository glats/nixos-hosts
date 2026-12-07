{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.my.qbittorrent.searchPlugins;
  prowlarrEnabled = cfg.prowlarr.apiKeyFile != null;

  managedFilenames =
    map (engine: "${engine}.py") cfg.officialEngines
    ++ map (name: "${name}.py") (builtins.attrNames cfg.extraPlugins)
    ++ lib.optionals prowlarrEnabled [
      "prowlarr.py"
      "prowlarr.png"
      "prowlarr.json"
    ];

  managedPluginsList = pkgs.writeText "qbittorrent-managed-plugins.txt" (
    lib.concatStringsSep "\n" (lib.sort builtins.lessThan managedFilenames) + "\n"
  );

  managedPluginsDir = pkgs.runCommand "qbittorrent-managed-search-plugins" { } (
    ''
      mkdir -p "$out"
    ''
    + lib.concatMapStringsSep "\n" (
      engine:
      ''cp "${inputs.qbittorrent-search-plugins-src}/nova3/engines/${engine}.py" "$out/${engine}.py"''
    ) cfg.officialEngines
    + "\n"
    + lib.concatStringsSep "\n" (
      lib.mapAttrsToList (name: src: ''cp "${src}" "$out/${name}.py"'') cfg.extraPlugins
    )
    + "\n"
    + lib.optionalString prowlarrEnabled ''
      cp "${inputs.prowlarr-qbt-plugin-src}/prowlarr.py" "$out/prowlarr.py"
      cp "${inputs.prowlarr-qbt-plugin-src}/prowlarr.png" "$out/prowlarr.png"
    ''
    + ''

      cp "${managedPluginsList}" "$out/.managed-plugins"
    ''
  );

  syncScript = pkgs.writeShellScript "sync-qbittorrent-search-plugins" ''
    set -euo pipefail

    engines_dir="''${ENGINES_DIR:-${config.services.qbittorrent.profileDir}/qBittorrent/data/nova3/engines}"
    skip_chown="''${SKIP_CHOWN:-0}"

    if [ "$skip_chown" = "1" ]; then
      ${pkgs.coreutils}/bin/install -d -m 0775 "$engines_dir"
    else
      ${pkgs.coreutils}/bin/install -d -m 0775 -o qbittorrent -g media "$engines_dir"
    fi

    if [ -f "$engines_dir/.managed-plugins" ]; then
      while IFS= read -r old_file; do
        [ -n "$old_file" ] || continue
        if ! ${pkgs.gnugrep}/bin/grep -Fxq "$old_file" "${managedPluginsDir}/.managed-plugins"; then
          ${pkgs.coreutils}/bin/rm -f -- "$engines_dir/$old_file"
        fi
      done < "$engines_dir/.managed-plugins"
    fi

    for src_file in "${managedPluginsDir}"/*.py "${managedPluginsDir}"/*.png; do
      [ -e "$src_file" ] || continue
      base_name=$(${pkgs.coreutils}/bin/basename "$src_file")
      if [ "$skip_chown" = "1" ]; then
        ${pkgs.coreutils}/bin/install -m 0644 "$src_file" "$engines_dir/$base_name"
      else
        ${pkgs.coreutils}/bin/install -m 0644 -o qbittorrent -g media "$src_file" "$engines_dir/$base_name"
      fi
    done

    ${lib.optionalString prowlarrEnabled ''
      api_key=$(${pkgs.coreutils}/bin/tr -d '\r\n' < "${cfg.prowlarr.apiKeyFile}")
      if [ -z "$api_key" ]; then
        echo "Prowlarr API key file is empty: ${cfg.prowlarr.apiKeyFile}" >&2
        exit 1
      fi

      tmp_json="$engines_dir/prowlarr.json.tmp"
      ${pkgs.jq}/bin/jq -n \
        --arg url "${cfg.prowlarr.url}" \
        --arg api_key "$api_key" \
        --argjson multithreaded ${lib.boolToString cfg.prowlarr.multithreaded} \
        --argjson thread_count ${toString cfg.prowlarr.threadCount} \
        --argjson timeout_seconds ${toString cfg.prowlarr.timeoutSeconds} \
        --argjson filter_usenet ${lib.boolToString cfg.prowlarr.filterUsenet} \
        --argjson tracker_first ${lib.boolToString cfg.prowlarr.trackerFirst} \
        --argjson show_flags ${lib.boolToString cfg.prowlarr.showFlags} \
        --arg flags_position "${cfg.prowlarr.flagsPosition}" \
        '{
          url: $url,
          api_key: $api_key,
          multithreaded: $multithreaded,
          thread_count: $thread_count,
          timeout_seconds: $timeout_seconds,
          filter_usenet: $filter_usenet,
          tracker_first: $tracker_first,
          show_flags: $show_flags,
          flags_position: $flags_position
        }' > "$tmp_json"

      ${pkgs.coreutils}/bin/chmod 0600 "$tmp_json"
      if [ "$skip_chown" != "1" ]; then
        ${pkgs.coreutils}/bin/chown qbittorrent:qbittorrent "$tmp_json"
      fi
      ${pkgs.coreutils}/bin/mv -f "$tmp_json" "$engines_dir/prowlarr.json"
    ''}

    if [ "$skip_chown" = "1" ]; then
      ${pkgs.coreutils}/bin/install -m 0644 "${managedPluginsDir}/.managed-plugins" "$engines_dir/.managed-plugins"
    else
      ${pkgs.coreutils}/bin/install -m 0644 -o qbittorrent -g media "${managedPluginsDir}/.managed-plugins" "$engines_dir/.managed-plugins"
    fi
  '';
in
{
  options.my.qbittorrent.searchPlugins = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to declaratively manage qBittorrent search plugins.";
    };

    officialEngines = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "piratebay"
        "torrentscsv"
      ];
      description = "Official engine module names from qbittorrent/search-plugins to install.";
    };

    extraPlugins = lib.mkOption {
      type = lib.types.attrsOf lib.types.path;
      default = {
        internetarchive = pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/OyunErbabi/qBittorrent-Internet-Archive-Search-Plugin/3aa532ebdb4692ee3bd34340dc82923b6ad0f182/internetarchive.py";
          hash = "sha256-PhljB4za9fhxkRNCFXHMR5QLonHdjwt/3ZbYKM/KMo0=";
        };
        bitsearch = pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/BurningMop/qBittorrent-Search-Plugins/2b67ecd620d17a0e96805fca1fb1d350b0801da6/bitsearch.py";
          hash = "sha256-IbhW8C68woSXoCBTnoDTR9XfW24taZfULLX52QqyqJU=";
        };
        snowfl = pkgs.fetchurl {
          url = "https://github.com/ChocoTonic/snowfl/releases/download/v2.1/snowfl.py";
          hash = "sha256-WOF+QVkN02LL7g8Uj4lrK3K8q6YZz9XZ2jZz2+jGlCw=";
        };
        rutor = pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/imDMG/qBt_SE/a53fe22e8810c65a45cde8ccf4b61fa2647bf7e2/engines/rutor.py";
          hash = "sha256-HPnFwwKtje++bduQvL31bMkFtJUXuSM2GLD1olKEWRM=";
        };
        nyaasi = pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/MadeOfMagicAndWires/qBit-plugins/f84b6cb5efe38f60f9d64c718392fd2ae41383a3/engines/nyaasi.py";
          hash = "sha256-izjet9IthsPWQwDNWNVYECYOphuWsP1VLDdIIB3kTkY=";
        };
        fitgirl_repacks = pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/afalvarezsite/qbtFitGirl-search/23f997e2904837b8ebdef0d2306b3cfd94d13820/fitgirl_repacks.py";
          hash = "sha256-Y8Nl2n2RvEXwqG/nH5m5s/llvmS4k+u0A3jZd1IP2yY=";
        };
        jackettless = pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/gusperroni/jackettless/7de0d1a5db27310b2b6bc32861c7677f504702d0/jackettless.py";
          hash = "sha256-9BEJafBV6DqJznipwQqqxq0f1RlHuAKVO2Yqjw4ANMc=";
        };
        yts = pkgs.fetchurl {
          url = "https://codeberg.org/lazulyra/qbit-plugins/raw/commit/2537f6ddeeea10a8580c1ff0a49769941c5edc38/yts/yts.py";
          hash = "sha256-ywZjGbX2CSYhsh3rxDA9k3us0r2u9kPxdApRYUXL+54=";
        };
        animetosho = pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/Phlexis96/qBitTorrent-animetosho-search-plugin/beaf4808db7454a5d0c4528cece5ee0e629eaa04/animetosho.py";
          hash = "sha256-eK8BnL8sCzFfLGuHdUHqQEg+TEggmwb51MnplBz+9tk=";
        };
        nekobt = pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/tolotp/qbittorrent-search-plugins-de-busqueda/b70fafa9f6615d9ddb327eaeeaa5594dfcc97c35/Plugins/nekobt.py";
          hash = "sha256-KaumUzLxmCMgjBGG1DZrXZCfDKtAQ6aHbyBOQXgZlko=";
        };
        subsplease = pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/kli885/qBittorent-SubsPlease-Search-Plugin/6eb410d60d92d631b63aeafd4c9cd4f3daba5972/subsplease.py";
          hash = "sha256-M0j/kHawPDTOhxUll//gA0zh4ZJSDXmxVJUqqGK/whw=";
        };
        acgrip = pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/nishizhen/qBit-search-plugins/6e362686b67f6d77ce2229fb46056aabc39497f1/acgrip.py";
          hash = "sha256-gcUQgNVhDqfu/MJ0k1XRWsghdDdSRaGAUpT3M9tJKKU=";
        };
      };
      description = "Additional pinned qBittorrent search plugin scripts keyed by module name.";
    };

    prowlarr = {
      apiKeyFile = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        description = "Path to the file containing the Prowlarr API key.";
      };

      url = lib.mkOption {
        type = lib.types.str;
        default = "http://127.0.0.1:9696";
        description = "Base URL for the Prowlarr instance.";
      };

      multithreaded = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether the Prowlarr plugin queries indexers concurrently.";
      };

      threadCount = lib.mkOption {
        type = lib.types.ints.positive;
        default = 10;
        description = "Maximum concurrent worker threads for Prowlarr searches.";
      };

      timeoutSeconds = lib.mkOption {
        type = lib.types.ints.positive;
        default = 30;
        description = "HTTP request timeout in seconds for Prowlarr searches.";
      };

      filterUsenet = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether to discard Usenet (.nzb) results from Prowlarr.";
      };

      trackerFirst = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Whether to prepend the tracker tag before the release title.";
      };

      showFlags = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether to display tracker flags such as Freeleech.";
      };

      flagsPosition = lib.mkOption {
        type = lib.types.enum [
          "end"
          "start"
        ];
        default = "end";
        description = "Placement of tracker flags relative to the release title.";
      };
    };
  };

  config = lib.mkMerge [
    {
      services.qbittorrent = {
        enable = true;
        package = pkgs.qbittorrent-nox;

        webuiPort = 9017;
        torrentingPort = 6881;
        profileDir = "/srv/glats/qbittorrent";

        openFirewall = true;
      };

      users.users.qbittorrent.extraGroups = [ "media" ];

      systemd.tmpfiles.rules = [
        "d /srv/glats/qbittorrent 0775 qbittorrent media -"
        "d /srv/glats/qbittorrent/qBittorrent 0775 qbittorrent media -"
        "d /srv/glats/qbittorrent/qBittorrent/config 0775 qbittorrent media -"
      ];
    }

    (lib.mkIf cfg.enable {
      systemd.tmpfiles.rules = [
        "d /srv/glats/qbittorrent/qBittorrent/data 0775 qbittorrent media -"
        "d /srv/glats/qbittorrent/qBittorrent/data/nova3 0775 qbittorrent media -"
        "d /srv/glats/qbittorrent/qBittorrent/data/nova3/engines 0775 qbittorrent media -"
      ];

      systemd.services.qbittorrent = {
        path = [ pkgs.python3 ];
        after = lib.mkIf prowlarrEnabled [ "prowlarr.service" ];
        restartTriggers = [ managedPluginsDir ];
      };

      systemd.services.qbittorrent-search-plugins = {
        description = "Sync declarative qBittorrent search plugins";
        after = [
          "local-fs.target"
          "systemd-tmpfiles-setup.service"
        ];
        before = [ "qbittorrent.service" ];
        requiredBy = [ "qbittorrent.service" ];
        wantedBy = [ "multi-user.target" ];
        restartTriggers = [ managedPluginsDir ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = syncScript;
        };
      };
    })
  ];
}
