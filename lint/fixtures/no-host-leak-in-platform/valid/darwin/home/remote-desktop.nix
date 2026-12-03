{ config, ... }:
{
  home.sessionVariables.PUBLIC_DIR = "${config.home.homeDirectory}/Public";
}
