{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.home.rustyTeams;

  keyValues = pairs: lib.concatMapStringsSep "\n" (pair: "${pair.name}=${pair.value}") pairs;
  pair = name: value: { inherit name value; };

  settings = {
    "mcp.settings" = keyValues [
      (pair "enabled" "true")
      (pair "port" (toString cfg.mcp.port))
      (pair "chats" "all")
      (pair "channels" "all")
      (pair "write" "true")
      (pair "review" "true")
      (pair "calendar" "true")
      (pair "transcripts" "false")
      (pair "meetings" "true")
    ];
    "appearance.settings" = keyValues [
      (pair "color_scheme" "teams")
      (pair "app_icon" "rusty-teams")
      (pair "theme" "dark")
      (pair "zoom" "1")
    ];
    "notifications.settings" = keyValues [
      (pair "sound" "false")
      (pair "sound_type" "Default")
      (pair "urgent_sound" "true")
      (pair "urgent_sound_type" "DefaultUrgent")
      (pair "call_sound" "true")
      (pair "sound_when_busy" "true")
      (pair "corner" "bottom_right")
      (pair "taskbar_flash" "true")
      (pair "show_in_tray" "true")
      (pair "close_to_tray" "true")
      (pair "mute_in_calls" "false")
      (pair "ringtone.Regular" "Ring")
      (pair "ringtone.CallGroup" "Ring")
      (pair "ringtone.CallQueue" "Ring")
      (pair "ringtone.Delegate" "Ring")
    ];
    "calendar.prefs" = builtins.toJSON {
      default_view = "last_used";
      last_span = "work_week";
      time_scale = "min30";
      weekend_work_week = "next_week";
      pane_hidden = false;
      collapsed_groups = [ ];
      work_hours = {
        days = [
          "Mon"
          "Tue"
          "Wed"
          "Thu"
          "Fri"
        ];
        start = "10:00:00";
        end = "18:00:00";
      };
      mailbox_locale = "es-ES";
      open_expanded = false;
    };
    "translation_settings" = builtins.toJSON {
      userLanguageAccountSettings.value = {
        defaultDisplayLanguage.locale = "es-ES";
        defaultTranslationLanguage.locale = "en";
        authoringLanguages = [ { locale = "es-ES"; } ];
        translationPreferences = {
          translationBehavior = "Ask";
          untranslatedLanguages = [
            "es"
            "en"
          ];
          languageOverrides = [ ];
        };
      };
    };
  };

  sqlQuote = value: "'${lib.replaceStrings [ "'" ] [ "''" ] value}'";

  upsertSql = pkgs.writeText "rusty-teams-settings.sql" (
    lib.concatStringsSep "\n" (
      lib.mapAttrsToList (
        key: value:
        "INSERT INTO meta(key, value) VALUES (${sqlQuote key}, ${sqlQuote value}) ON CONFLICT(key) DO UPDATE SET value = excluded.value;"
      ) settings
    )
    + "\n"
  );

  appBinary = "/Applications/Rusty Teams.app/Contents/MacOS/teams";
  database = "${config.home.homeDirectory}/Library/Application Support/RustyTeams/cache.sqlite3";
in
{
  options.home.rustyTeams.mcp.port = lib.mkOption {
    type = lib.types.port;
    default = 40615;
    description = "Local port of the Rusty Teams MCP server; shared by the app setting and the MCP client entry.";
  };

  config.home.activation.configureRustyTeams = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ ! -f ${lib.escapeShellArg database} ]; then
      echo "Rusty Teams settings skipped: database not created yet (launch the app once)." >&2
    elif /usr/bin/pgrep -f ${lib.escapeShellArg appBinary} >/dev/null 2>&1; then
      echo "Rusty Teams settings skipped: quit the app and re-run activation to apply them." >&2
    else
      run ${pkgs.sqlite}/bin/sqlite3 ${lib.escapeShellArg database} ".read ${upsertSql}"
    fi
  '';
}
