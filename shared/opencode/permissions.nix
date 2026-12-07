{
  lib,
  ...
}:

with lib;

let
  safety = import ../ai-safety.nix;
  rule = effect: name: {
    inherit name;
    value = effect;
  };
  ask = rule "ask";
  deny = rule "deny";

  recursiveRm =
    prefix: flags:
    concatMap (
      flag:
      [ (ask "${prefix}rm ${flag} *") ]
      ++ map (target: deny "${prefix}rm ${flag} ${target}") safety.protectedRmTargets
      ++ map (target: deny "${prefix}rm ${flag} * ${target}") safety.trailingRmTargets
    ) flags;

  gitRules =
    git:
    map ask [
      "${git}commit *"
      "${git}push"
      "${git}push *"
      "${git}rebase *"
      "${git}branch -D *"
    ]
    ++ map deny (
      [
        "${git}reset --hard"
        "${git}reset --hard *"
        "${git}reset * --hard*"
        "${git}clean -f*"
        "${git}clean -?f*"
        "${git}clean -??f*"
        "${git}clean * -f*"
        "${git}clean * -?f*"
        "${git}push --force*"
        "${git}push * --force*"
        "${git}push -f*"
        "${git}push * -f*"
      ]
      ++ concatMap (cluster: [
        "${git}push ${cluster}*"
        "${git}push * ${cluster}*"
      ]) safety.pushForceClusters
    );

  gastownUnitPatterns = [
    "gastown-*"
    "gts-*"
  ];

  systemctlMutatingVerbs = [
    "disable"
    "disable-runtime"
    "edit"
    "enable"
    "enable-runtime"
    "kill"
    "link"
    "mask"
    "mask-runtime"
    "preset"
    "reenable"
    "reload"
    "reload-or-restart"
    "restart"
    "set-property"
    "start"
    "stop"
    "try-reload-or-restart"
    "try-restart"
    "unlink"
    "unmask"
    "unmask-runtime"
  ];

  commandPathPrefixes = [
    ""
    "*/"
  ];

  gastownDenyPatterns = [
    "gt config"
    "gt config *"
    "gt daemon"
    "gt daemon *"
    "gt down"
    "gt down *"
    "gt polecat nuke"
    "gt polecat nuke *"
    "gt sling *--agent*"
    "gt up*"
    "systemd-run *gastown*"
    "systemd-run *gts-*"
    "*/systemd-run *gastown*"
    "*/systemd-run *gts-*"
  ]
  ++ concatMap (
    verb:
    concatMap (
      prefix: map (unit: "${prefix}systemctl --user ${verb} ${unit}") gastownUnitPatterns
    ) commandPathPrefixes
  ) systemctlMutatingVerbs;

  gastownRules = map (rule "deny") gastownDenyPatterns;

  bashRules =
    recursiveRm "" safety.recursiveRmFlags
    ++
      concatMap
        (prefix: [
          (ask "${prefix}find *-delete*")
          (deny "${prefix}chmod -R 777*")
          (deny "${prefix}chown -R *")
        ])
        [
          ""
        ]
    ++ concatMap gitRules safety.gitPrefixes
    ++ concatMap (prefix: [
      (deny "${prefix}sudo *")
      (ask "${prefix}nixos-build *")
      (rule "allow" "${prefix}nixos-build build *")
      (rule "allow" "${prefix}nixos-build check *")
      (rule "allow" "${prefix}nixos-build dry *")
      (ask "${prefix}nixos-rebuild *")
      (ask "${prefix}darwin-rebuild *")
      (ask "${prefix}gh pr merge *")
      (ask "${prefix}gh pr create *")
    ]) commandPathPrefixes
    ++ map ask [
      "npm publish"
      "npm publish *"
    ]
    ++ concatMap (command: [
      (ask command)
      (ask "${command} *")
    ]) safety.remoteCommands
    ++ concatMap (
      client: map (statement: ask "${client} *${statement}*") safety.destructiveSql
    ) safety.databaseClients;

  pathRules = {
    "*" = "allow";
    "/run/secrets/**" = "deny";
  }
  // genAttrs safety.sensitivePaths (_: "deny");

  gastownStatePaths = [
    "**/.local/state/gastown/**"
    ".local/state/gastown/**"
  ];

  editPathRules = pathRules // genAttrs gastownStatePaths (_: "deny");

  defaultPermissions = {
    external_directory = {
      "/**" = "allow";
    };
    bash = {
      "*" = "allow";
      "sops*" = "deny";
    }
    // listToAttrs (bashRules ++ gastownRules);
    read = pathRules;
    edit = editPathRules;
  }
  // listToAttrs (
    concatMap (server: map (tool: ask "${server}_${tool}") safety.githubWriteTools) [
      "github-personal"
      "github-work"
    ]
  );
in
{
  options.home.opencode.permissions = mkOption {
    type = types.attrs;
    default = defaultPermissions;
    description = ''
      Permission rules for OpenCode agents.

      Keys:
      - external_directory: Rules for external directory access
      - bash: Rules for bash command execution
      - read: Rules for file read access

      Values are attrsets where:
      - Keys are glob patterns (e.g., "*", "**/.env", "git push *")
      - Values are permission levels: "allow", "deny", or "ask"

      Example:
      {
        bash = {
          "rm -rf /" = "deny";
          "git *" = "allow";
        };
      }
    '';
  };
}
