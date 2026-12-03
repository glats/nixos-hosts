{ config, ... }:

let
  userHome = config.users.users.${config.services.code-server.user}.home;
in
{
  services.code-server = {
    enable = true;

    port = 9008;
    host = "127.0.0.1";
    user = "glats";

    extraArguments = [
      "--disable-telemetry"
    ];

    extraEnvironment = {
      EXTENSIONS_GALLERY = ''{"serviceUrl":"https://marketplace.visualstudio.com/_apis/public/gallery","cacheUrl":"https://vscode.blob.core.windows.net/gallery/index","itemUrl":"https://marketplace.visualstudio.com/items","controlUrl":"","recommendationsUrl":""}'';
    };
  };

  systemd.services.code-server.serviceConfig = {
    BindPaths = [
      "/srv/glats/code/project:${userHome}/project"
      "/srv/glats/code/.config:${userHome}/.config/code-server"
      "${userHome}/.ssh:${userHome}/.ssh"
    ];
  };
}
