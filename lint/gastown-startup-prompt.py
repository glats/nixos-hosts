import json
import sys


def check(path):
    with open(path) as source:
        agents = json.load(source)["agents"]
    valid = True
    for name, agent in agents.items():
        args = agent.get("args", [])
        if agent.get("command") != "gt-bwrap-exec" or args[:1] != ["opencode"]:
            continue
        if agent.get("prompt_mode") != "arg" or "--prompt" in args:
            print(
                f"{path}: {name}: wrapped OpenCode must receive the startup beacon through prompt_mode arg "
                "and leave --prompt to gt-bwrap-exec",
                file=sys.stderr,
            )
            valid = False
    return valid


sys.exit(0 if all([check(path) for path in sys.argv[1:]]) else 1)
