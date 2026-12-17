{ pkgs, ... }:

{
  services.olivetin = {
    enable = true;
    package = pkgs.olivetin-3k;
    user = "glats";
    group = "users";

    settings = {
      ListenAddressSingleHTTPFrontend = "127.0.0.1:9024";
      authHttpHeaderUsername = "X-Username";
      authHttpHeaderUserGroup = "X-Usergroup";
      authRequireGuestsToLogin = true;
      accessControlLists = [
        {
          name = "admins";
          matchUsergroups = [ "admins" ];
          permissions = {
            view = true;
            exec = true;
            logs = true;
          };
          addToEveryAction = true;
        }
        {
          name = "scheduler";
          matchUsernames = [
            "cron"
            "startup"
          ];
          permissions = {
            view = true;
            exec = true;
          };
        }
      ];
    };
  };

  systemd.services.olivetin.environment.XDG_RUNTIME_DIR = "/run/user/1000";
}
