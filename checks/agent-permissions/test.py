import json
import sys


def check(opencode, antigravity):
    rules = opencode["permissions"]
    shell = {
        rule["resource"]: rule["effect"]
        for rule in rules
        if rule["action"] == "shell"
    }
    expected = {
        "sudo *": "deny",
        "*/sudo *": "deny",
        "git commit *": "ask",
        "git -C * commit *": "ask",
        "nixos-build *": "ask",
        "nixos-build build *": "allow",
        "nixos-build check *": "allow",
        "nixos-build dry *": "allow",
        "nixos-rebuild *": "ask",
        "darwin-rebuild *": "ask",
        "gh pr merge *": "ask",
        "gh pr create *": "ask",
    }
    for resource, effect in expected.items():
        assert shell.get(resource) == effect, (resource, shell.get(resource), effect)
    resources = list(shell)
    for command in ("build", "check", "dry"):
        assert resources.index("nixos-build *") < resources.index(
            f"nixos-build {command} *"
        )
    assert all(
        effect == "deny"
        for resource, effect in shell.items()
        if resource.startswith(("sudo ", "*/sudo "))
    )
    tools = (
        "add_comment_to_pending_review",
        "add_issue_comment",
        "add_reply_to_pull_request_comment",
        "create_branch",
        "create_or_update_file",
        "create_pull_request",
        "delete_file",
        "issue_write",
        "merge_pull_request",
        "pull_request_review_write",
        "push_files",
        "update_pull_request",
        "update_pull_request_branch",
    )
    disabled = (
        "create_repository",
        "fork_repository",
        "sub_issue_write",
        "assign_copilot_to_issue",
        "request_copilot_review",
    )
    for server in ("github-personal", "github-work"):
        for tool in tools:
            matches = [
                rule
                for rule in rules
                if rule["action"] == f"{server}_{tool}"
                and rule["resource"] == "*"
            ]
            assert matches and matches[-1]["effect"] == "ask", (server, tool)
        for tool in tools + disabled:
            assert f"mcp({server}/{tool})" in antigravity["ask"], (server, tool)
        for tool in disabled:
            assert not any(
                rule["action"] == f"{server}_{tool}" and rule["effect"] == "ask"
                for rule in rules
            ), (server, tool, "disabled OpenCode tool must not be re-enabled")
    assert "command(sudo)" in antigravity["deny"]
    for command in (
        "nixos-build",
        "nixos-rebuild",
        "darwin-rebuild",
        "gh pr merge",
        "gh pr create",
    ):
        assert f"command({command})" in antigravity["ask"], command
    managed = opencode["agents"]["managed-writing-task"]["permissions"]
    commits = [
        rule["effect"]
        for rule in managed
        if rule["action"] == "shell" and rule["resource"] == "git commit *"
    ]
    assert commits and commits[-1] == "ask", commits


if __name__ == "__main__":
    with open(sys.argv[1]) as file:
        opencode = json.load(file)
    with open(sys.argv[2]) as file:
        antigravity = json.load(file)
    check(opencode, antigravity)
    print("PASS: shell boundaries, agent commit consent and all GitHub write tools")
