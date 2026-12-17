{
  config,
  pkgs,
  lib,
  ...
}:

let
  domain = "glats.org";
  maquiDomain = "maquilinux.org";

  lollaSite = pkgs.runCommand "lolla-chile-2027" { nativeBuildInputs = [ pkgs.python3 ]; } ''
    mkdir -p "$out"
    python3 ${../../../../scripts/render-lolla.py} ${../../../../shared/assets/lolla/lolla-chile-2027.md} > "$out/index.html"
  '';

  maquiRepoVhost = acmeHost: {
    useACMEHost = acmeHost;
    forceSSL = true;
    root = "/srv/glats/nginx/repo";

    locations."/linux/" = {
      tryFiles = "$uri $uri/ =404";
      extraConfig = ''
        autoindex on;
      '';
    };

    locations."/" = {
      return = "404";
    };

    extraConfig = ''
      add_header X-Content-Type-Options nosniff always;
      add_header X-Frame-Options DENY always;
    '';
  };

  maquiDownloadVhost = acmeHost: {
    useACMEHost = acmeHost;
    forceSSL = true;
    root = "/srv/glats/nginx/maquiroot";

    locations."/" = {
      tryFiles = "$uri $uri/ =404";
      extraConfig = ''
        autoindex on;
        autoindex_exact_size on;
        autoindex_localtime on;
        autoindex_format html;
      '';
    };

    extraConfig = ''
      add_header X-Content-Type-Options nosniff always;
      add_header X-Frame-Options DENY always;

      # Large file support for rootfs tarballs (3-4GB)
      client_max_body_size 0;
      proxy_request_buffering off;
    '';
  };

  nixCache = import ../../../../shared/nix-cache.nix;

  secHeaders = frameOption: ''
    add_header X-Content-Type-Options nosniff always;
    add_header X-XSS-Protection "1; mode=block" always;
    add_header X-Frame-Options ${frameOption} always;
  '';

  mkProxyVhost =
    {
      port,
      locExtra ? "",
      vhostExtra ? "",
      frame ? "SAMEORIGIN",
      basicAuth ? null,
    }:
    {
      useACMEHost = domain;
      forceSSL = true;
      locations."/" = {
        proxyPass = "http://127.0.0.1:${toString port}";
        proxyWebsockets = true;
      }
      // lib.optionalAttrs (locExtra != "") { extraConfig = locExtra; };
      extraConfig = secHeaders frame + vhostExtra;
    }
    // lib.optionalAttrs (basicAuth != null) { basicAuthFile = basicAuth; };

  arrLocExtra = ''
    proxy_set_header X-Forwarded-Host $host;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_connect_timeout 90s;
    proxy_send_timeout 90s;
    proxy_read_timeout 90s;
  '';

  mkAutheliaVhost =
    {
      port,
      domain,
      extraLocConfig ? "",
    }:
    let
      locExtra = ''
        auth_request /internal/authelia/authz;
        auth_request_set $auth_status $upstream_status;
        proxy_set_header X-Forwarded-Host $host;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_connect_timeout 90s;
        proxy_send_timeout 90s;
        proxy_read_timeout 90s;
        error_page 401 = @auth_redirect;
      ''
      + extraLocConfig;
    in
    {
      useACMEHost = "glats.org";
      forceSSL = true;

      locations."/internal/authelia/authz" = {
        proxyPass = "http://127.0.0.1:9091/api/verify";
        extraConfig = ''
          internal;
          proxy_pass_request_body off;
          proxy_set_header Content-Length "";
          proxy_set_header X-Original-URL $scheme://$http_host$request_uri;
          proxy_set_header X-Real-IP $remote_addr;
        '';
      };

      locations."/" = {
        proxyPass = "http://127.0.0.1:${toString port}";
        proxyWebsockets = true;
        extraConfig = locExtra;
      };

      locations."@auth_redirect" = {
        return = "302 https://auth.glats.org/?rd=https://${domain}$request_uri";
      };

      extraConfig = secHeaders "SAMEORIGIN";
    };

  arrServices = {
    radarr = 7878;
    sonarr = 8989;
    prowlarr = 9696;
    bazarr = 6767;
  };
  arrVhosts = lib.mapAttrs' (name: port: {
    name = "${name}.${domain}";
    value = mkProxyVhost {
      inherit port;
      locExtra = arrLocExtra;
    };
  }) arrServices;

  qbitLocExtra = ''
    proxy_set_header X-Forwarded-Host $host;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_connect_timeout 90s;
    proxy_send_timeout 90s;
    proxy_read_timeout 90s;
  '';

  seerrLocExtra = ''
    proxy_set_header X-Forwarded-Host $host;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_connect_timeout 90s;
    proxy_send_timeout 90s;
    proxy_read_timeout 90s;
  '';
in
{
  security.acme = {
    acceptTerms = true;
    defaults.email = "glats.walker@gmail.com";
    defaults.dnsProvider = "cloudflare";
    defaults.environmentFile = config.sops.secrets."cloudflare_dns_api_token".path;

    certs."glats.org" = {
      domain = "glats.org";
      extraDomainNames = [ "*.glats.org" ];
      dnsPropagationCheck = true;
      group = "nginx";
    };

    certs.${maquiDomain} = {
      domain = maquiDomain;
      extraDomainNames = [ "*.${maquiDomain}" ];
      dnsPropagationCheck = true;
      group = "nginx";
    };
  };

  services.nginx = {
    enable = true;
    package = pkgs.nginx.override {
      modules = [ pkgs.nginxModules.fancyindex ];
    };
    recommendedTlsSettings = true;
    recommendedOptimisation = true;
    recommendedGzipSettings = true;
    recommendedProxySettings = true;

    commonHttpConfig = ''
      proxy_headers_hash_max_size 1024;
    '';

    clientMaxBodySize = "100g";

    virtualHosts = {
      "catch-all" = {
        listen = [
          {
            addr = "0.0.0.0";
            port = 443;
            ssl = true;
            extraParameters = [ "default_server" ];
          }
          {
            addr = "[::]";
            port = 443;
            ssl = true;
            extraParameters = [ "default_server" ];
          }
          {
            addr = "0.0.0.0";
            port = 80;
            extraParameters = [ "default_server" ];
          }
          {
            addr = "[::]";
            port = 80;
            extraParameters = [ "default_server" ];
          }
        ];

        locations."/" = {
          return = "444";
        };

        extraConfig = ''
          ssl_reject_handshake on;
        '';
      };

      "localhost" = {
        listen = [
          {
            addr = "127.0.0.1";
            port = 80;
          }
          {
            addr = "172.16.0.5";
            port = 80;
          }
        ];
        serverName = "localhost 172.16.0.5";

        locations."/" = {
          root = "/srv/glats/nginx/html";
          index = "index.html";
          extraConfig = ''
            try_files $uri $uri/ =404;
          '';
        };

        locations."/grupazo" = {
          root = "/srv/glats/nginx/html";
          extraConfig = ''
            autoindex on;
          '';
        };

        extraConfig = ''
          # uploads/ - fancyindex for local network
          location /uploads/ {
            alias /run/media/stuff/droppy/nginx/;
            fancyindex on;
            fancyindex_exact_size off;
            fancyindex_localtime on;
            fancyindex_show_dotfiles off;
          }

          # files/ - fancyindex for local network
          location /files/ {
            alias /run/media/stuff/droppy/nginx/;
            fancyindex on;
            fancyindex_exact_size off;
            fancyindex_localtime on;
            fancyindex_show_dotfiles off;
          }

          # Security headers
          ${secHeaders "DENY"}
        '';
      };

      "glats.org" = {
        useACMEHost = "glats.org";
        forceSSL = true;

        locations."/" = {
          root = "/srv/glats/nginx/html";
          index = "index.html";
          extraConfig = ''
            try_files $uri $uri/ =404;
          '';
        };

        locations."/grupazo" = {
          root = "/srv/glats/nginx/html";
          extraConfig = ''
            autoindex on;
          '';
        };

        extraConfig = ''
          # uploads/ - autoindex restricted to local network, files accessible to all
          location /uploads/ {
            alias /run/media/stuff/droppy/nginx/;

            # Directory listing only for local network
            location = /uploads/ {
              allow 172.16.0.0/24;
              allow 127.0.0.1;
              deny all;
              autoindex on;
            }
          }

          # files/ - autoindex restricted to local network, files accessible to all
          location /files/ {
            alias /run/media/stuff/droppy/nginx/;

            # Directory listing only for local network
            location = /files/ {
              allow 172.16.0.0/24;
              allow 127.0.0.1;
              deny all;
              autoindex on;
            }
          }

          ${secHeaders "DENY"}
          add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
        '';
      };

      "jelly.${domain}" = {
        useACMEHost = "glats.org";
        forceSSL = true;

        locations."/" = {
          proxyPass = "http://127.0.0.1:8096";
          proxyWebsockets = true;
          extraConfig = ''
            proxy_set_header X-Forwarded-Protocol $scheme;
            proxy_set_header X-Forwarded-Host $host;

            # Disable buffering when the nginx proxy gets very resource heavy upon streaming
            proxy_buffering off;

            # Streaming can have long pauses between data
            proxy_read_timeout 3600s;
            proxy_send_timeout 3600s;
          '';
        };

        locations."/socket" = {
          proxyPass = "http://127.0.0.1:8096/socket";
          proxyWebsockets = true;
          extraConfig = ''
            proxy_set_header X-Forwarded-Protocol $scheme;
            proxy_set_header X-Forwarded-Host $host;

            # WebSocket connections need long timeouts
            proxy_read_timeout 3600s;
            proxy_send_timeout 3600s;
          '';
        };

        extraConfig = secHeaders "SAMEORIGIN";
      };

      "gonic.${domain}" = {
        useACMEHost = "glats.org";
        forceSSL = true;

        locations."/" = {
          proxyPass = "http://127.0.0.1:4747";
          proxyWebsockets = true;
          extraConfig = ''
            proxy_cookie_path / "/; Secure";
            proxy_set_header X-Forwarded-Host $host;
          '';
        };

        extraConfig = secHeaders "SAMEORIGIN";
      };

      "tty.${domain}" = {
        useACMEHost = "glats.org";
        forceSSL = true;

        locations."/" = {
          proxyPass = "http://127.0.0.1:9004";
          proxyWebsockets = true;
        };

        extraConfig = secHeaders "SAMEORIGIN";
      };

      "guac.${domain}" = {
        useACMEHost = "glats.org";
        forceSSL = true;

        locations."/" = {
          proxyPass = "http://127.0.0.1:9003/guacamole/";
          proxyWebsockets = true;
          extraConfig = ''
            proxy_buffering off;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_cookie_path /guacamole/ /;

            # Guacamole needs WebSockets
            proxy_read_timeout 3600s;
            proxy_send_timeout 3600s;
          '';
        };

        extraConfig = secHeaders "SAMEORIGIN";
      };

      "code.${domain}" = {
        useACMEHost = "glats.org";
        forceSSL = true;

        locations."/" = {
          proxyPass = "http://127.0.0.1:9008";
          proxyWebsockets = true;
          extraConfig = ''
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            # proxy_set_header Host removed - nginx sets it automatically
            proxy_set_header X-NginX-Proxy true;
            proxy_read_timeout 43200000;
          '';
        };

        extraConfig = secHeaders "SAMEORIGIN";
      };

      "file.${domain}" = {
        useACMEHost = "glats.org";
        forceSSL = true;

        basicAuthFile = "/srv/glats/nginx/.htpasswd";

        locations."/" = {
          proxyPass = "http://127.0.0.1:5091";
          proxyWebsockets = true;
          extraConfig = ''
            # Large uploads
            client_max_body_size 100g;
            proxy_request_buffering off;
            proxy_buffering off;
            proxy_connect_timeout 300s;
            proxy_read_timeout 43200s;
            proxy_send_timeout 43200s;
          '';
        };

        extraConfig = secHeaders "SAMEORIGIN";
      };

      "drop.${domain}" = {
        useACMEHost = "glats.org";
        forceSSL = true;

        extraConfig = ''
          client_max_body_size 100g;
          client_body_timeout 43200s;
          send_timeout 43200s;

          ${secHeaders "SAMEORIGIN"}
        '';

        locations."/" = {
          proxyPass = "http://127.0.0.1:9002";
          proxyWebsockets = true;
          extraConfig = ''
            proxy_set_header X-Forwarded-Proto $scheme;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Real-Port $remote_port;
            proxy_cache off;
            proxy_buffering off;
            proxy_redirect off;
            proxy_request_buffering off;
            proxy_ignore_client_abort on;
            proxy_connect_timeout 300s;
            proxy_read_timeout 43200s;
            proxy_send_timeout 43200s;
          '';
        };
      };

      "repo.${domain}" = maquiRepoVhost "glats.org";

      "repo.${maquiDomain}" = maquiRepoVhost maquiDomain;

      "lolla.${domain}" = {
        useACMEHost = "glats.org";
        forceSSL = true;

        locations."= /schedule.json" = {
          alias = "/var/lib/lolla-watch/schedule.json";
          extraConfig = ''
            default_type application/json;
            add_header Cache-Control "no-store" always;
          '';
        };

        locations."/" = {
          root = "${lollaSite}";
          index = "index.html";
          extraConfig = ''
            try_files $uri $uri/ =404;
          '';
        };
      };

      "tun.${domain}" = {
        useACMEHost = "glats.org";
        forceSSL = true;

        locations."/" = {
          root = "/srv/glats/nginx/html";
          index = "index.html";
          extraConfig = ''
            try_files $uri $uri/ =404;
          '';
        };

        locations.${(import ../../../../shared/home-link.nix).wsPath} = {
          proxyPass = "http://127.0.0.1:4011";
          proxyWebsockets = true;
          extraConfig = ''
            if ($http_upgrade != "websocket") { return 404; }
            proxy_read_timeout 3600s;
            proxy_send_timeout 3600s;
          '';
        };

        extraConfig = ''
          # G12: nginx-generated 404s (guarded WS path above + stray
          # paths) must present the cover page, never a bare nginx error
          # page. Upstream (home link server) responses pass through unchanged —
          # proxy_intercept_errors stays off — so the relay is unaffected.
          error_page 404 /index.html;

          ${secHeaders "DENY"}
        '';
      };

      "maquiroot.${domain}" = maquiDownloadVhost "glats.org";

      "download.${maquiDomain}" = maquiDownloadVhost maquiDomain;

      ${maquiDomain} = {
        useACMEHost = maquiDomain;
        forceSSL = true;
        locations."/".return = "302 https://download.${maquiDomain}$request_uri";
      };

      "qbit.${domain}" = mkProxyVhost {
        port = 9017;
        locExtra = qbitLocExtra;
      };

      "seerr.${domain}" = mkProxyVhost {
        port = 5055;
        locExtra = seerrLocExtra;
      };

      "roms.${domain}" = mkProxyVhost {
        port = 8081;
        locExtra = arrLocExtra;
      };

      "rom.${domain}" =
        lib.recursiveUpdate
          (mkAutheliaVhost {
            port = 8082;
            domain = "rom.${domain}";
          })
          {
            locations."/internal/authelia/authz".extraConfig = ''
              internal;
              proxy_pass_request_body off;
              proxy_set_header Content-Length "";
              proxy_set_header X-Original-URL $scheme://$http_host$request_uri;
              proxy_set_header X-Real-IP $remote_addr;
              proxy_set_header X-Forwarded-For $remote_addr;
            '';
          };

      "ctl.${domain}" = mkAutheliaVhost {
        port = 9024;
        domain = "ctl.${domain}";
        extraLocConfig = ''
          auth_request_set $authelia_user $upstream_http_remote_user;
          auth_request_set $authelia_groups $upstream_http_remote_groups;
          proxy_set_header X-Username $authelia_user;
          proxy_set_header X-Usergroup $authelia_groups;
        '';
      };

      "auth.${domain}" = {
        useACMEHost = "glats.org";
        forceSSL = true;

        locations."/" = {
          proxyPass = "http://127.0.0.1:9091";
          proxyWebsockets = true;
          extraConfig = ''
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $scheme;
            proxy_set_header X-Forwarded-Host $host;
          '';
        };

        extraConfig = secHeaders "SAMEORIGIN";
      };

      "openfang.${domain}" = {
        useACMEHost = "glats.org";
        forceSSL = true;

        locations."/internal/authelia/authz" = {
          proxyPass = "http://127.0.0.1:9091/api/verify";
          extraConfig = ''
            internal;
            proxy_pass_request_body off;
            proxy_set_header Content-Length "";
            proxy_set_header X-Original-URL $scheme://$http_host$request_uri;
            proxy_set_header X-Real-IP $remote_addr;
          '';
        };

        locations."/api/" = {
          proxyPass = "http://127.0.0.1:50051";
          proxyWebsockets = true;
          extraConfig = ''
            # proxy_set_header Host removed - nginx sets it automatically
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $scheme;
          '';
        };

        locations."/v1/" = {
          proxyPass = "http://127.0.0.1:50051";
          proxyWebsockets = true;
          extraConfig = ''
            # proxy_set_header Host removed - nginx sets it automatically
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $scheme;
          '';
        };

        locations."/ws" = {
          proxyPass = "http://127.0.0.1:50051/ws";
          proxyWebsockets = true;
          extraConfig = ''
            # proxy_set_header Host removed - nginx sets it automatically
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $scheme;
            proxy_read_timeout 86400s;
            proxy_send_timeout 86400s;
          '';
        };

        locations."/" = {
          proxyPass = "http://127.0.0.1:50051";
          proxyWebsockets = true;
          extraConfig = ''
            auth_request /internal/authelia/authz;
            auth_request_set $auth_status $upstream_status;
            # proxy_set_header Host removed - nginx sets it automatically
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $scheme;
            error_page 401 = @auth_redirect;
          '';
        };

        locations."@auth_redirect" = {
          return = "302 https://auth.glats.org/?rd=https://openfang.glats.org$request_uri";
        };

        extraConfig = secHeaders "SAMEORIGIN";
      };

      "nix-cache.${domain}" = {
        useACMEHost = domain;
        forceSSL = true;

        basicAuthFile = config.sops.secrets."nix-cache/htpasswd".path;

        locations."/" = {
          proxyPass = "http://172.16.0.11:${toString nixCache.harmonia.port}";
          extraConfig = ''
            proxy_set_header Host $host;
            proxy_buffering off;
            proxy_request_buffering off;
            client_max_body_size 0;
            proxy_connect_timeout 60s;
            proxy_send_timeout 3600s;
            proxy_read_timeout 3600s;
          '';
        };

        extraConfig = secHeaders "SAMEORIGIN";
      };
    }
    // arrVhosts
    // lib.optionalAttrs config.services.ssh-relay.enable {
      "relay.${domain}" = mkProxyVhost {
        port = config.services.ssh-relay.listenPort;
        frame = "DENY";
        locExtra = ''
          proxy_set_header Authorization $http_authorization;
          proxy_set_header Host $host;
          proxy_read_timeout 3600s;
          proxy_send_timeout 3600s;
        '';
      };
    };
  };

  sops.secrets."nix-cache/htpasswd" = {
    sopsFile = ../../../../secrets/host/${config.networking.hostName}/nix-cache.yaml;
    owner = "nginx";
    group = "nginx";
    mode = "0400";
  };

  systemd.services.nginx = {
    after = [
      "acme-glats.org.service"
      "sops-nix.service"
    ];
    wants = [ "acme-glats.org.service" ];
  };
}
