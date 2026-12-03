_: {
  systemd.services.code-server.serviceConfig.BindPaths = [
    "/srv/glats/code/project:/home/glats/project"
  ];
}
