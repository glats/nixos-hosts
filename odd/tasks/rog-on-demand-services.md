# rog-on-demand-services
Objective: stop eight low-traffic services on rog from starting at boot and start/stop them from a web panel behind Authelia.
Branch: feat/srv | Delivery: local work-unit commits; push/switch user-owned | Runner: nix eval, nix flake check --no-build, nix build .#checks.x86_64-linux.lint

## Specs
- S1: Jellyfin, RomM, FileShelter, Gonic, code-server, qBittorrent, the arr stack and OpenFang stay defined but no longer start at boot; they start on demand with systemd.
- S2: `https://ctl.glats.org` serves an OliveTin panel behind Authelia with Start/Stop/Status per service; identity comes from Authelia's Remote-User/Remote-Groups, guests get nothing.
- S3: Switching the configuration does not stop any running service.
- S4: The panel lists the local web application services independently of boot policy. Prowlarr, Radarr, Sonarr, Bazarr and FlareSolverr have separate cards. Infrastructure needed for access is visible but cannot be stopped from the panel.

## Tasks
- [x] T1 S2 (OliveTin 3k module on 127.0.0.1:9024, ctl vhost with header injection)
- [x] T2 S1,S3 (hosts/rog/on-demand-services.nix, openfang Install removed)
- [ ] T3 S4 (expand the service inventory without changing boot policy; activation remains user-owned)

## Log
L1 (2026-12-17) user: "mira tenog varios servicios a traves de glast.org y quiero deshabilitarlos al inicio. yo creo que veamos como obtener trafico y con el que tiene menos trafico quitarlo del inicio . pero claro que yo tenga la oprtunidad de levantarlo suando systemd supongo"
L2 user answers: "yo creo que de la lista quiero deshabilitar roms. openfang. code gonic file yo creo que todos los arr stack y qbit. jelly igual" (nginx logging: none; start mode: systemd only)
L3 user: "Bueno, la misma creo que hay que hacer una investigación para quizás tener... un servicio web para poder levantar estos servicios. No sé si existirá algo open source o no. .Y este servicio quedaría detrás de Authelia para que yo así como mi usuario pueda levantarlo a través de la web y no entrar en una terminal y todo eso."
L4 evidence (30 days, 2026-11-15 to 2026-12-17, nginx access.log*): successful requests per vhost: jelly 107,681; rom 4,544; roms 2,857; qbit 1,666; guac 1,493; auth 938; openfang 579; prowlarr 285; tty 207; gonic 38; drop 9; code 6; seerr 4; file 4; radarr/sonarr/bazarr 0. Tool decision: OliveTin 3k (nixpkgs-packaged, trusted-header auth); Cockpit has no header SSO (cockpit-project discussion #19056), Sablier needs an nginx proxy-wasm plugin and starts on first request rather than on a button.
L5 (2026-12-18) user: "bien, eh lo que quiero sí es tener todos los servicios en esa plataforma, no solamente los que están puestos. y seprar el stack arr por cada servicio por separado"
