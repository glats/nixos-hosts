{
  description = "Unified Nix configuration for NixOS and macOS hosts";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sonic-de = {
      url = "github:sonicde-nixos/sonic-flake/d779fe69d144f9ef270887e71a16cae4cab7a741";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-colors.url = "github:misterio77/nix-colors";

    romharbor = {
      url = "github:glats/romharbor/deb18a2bfe4e763e80861fefe655a870f6511bfe";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    omarchy-nix = {
      url = "github:glats/omarchy-nix/5fc93f4c86f4766e477b7e94776e4a7c25ed3579";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
      inputs.quattro-nixpkgs.follows = "t14-nixpkgs";
      inputs.quattro-home-manager.follows = "t14-home-manager";
      inputs.quattro-hyprland.follows = "t14-hyprland";
      inputs.quickshell.follows = "t14-quickshell";
    };

    t14-nixpkgs.url = "github:NixOS/nixpkgs/ef34387ddd751e1ab8857adf4676492d32eb24ec";
    t14-home-manager = {
      url = "github:nix-community/home-manager/cda90fd8838825c689fde9d3f3b4e937937790df";
      inputs.nixpkgs.follows = "t14-nixpkgs";
    };
    t14-hyprland = {
      url = "github:hyprwm/Hyprland/efb50993780079460b0cbed1363e2166a2de1d9f";
      inputs.nixpkgs.follows = "t14-nixpkgs";
    };
    t14-quickshell = {
      url = "github:quickshell-mirror/quickshell/1a4716cde794a59928d9d9fc15f2afc7a95de360";
      inputs.nixpkgs.follows = "t14-nixpkgs";
    };

    nixos-hardware = {
      url = "github:NixOS/nixos-hardware/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    openlogi = {
      url = "github:AprilNEA/OpenLogi/7a9d092a7dda0cb3b7ec18ada4424d681fca65ca";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    hyprdynamicmonitors = {
      url = "github:fiffeek/hyprdynamicmonitors";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    gentle-ai-src = {
      url = "github:Gentleman-Programming/gentle-ai/413c4f92db4f12c539ad57b9e17aeae41aa9b183";
      flake = false;
    };

    caveman-src = {
      url = "github:JuliusBrussee/caveman";
      flake = false;
    };

    socratic-tutor-src = {
      url = "github:janestreet/agent_skills/master";
      flake = false;
    };

    ponytail-src = {
      url = "github:DietrichGebert/ponytail/7801d061243d7b753bad0e0b3c057cd250b11755";
      flake = false;
    };

    anthropic-skills-src = {
      url = "github:anthropics/skills/c82f95bc9d46711013adb11f692bcd915f559ce0";
      flake = false;
    };

    impeccable-src = {
      url = "github:pbakaus/impeccable/06493d77ec5f6cef2d6feca5d7d5f96ed4566f38";
      flake = false;
    };

    stitch-skills-src = {
      url = "github:google-labs-code/stitch-skills/953d8f86cb1d19517afc93350e376b56778ee73e";
      flake = false;
    };

    llm-agents = {
      url = "github:numtide/llm-agents.nix";
    };

    engram-src = {
      url = "github:Gentleman-Programming/engram/c6ba9e3c0e98ffa0d5591481d8670a575e7b70b0";
      flake = false;
    };

    asus-fan-control-src = {
      url = "github:dominiksalvet/asus-fan-control";
      flake = false;
    };

    pipewire-module-xrdp-src = {
      url = "github:neutrinolabs/pipewire-module-xrdp";
      flake = false;
    };

    thinkfan-ui-src = {
      url = "github:zocker-160/thinkfan-ui";
      flake = false;
    };

    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/nix-darwin-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    determinate = {
      url = "https://flakehub.com/f/DeterminateSystems/determinate/3";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-homebrew = {
      url = "github:zhaofengli/nix-homebrew";
      inputs.brew-src.follows = "homebrew-brew";
    };
    homebrew-brew = {
      # 7.0.4 stripped Library/ from the repo (shim + git-bootstrap layout);
      # nix-homebrew's patch derivation needs the full tree.
      url = "github:Homebrew/brew/7.0.3";
      flake = false;
    };

    ghostty = {
      url = "github:ghostty-org/ghostty";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-vscode-extensions = {
      url = "github:nix-community/nix-vscode-extensions";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    qbittorrent-search-plugins-src = {
      url = "github:qbittorrent/search-plugins/6b870a96072709b5c112f65b2c5ee9e4661b3af6";
      flake = false;
    };

    prowlarr-qbt-plugin-src = {
      url = "github:MANCrimSon/prowlarr-qbittorrent-plugin/1212c5a850eaa6c6abb5807dfb97f36626958b25";
      flake = false;
    };

  };

  outputs =
    inputs@{
      self,
      nixpkgs,
      home-manager,
      ...
    }:
    let
      inherit (import ./lib/mkHost.nix { inherit inputs self; }) mkNixosHost;
      inherit (import ./lib/mkDarwinHost.nix { inherit inputs self; }) mkDarwinHost;

      linuxOverlay = import ./overlays/linux.nix {
        inherit self inputs;
      };
      darwinOverlay = import ./overlays/darwin.nix {
        inherit inputs self;
      };

      mkPkgsFor =
        nixpkgsInput: extraOverlays: s:
        import nixpkgsInput {
          system = s;
          config.allowUnfree = true;
          overlays =
            (if nixpkgsInput.lib.hasSuffix "linux" s then [ linuxOverlay ] else [ darwinOverlay ])
            ++ extraOverlays;
        };

      pkgsFor = mkPkgsFor nixpkgs [ ];

      packages = import ./lib/packages.nix {
        inherit inputs;
        inherit pkgsFor;
      };
      inherit (packages)
        linuxPackages
        aarch64DarwinPackages
        ;

      mkHomeConfig =
        {
          hostname,
          system,
          username,
          githubUser ? null,
          extraModules,
          nixpkgsInput ? nixpkgs,
          homeManagerInput ? home-manager,
          extraOverlays ? [ ],
        }:
        let
          hostInputs = inputs // {
            nixpkgs = nixpkgsInput;
            home-manager = homeManagerInput;
          };
          conkyConfigFile = ./hosts + "/${hostname}/conky-config.nix";
          conkyConfig =
            if builtins.pathExists conkyConfigFile then
              (import conkyConfigFile { inherit (nixpkgsInput) lib; }).conky-config
            else
              {
                enable = false;
                networkInterface = "eth0";
                additionalInterfaces = [ ];
                mountPoints = [ ];
                background = "transparent";
              };
        in
        homeManagerInput.lib.homeManagerConfiguration {
          pkgs = mkPkgsFor nixpkgsInput extraOverlays system;
          modules = extraModules;
          extraSpecialArgs = {
            inherit username conkyConfig;
            inputs = hostInputs;
            host = hostname;
            hostName = hostname;
            primaryUser = username;
            inherit githubUser;
            javaVersion = "temurin-25.0.1+8.0.LTS";
          };
        };
    in
    {
      packages.x86_64-linux = linuxPackages;

      packages.aarch64-darwin = aarch64DarwinPackages;

      apps.x86_64-linux = {
        nixos-build = {
          type = "app";
          program = "${linuxPackages.nixos-scripts}/bin/nixos-build";
          meta = {
            description = "Build and switch NixOS configuration";
            category = "system";
          };
        };
      };

      checks.x86_64-linux.format =
        let
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
        in
        pkgs.runCommand "nix-format-check" { nativeBuildInputs = [ pkgs.nixfmt-tree ]; } ''
          cp -r ${self} source
          chmod -R u+w source
          cd source
          treefmt --ci --walk filesystem --tree-root .
          touch $out
        '';

      checks.x86_64-linux.lint-summary =
        let
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
        in
        pkgs.runCommand "nix-lint-summary"
          {
            nativeBuildInputs = [
              pkgs.statix
              pkgs.deadnix
              pkgs.jq
              pkgs.gawk
            ];
          }
          ''
            cp -r ${self} source
            chmod -R u+w source
            cd source
            mkdir -p $out
            {
              statix check . --format errfmt | awk -F'>' '{ split($2, f, ":"); print "statix " $1 " " f[4] }' || true
              deadnix --output-format json . | jq -r '.file as $f | .results[] | "deadnix \($f) -"'
            } | LC_ALL=C sort | uniq -c | sed 's/^ *//' > $out/summary.txt
          '';

      checks.x86_64-linux.lint =
        let
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
          summary = self.checks.x86_64-linux.lint-summary;
          townServices = builtins.attrValues self.homeConfigurations.rog.config.systemd.user.services;
          agentFiles = builtins.concatMap (
            service:
            map (pkgs.lib.removePrefix "GASTOWN_AGENTS_FILE=") (
              builtins.filter (pkgs.lib.hasPrefix "GASTOWN_AGENTS_FILE=") (service.Service.Environment or [ ])
            )
          ) townServices;
          nativeTownServices = pkgs.lib.filterAttrs (
            name: _: builtins.match "gastown-town-.*" name != null
          ) self.nixosConfigurations.rog.config.home-manager.users.glats.systemd.user.services;
          nativeTownEnvironments = pkgs.writeText "gastown-town-environments.json" (
            builtins.toJSON (
              pkgs.lib.mapAttrs (_: service: service.Service.Environment or [ ]) nativeTownServices
            )
          );
        in
        pkgs.runCommand "nix-lint"
          {
            nativeBuildInputs = [
              pkgs.gawk
              pkgs.go
              pkgs.python3
            ];
          }
          ''
            export HOME=$TMPDIR GOCACHE=$TMPDIR/gocache GOFLAGS=-mod=mod CGO_ENABLED=0
            status=0

            awk '
              NR == FNR { base[$2 " " $3 " " $4] = $1; next }
              {
                key = $2 " " $3 " " $4
                if (!(key in base) || $1 > base[key]) {
                  printf "new lint finding: %s in %s (rule %s): %d now, %d allowed\n", $2, $3, $4, $1, (key in base) ? base[key] : 0
                  bad = 1
                }
              }
              END { exit bad }
            ' ${./lint/baseline.txt} ${summary}/summary.txt || {
              echo "Fix the finding. Run statix check or deadnix on that file for the explanation." >&2
              echo "Never add a finding to lint/baseline.txt; only remove entries after a cleanup." >&2
              status=1
            }

            awk -f ${./lint/host-home-entry.awk} ${self}/flake.nix >&2 || status=1
            awk -f ${./lint/host-home-entry.awk} ${./lint/fixtures/host-home-valid.txt} >&2 || {
              echo "host-home-entry rule rejects its valid fixture" >&2
              status=1
            }
            if awk -f ${./lint/host-home-entry.awk} ${./lint/fixtures/host-home-bypass.txt} >/dev/null; then
              echo "host-home-entry rule accepts its bypass fixture" >&2
              status=1
            fi

            python3 ${./lint/no-platform-home-barrel.py} ${self} || status=1
            python3 ${./lint/no-platform-home-barrel.py} ${./lint/fixtures/no-platform-home-barrel/valid} || {
              echo "no-platform-home-barrel rule rejects its valid fixture" >&2
              status=1
            }
            if python3 ${./lint/no-platform-home-barrel.py} ${./lint/fixtures/no-platform-home-barrel/invalid} 2>/dev/null; then
              echo "no-platform-home-barrel rule accepts its invalid fixture" >&2
              status=1
            fi

            python3 ${./lint/host-home-contract.py} ${self} || status=1
            python3 ${./lint/host-home-contract.py} ${./lint/fixtures/host-home-contract/valid} || {
              echo "host-home-contract rule rejects its valid fixture" >&2
              status=1
            }
            for fixture in invalid-bare-list invalid-inline-flake invalid-system-hm-leak; do
              if python3 ${./lint/host-home-contract.py} ${./lint/fixtures/host-home-contract}/"$fixture" 2>/dev/null; then
                echo "host-home-contract rule accepts its $fixture fixture" >&2
                status=1
              fi
            done

            python3 ${./lint/flat-system-imports.py} ${self} || status=1
            python3 ${./lint/flat-system-imports.py} ${./lint/fixtures/flat-system-imports/valid} || {
              echo "flat-system-imports rule rejects its valid fixture" >&2
              status=1
            }
            for fixture in invalid-default-nix invalid-nested-import invalid-dir-import invalid-overlay-import; do
              if python3 ${./lint/flat-system-imports.py} ${./lint/fixtures/flat-system-imports}/"$fixture" 2>/dev/null; then
                echo "flat-system-imports rule accepts its $fixture fixture" >&2
                status=1
              fi
            done

            python3 ${./lint/service-layout.py} ${self} || status=1
            python3 ${./lint/service-layout.py} ${./lint/fixtures/service-layout/valid} || {
              echo "service-layout rule rejects its valid fixture" >&2
              status=1
            }
            for fixture in invalid-flat-linux invalid-darwin-services-dir invalid-darwin-launchd-outside-services; do
              if python3 ${./lint/service-layout.py} ${./lint/fixtures/service-layout}/"$fixture" 2>/dev/null; then
                echo "service-layout rule accepts its $fixture fixture" >&2
                status=1
              fi
            done

            python3 ${./lint/no-host-leak-in-platform.py} ${self} || status=1
            python3 ${./lint/no-host-leak-in-platform.py} ${./lint/fixtures/no-host-leak-in-platform/valid} || {
              echo "no-host-leak-in-platform rule rejects its valid fixture" >&2
              status=1
            }
            for fixture in invalid-secret-path invalid-user-home invalid-bindpath-home invalid-host-suite invalid-darwin-uuid; do
              if python3 ${./lint/no-host-leak-in-platform.py} ${./lint/fixtures/no-host-leak-in-platform}/"$fixture" 2>/dev/null; then
                echo "no-host-leak-in-platform rule accepts its $fixture fixture" >&2
                status=1
              fi
            done

            python3 ${./lint/shared-modules-hygiene.py} ${self} || status=1
            python3 ${./lint/shared-modules-hygiene.py} ${./lint/fixtures/shared-modules-hygiene/valid} || {
              echo "shared-modules-hygiene rule rejects its valid fixture" >&2
              status=1
            }
            for fixture in invalid-duplicate invalid-orphan invalid-dir-import invalid-sops-wrapper; do
              if python3 ${./lint/shared-modules-hygiene.py} ${./lint/fixtures/shared-modules-hygiene}/"$fixture" 2>/dev/null; then
                echo "shared-modules-hygiene rule accepts its $fixture fixture" >&2
                status=1
              fi
            done

            python3 ${./lint/gastown-startup-prompt.py} ${pkgs.lib.escapeShellArgs agentFiles} || status=1
            python3 ${./lint/gastown-startup-prompt.py} ${./lint/fixtures/gastown-startup-prompt/valid.json} || status=1
            for fixture in invalid-dropped invalid-static-flag; do
              if python3 ${./lint/gastown-startup-prompt.py} ${./lint/fixtures/gastown-startup-prompt}/"$fixture.json" 2>/dev/null; then
                echo "gastown-startup-prompt rule accepts its $fixture fixture" >&2
                status=1
              fi
            done

            python3 ${./lint/gastown-town-path.py} ${nativeTownEnvironments} || status=1
            python3 ${./lint/gastown-town-path.py} ${./lint/fixtures/gastown-town-path/valid.json} || {
              echo "gastown-town-path rule rejects its valid fixture" >&2
              status=1
            }
            if python3 ${./lint/gastown-town-path.py} ${./lint/fixtures/gastown-town-path/invalid-missing-commands.json} 2>/dev/null; then
              echo "gastown-town-path rule accepts its invalid-missing-commands fixture" >&2
              status=1
            fi

            cp -r ${self}/pkgs/nixos-scripts go-source
            chmod -R u+w go-source
            cd go-source
            unformatted=$(gofmt -l .)
            if [ -n "$unformatted" ]; then
              echo "gofmt: format these files with gofmt -w:" >&2
              echo "$unformatted" >&2
              status=1
            fi
            go vet ./... || {
              echo "go vet: fix the reported issue; do not silence it." >&2
              status=1
            }

            [ "$status" -eq 0 ] || exit 1
            touch $out
          '';

      checks.x86_64-linux.opencode-agent-schema =
        let
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
          config = self.homeConfigurations.rog.config.home.file.".config/opencode/opencode.json".source;
        in
        pkgs.runCommand "opencode-agent-schema" { nativeBuildInputs = [ pkgs.jq ]; } ''
          jq -e '
            (.agents["gentle-orchestrator"].mode == "primary") and
            (.agents["gentle-ai-explore"].mode == "subagent") and
            (.agents["gentle-ai-explore"].system | type == "string") and
            (.agents["gentle-ai-explore"].permissions | type == "array") and
            ([.agents[] | (.permissions | type == "array") and all(.permissions[]; has("action") and has("resource") and has("effect"))] | all) and
            (has("agent") | not) and
            (has("permission") | not) and
            ([.agents[] | has("prompt") or has("disable") or has("permission") or has("maxSteps")] | any | not)
          ' ${config} > /dev/null
          touch $out
        '';

      checks.x86_64-linux.ssh-relay-preflight =
        let
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
          unit =
            pkgs.writeText "ssh-relay.service"
              self.nixosConfigurations.rog.config.systemd.units."ssh-relay.service".text;
        in
        pkgs.runCommand "ssh-relay-preflight" { nativeBuildInputs = [ pkgs.python3 ]; } ''
          python3 - ${unit} <<'PY'
          import pathlib
          import re
          import shlex
          import subprocess
          import sys
          import tempfile

          unit = pathlib.Path(sys.argv[1]).read_text()
          commands = [line.removeprefix("ExecStartPre=") for line in unit.splitlines()
                      if line.startswith("ExecStartPre=")]
          assert len(commands) == 4, commands
          assert "stat -c %%a" in unit and "stat -c %%u" in unit
          assert all(not re.search(r"(?<!%)%(?!%)", command) for command in commands)

          with tempfile.TemporaryDirectory(dir=".") as directory:
              parent = pathlib.Path(directory).resolve()
              policy = parent / "restrictions.yaml"
              policy.write_text("synthetic test policy\n")
              policy.chmod(0o600)
              commands = [shlex.split(command.replace("%%", "%").replace("$$", "$"))
                          for command in commands]
              for command in commands:
                  command[-1] = str(policy)

              def accepted():
                  return all(subprocess.run(command, stdout=subprocess.DEVNULL,
                                            stderr=subprocess.DEVNULL).returncode == 0
                             for command in commands)

              # Execute the rendered guards after documented systemd literal escapes,
              # without starting a service or reading any deployed policy.
              for mode in (0o700, 0o750, 0o755):
                  parent.chmod(mode)
                  assert accepted(), oct(mode)
              for mode in (0o720, 0o775, 0o757, 0o777):
                  parent.chmod(mode)
                  assert not accepted(), oct(mode)
              parent.chmod(0o755)
              for mode in (0o400, 0o640, 0o644, 0o666):
                  policy.chmod(mode)
                  assert not accepted(), oct(mode)
              policy.chmod(0o600)
              target = parent / "target.yaml"
              policy.rename(target)
              policy.symlink_to(target)
              assert not accepted(), "symlink policy"
              policy.unlink()
              assert not accepted(), "missing policy"
          PY
          touch $out
        '';

      checks.x86_64-linux.xrdp-sesman-no-restart =
        let
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
          protectedHosts =
            builtins.map
              (
                host:
                let
                  config = self.nixosConfigurations.${host}.config;
                in
                assert nixpkgs.lib.assertMsg (
                  config.services.xrdp.enable
                  && !config.systemd.services.xrdp-sesman.restartIfChanged
                  && nixpkgs.lib.hasInfix "X-RestartIfChanged=false" config.systemd.units."xrdp-sesman.service".text
                ) "${host}: xrdp-sesman must not restart automatically during activation";
                true
              )
              [
                "rog"
                "thinkcentre"
                "samsung"
              ];
        in
        builtins.deepSeq protectedHosts (
          pkgs.runCommand "xrdp-sesman-no-restart" { } ''
            touch $out
          ''
        );

      checks.x86_64-linux.gh-default-account = import ./checks/gh-default-account {
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
      };

      checks.x86_64-linux.work-package-boundary =
        let
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
        in
        import ./checks/work-package-boundary {
          inherit pkgs;
          provider = import ./darwin/home/opencode/provider.nix { inherit pkgs; };
        };

      checks.x86_64-linux.ssh-work-aliases = import ./checks/ssh-work-aliases {
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
        homeManager = home-manager;
      };

      checks.x86_64-linux.git-signing = import ./checks/git-signing {
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
        inherit inputs self;
      };

      checks.x86_64-linux.link-grabber-env = import ./checks/link-grabber-env {
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
        inherit self;
      };

      checks.x86_64-linux.work-identity = import ./checks/work-identity {
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
        inherit inputs self;
      };

      checks.x86_64-linux.antigravity-settings = import ./checks/antigravity-settings {
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
        inherit self;
      };

      checks.x86_64-linux.qbittorrent-search-plugins =
        let
          pkgs = nixpkgs.legacyPackages.x86_64-linux;
          lib = pkgs.lib;
          rogCfg = self.nixosConfigurations.rog.config;
          syncCfg = rogCfg.systemd.services.qbittorrent-search-plugins;
          rogAssertions =
            assert lib.assertMsg (
              rogCfg.services.qbittorrent.serverConfig == { }
            ) "rog: services.qbittorrent.serverConfig must remain empty to preserve WebUI config";
            assert lib.assertMsg (lib.any (
              p: (p.pname or "") == "python3"
            ) rogCfg.systemd.services.qbittorrent.path) "rog: qbittorrent service path must include python3";
            assert lib.assertMsg (
              (rogCfg.systemd.services ? qbittorrent-search-plugins)
              && lib.elem "qbittorrent.service" (syncCfg.before or [ ])
              && lib.elem "qbittorrent.service" (syncCfg.requiredBy or [ ])
            ) "rog: qbittorrent-search-plugins must run before and be requiredBy qbittorrent.service";
            assert lib.assertMsg (lib.any (x: lib.hasInfix "qbittorrent-managed-search-plugins" (toString x)) (
              rogCfg.systemd.services.qbittorrent.restartTriggers or [ ]
            )) "rog: qbittorrent service must restart when managed search plugins change";
            assert lib.assertMsg
              (lib.elem "d /srv/glats/qbittorrent/qBittorrent/data/nova3/engines 0775 qbittorrent media -" rogCfg.systemd.tmpfiles.rules)
              "rog: tmpfiles must provision nova3/engines directory";
            true;
          testEval = nixpkgs.lib.nixosSystem {
            system = "x86_64-linux";
            specialArgs = { inherit inputs; };
            modules = [
              ./linux/system/services/media/qbittorrent.nix
              {
                users.groups.media = { };
                system.stateVersion = "25.05";
                my.qbittorrent.searchPlugins.prowlarr.apiKeyFile =
                  pkgs.writeText "test-prowlarr-key" "test-prowlarr-key\n";
              }
            ];
          };
          testSyncScript =
            testEval.config.systemd.services.qbittorrent-search-plugins.serviceConfig.ExecStart;
        in
        assert rogAssertions;
        pkgs.runCommand "qbittorrent-search-plugins-check"
          {
            nativeBuildInputs = [
              pkgs.coreutils
              pkgs.jq
              pkgs.python3
            ];
          }
          ''
            set -euo pipefail

            mkdir -p "$TMPDIR/nova3/engines"
            cp "${pkgs.qbittorrent-nox.src}/src/searchengine/nova3/"*.py "$TMPDIR/nova3/"
            touch "$TMPDIR/nova3/__init__.py" "$TMPDIR/nova3/engines/__init__.py"

            touch "$TMPDIR/nova3/engines/manual_custom.py"
            for retired in limetorrents.py solidtorrents.py torlock.py; do
              touch "$TMPDIR/nova3/engines/$retired"
              printf '%s\n' "$retired" >> "$TMPDIR/nova3/engines/.managed-plugins"
            done

            ENGINES_DIR="$TMPDIR/nova3/engines" SKIP_CHOWN=1 ${testSyncScript}

            for expected_file in acgrip.py animetosho.py bitsearch.py fitgirl_repacks.py internetarchive.py jackettless.py nekobt.py nyaasi.py piratebay.py prowlarr.py prowlarr.png prowlarr.json rutor.py snowfl.py subsplease.py torrentscsv.py yts.py manual_custom.py; do
              test -f "$TMPDIR/nova3/engines/$expected_file"
            done
            for retired in limetorrents.py solidtorrents.py torlock.py; do
              test ! -e "$TMPDIR/nova3/engines/$retired"
            done

            mode=$(stat -c '%a' "$TMPDIR/nova3/engines/prowlarr.json")
            test "$mode" = "600"

            jq -e '
              .url == "http://127.0.0.1:9696" and
              .api_key == "test-prowlarr-key" and
              .filter_usenet == true and
              .thread_count == 10
            ' "$TMPDIR/nova3/engines/prowlarr.json" > /dev/null

            rm -f "$TMPDIR/nova3/engines/manual_custom.py"

            caps_out="$TMPDIR/capabilities.xml"
            caps_err="$TMPDIR/capabilities.err"
            python3 -I -X utf8 "$TMPDIR/nova3/nova2.py" --capabilities > "$caps_out" 2> "$caps_err"
            if [ -s "$caps_err" ]; then
              cat "$caps_err" >&2
              exit 1
            fi

            python3 - "$caps_out" <<'PY'
            import sys
            import xml.etree.ElementTree as ET

            root = ET.parse(sys.argv[1]).getroot()
            assert root.tag == "capabilities", root.tag
            expected = {
                "acgrip",
                "animetosho",
                "bitsearch",
                "fitgirl_repacks",
                "internetarchive",
                "jackettless",
                "nekobt",
                "nyaasi",
                "piratebay",
                "prowlarr",
                "rutor",
                "snowfl",
                "subsplease",
                "torrentscsv",
                "yts",
            }
            found = {child.tag: child for child in root}
            assert expected.issubset(found.keys()), f"missing engines: {expected - set(found.keys())}"
            for name in expected:
                elem = found[name]
                title = (elem.findtext("name") or "").strip()
                url = (elem.findtext("url") or "").strip()
                assert title, f"{name}: empty <name>"
                assert url, f"{name}: empty <url>"
            PY

            touch "$out"
          '';

      nixosConfigurations = {
        rog = mkNixosHost {
          hostname = "rog";
          extraModules = [ inputs.romharbor.nixosModules.default ];
        };
        thinkcentre = mkNixosHost { hostname = "thinkcentre"; };
        samsung = mkNixosHost { hostname = "samsung"; };
        t14 = mkNixosHost {
          hostname = "t14";
          extraModules = [
            inputs.omarchy-nix.nixosModules.default
            inputs.nixos-hardware.nixosModules.lenovo-thinkpad-t14-amd-gen4
          ];
        };
      };

      darwinConfigurations = {
        macm5 = mkDarwinHost {
          configName = "macm5";
          system = "aarch64-darwin";
          primaryUser = "juan";
        };
      };

      homeConfigurations =
        let
          baseHomeConfig =
            {
              hostname,
              system,
              username,
              githubUser ? null,
              extraModules,
              nixpkgsInput ? nixpkgs,
              homeManagerInput ? home-manager,
              extraOverlays ? [ ],
            }:
            mkHomeConfig {
              inherit
                hostname
                system
                username
                githubUser
                extraModules
                nixpkgsInput
                homeManagerInput
                extraOverlays
                ;
            };
        in
        {
          rog = baseHomeConfig {
            hostname = "rog";
            system = "x86_64-linux";
            username = "glats";
            extraModules = import ./hosts/rog/home/default.nix { inherit inputs; };
          };
          thinkcentre = baseHomeConfig {
            hostname = "thinkcentre";
            system = "x86_64-linux";
            username = "glats";
            extraModules = import ./hosts/thinkcentre/home/default.nix { inherit inputs; };
          };
          samsung = baseHomeConfig {
            hostname = "samsung";
            system = "x86_64-linux";
            username = "glats";
            extraModules = import ./hosts/samsung/home/default.nix { inherit inputs; };
          };
          t14 = baseHomeConfig {
            hostname = "t14";
            system = "x86_64-linux";
            username = "glats";
            extraModules = import ./hosts/t14/home/default.nix { inherit inputs; };
          };
          macm5 = baseHomeConfig {
            hostname = "macm5";
            system = "aarch64-darwin";
            username = "juan";
            extraModules = import ./hosts/macm5/home/default.nix { inherit inputs; };
          };
        };

      formatter.x86_64-linux = nixpkgs.legacyPackages.x86_64-linux.nixfmt-tree;
      formatter.x86_64-darwin = nixpkgs.legacyPackages.x86_64-darwin.nixfmt-tree;
      formatter.aarch64-darwin = nixpkgs.legacyPackages.aarch64-darwin.nixfmt-tree;

      devShells.x86_64-linux.default = nixpkgs.legacyPackages.x86_64-linux.mkShell {
        packages = with nixpkgs.legacyPackages.x86_64-linux; [ go ];
      };
      devShells.x86_64-darwin.default = nixpkgs.legacyPackages.x86_64-darwin.mkShell {
        packages = with nixpkgs.legacyPackages.x86_64-darwin; [ go ];
      };
    };
}
