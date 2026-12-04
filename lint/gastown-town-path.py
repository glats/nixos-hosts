"""Fail when a native town cannot resolve a command its gates and agents need.

The input is the evaluated service environment of every native town of a host:
a JSON object that maps the systemd unit name to its Environment list, exactly
as the evaluated configuration exposes it. Every command is matched against the
store path names on the town PATH, because a native town runs on Nix store
paths and never on a host profile.
"""

import json
import re
import sys


PATH_VARIABLES = ("PATH", "GASTOWN_SYSTEM_PATH")

COMMAND_PROVIDERS = {
    "sh": ("^bash(-[0-9].*)?$",),
    "bash": ("^bash(-[0-9].*)?$",),
    "env": ("^coreutils(-[0-9].*)?$",),
    "find": ("^findutils(-[0-9].*)?$",),
    "xargs": ("^findutils(-[0-9].*)?$",),
    "sed": ("^gnused(-[0-9].*)?$",),
    "awk": ("^gawk(-[0-9].*)?$",),
    "grep": ("^gnugrep(-[0-9].*)?$",),
    "diff": ("^diffutils(-[0-9].*)?$",),
    "cmp": ("^diffutils(-[0-9].*)?$",),
    "make": ("^gnumake(-[0-9].*)?$",),
    "tar": ("^gnutar(-[0-9].*)?$",),
    "gzip": ("^gzip(-[0-9].*)?$",),
    "ps": ("^procps(-[0-9].*)?$",),
    "git": ("^git(-[0-9].*)?$",),
    "tmux": ("^tmux(-[0-9].*)?$",),
    "gt": ("^gastown(-[0-9].*)?$",),
    "bd": ("^beads(-[0-9].*)?$",),
    "dolt": ("^dolt(-[0-9].*)?$",),
    "gt-bridge": ("^(.*-)?gt-bridge$",),
    "gt-bwrap-exec": ("^(.*-)?gt-bwrap-exec$",),
}

STORE_PATH = re.compile("^/nix/store/[0-9a-z]{32}-(.+)$")


def environment_values(environment):
    values = {}
    for entry in environment:
        key, _, value = entry.partition("=")
        values[key] = value
    return values


def store_names(path_value):
    names = []
    for entry in path_value.split(":"):
        if not entry:
            continue
        root = entry[: -len("/bin")] if entry.endswith("/bin") else entry
        match = STORE_PATH.match(root)
        if match:
            names.append(match.group(1))
    return names


def missing_commands(path_value):
    names = store_names(path_value)
    missing = []
    for command in sorted(COMMAND_PROVIDERS):
        patterns = COMMAND_PROVIDERS[command]
        if not any(
            any(re.fullmatch(pattern, name) for pattern in patterns) for name in names
        ):
            missing.append(command)
    return missing


def check(path):
    with open(path) as source:
        towns = json.load(source)
    valid = True
    for town in sorted(towns):
        values = environment_values(towns[town])
        for variable in PATH_VARIABLES:
            if variable not in values:
                print(
                    f"{town}: the service environment declares no {variable}",
                    file=sys.stderr,
                )
                valid = False
                continue
            missing = missing_commands(values[variable])
            if missing:
                print(
                    f"{town}: {variable} misses the commands: {' '.join(missing)}",
                    file=sys.stderr,
                )
                valid = False
    return valid


sys.exit(0 if all([check(path) for path in sys.argv[1:]]) else 1)
