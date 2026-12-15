import json
import os
import pathlib
import stat
import subprocess
import sys
import tempfile


VALID_TOOLS = {
    "read_file",
    "edit_file",
    "write_file",
    "run_command",
    "send_message",
    "search_web",
    "call_mcp_tool",
    "list_resources",
    "read_resource",
}


def run_activation(script_path: str, home_dir: pathlib.Path) -> subprocess.CompletedProcess:
    env = os.environ.copy()
    env["HOME"] = str(home_dir)
    return subprocess.run(
        ["bash", script_path],
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )


def test_fresh_and_idempotent(script_path: str) -> None:
    with tempfile.TemporaryDirectory() as tmp:
        home = pathlib.Path(tmp)
        res = run_activation(script_path, home)
        assert res.returncode == 0, res.stderr

        settings_path = home / ".gemini" / "antigravity-cli" / "settings.json"
        assert settings_path.is_file() and not settings_path.is_symlink()
        assert stat.S_IMODE(settings_path.lstat().st_mode) == 0o600

        data = json.loads(settings_path.read_text(encoding="utf-8"))
        assert data["agentMode"] == "auto"
        assert data["model"] == "Orchestrator (Neon)"
        assert data["orchestrator"] == {
            "planner": "Gemini 4 Neon (High)",
            "executor": "Gemini 4 Hydrogen (Medium)",
        }
        assert "useG1Credits" not in data
        assert "command(git status)" in data["permissions"]["allow"]
        assert "command(regex:git -C .+ status)" in data["permissions"]["allow"]
        assert "command(git grep)" in data["permissions"]["allow"]
        assert "command(regex:git -C .+ fetch)" in data["permissions"]["allow"]
        assert "command(regex:go -C .+ (test|vet|list))" in data["permissions"]["allow"]
        assert "command(find)" in data["permissions"]["allow"]
        assert "command(grep)" in data["permissions"]["allow"]
        assert "command(cd)" in data["permissions"]["allow"]
        assert "command(journalctl --user)" in data["permissions"]["allow"]
        assert "command(systemctl --user is-active)" in data["permissions"]["allow"]
        assert "command(omp models)" in data["permissions"]["allow"]
        assert "command(omp config get)" in data["permissions"]["allow"]
        assert "command(gh pr checks)" in data["permissions"]["allow"]
        assert "command(echo)" not in data["permissions"]["allow"]
        assert "command(printf)" not in data["permissions"]["allow"]
        assert "command(find -exec)" in data["permissions"]["ask"]
        assert (
            "command(regex:find[[:space:]].*-(exec|execdir|ok|okdir|fls|fprint|fprint0|fprintf)([[:space:]].*)?)"
            in data["permissions"]["ask"]
        )
        assert "command(sort -o)" in data["permissions"]["ask"]
        assert "read_file(/nix/store)" in data["permissions"]["allow"]
        assert "read_file(/run/current-system)" in data["permissions"]["allow"]
        assert "command(sudo)" in data["permissions"]["deny"]

        first_mtime = settings_path.lstat().st_mtime_ns
        res2 = run_activation(script_path, home)
        assert res2.returncode == 0, res2.stderr
        assert settings_path.lstat().st_mtime_ns == first_mtime


def test_merges_existing_and_clears_credits(script_path: str) -> None:
    with tempfile.TemporaryDirectory() as tmp:
        home = pathlib.Path(tmp)
        cfg_dir = home / ".gemini" / "antigravity-cli"
        cfg_dir.mkdir(parents=True, mode=0o700)
        settings_path = cfg_dir / "settings.json"
        settings_path.write_text(
            json.dumps(
                {
                    "agentMode": "accept-edits",
                    "colorScheme": "tokyo night",
                    "trustedWorkspaces": ["/tmp/project"],
                    "useG1Credits": True,
                    "model": "Gemini 4 Carbon (High)",
                    "orchestrator": {
                        "planner": "Gemini 4 Carbon (High)",
                        "customExtra": "keep-me",
                    },
                    "permissions": {
                        "allow": ["command(my-custom-tool)"],
                    },
                }
            ),
            encoding="utf-8",
        )
        settings_path.chmod(0o600)

        res = run_activation(script_path, home)
        assert res.returncode == 0, res.stderr

        data = json.loads(settings_path.read_text(encoding="utf-8"))
        assert data["agentMode"] == "accept-edits"
        assert data["colorScheme"] == "tokyo night"
        assert data["trustedWorkspaces"] == ["/tmp/project"]
        assert "useG1Credits" not in data
        assert data["model"] == "Orchestrator (Neon)"
        assert data["orchestrator"] == {
            "planner": "Gemini 4 Neon (High)",
            "executor": "Gemini 4 Hydrogen (Medium)",
            "customExtra": "keep-me",
        }
        assert "command(my-custom-tool)" in data["permissions"]["allow"]
        assert "command(git status)" in data["permissions"]["allow"]


def test_refuses_symlink(script_path: str) -> None:
    with tempfile.TemporaryDirectory() as tmp:
        home = pathlib.Path(tmp)
        cfg_dir = home / ".gemini" / "antigravity-cli"
        cfg_dir.mkdir(parents=True, mode=0o700)
        target = home / "real-settings.json"
        target.write_text("{}", encoding="utf-8")
        (cfg_dir / "settings.json").symlink_to(target)

        res = run_activation(script_path, home)
        assert res.returncode != 0
        assert "symbolic link" in res.stderr


def test_rejects_malformed_orchestrator(script_path: str) -> None:
    with tempfile.TemporaryDirectory() as tmp:
        home = pathlib.Path(tmp)
        cfg_dir = home / ".gemini" / "antigravity-cli"
        cfg_dir.mkdir(parents=True, mode=0o700)
        settings_path = cfg_dir / "settings.json"
        settings_path.write_text(json.dumps({"orchestrator": "invalid"}), encoding="utf-8")
        settings_path.chmod(0o600)

        res = run_activation(script_path, home)
        assert res.returncode != 0
        assert "orchestrator" in res.stderr


def test_agents_rules_and_aliases(manifest: dict) -> None:
    agents_md = pathlib.Path(manifest["agentsMd"]).read_text(encoding="utf-8")
    assert len(agents_md.encode("utf-8")) < 24000
    assert "gemini-4-carbon" in agents_md
    assert "gemini-4-neon" in agents_md
    assert "claude-opus-5-5" in agents_md

    routing_rule = pathlib.Path(manifest["modelRoutingRule"]).read_text(encoding="utf-8")
    assert len(routing_rule.encode("utf-8")) < 24000
    assert "trigger: model_decision" in routing_rule
    assert "Orchestrator (Neon)" in routing_rule
    assert "gemini-4-carbon-medium" in routing_rule

    expected_models = {
        "gentle-explore": "flash",
        "gentle-worker": "flash",
        "gentle-verify": "pro",
    }
    for name, expected_model in expected_models.items():
        text = pathlib.Path(manifest["agents"][name]).read_text(encoding="utf-8")
        parts = text.split("---\n")
        assert len(parts) >= 3, f"{name}: missing YAML frontmatter"
        frontmatter = parts[1]
        assert f"name: {name}" in frontmatter
        assert f"model: {expected_model}" in frontmatter
        assert "subagent: true" in frontmatter
        assert "mainAgent: false" in frontmatter
        assert "commandExecutionPolicy: sandbox" in frontmatter
        tools = [
            line.strip().removeprefix("- ").strip()
            for line in frontmatter.splitlines()
            if line.strip().startswith("- ")
        ]
        assert tools, f"{name}: empty tools list"
        for tool in tools:
            assert tool in VALID_TOOLS, f"{name}: unknown tool {tool!r}"

    expected_aliases = {
        "agy-fast": "agy --model gemini-4-hydrogen-medium",
        "agy-neon": "agy --model gemini-4-neon-medium",
        "agy-deep": "agy --model gemini-4-neon-high",
        "agy-carbon": "agy --model gemini-4-carbon-medium",
        "agy-claude": "agy --model claude-opus-5-5-medium",
        "agy-orch": "agy --model 'Orchestrator (Neon)'",
    }
    for key in ("rogAliases", "macAliases"):
        for alias, value in expected_aliases.items():
            assert manifest[key].get(alias) == value, f"{key}: {alias} mismatch"


    mac_agy = manifest["macAntigravity"]
    assert mac_agy["model"] == "Orchestrator (Neon)"
    assert mac_agy["orchestrator"] == {
        "planner": "Gemini 4 Neon (High)",
        "executor": "Gemini 4 Hydrogen (Medium)",
    }
    assert mac_agy["useG1Credits"] is False
    assert sorted(mac_agy["agentNames"]) == ["gentle-explore", "gentle-verify", "gentle-worker"]
    assert "read_file(/nix/store)" not in mac_agy["allowPermissions"]
    assert "read_file(/run/current-system)" not in mac_agy["allowPermissions"]
    assert "command(regex:git -C .+ status)" in mac_agy["allowPermissions"]
    assert "command(find)" in mac_agy["allowPermissions"]
    assert "command(omp models)" in mac_agy["allowPermissions"]
    assert "command(journalctl --user)" not in mac_agy["allowPermissions"]
    assert "command(systemctl --user is-active)" not in mac_agy["allowPermissions"]


def main() -> int:
    manifest = json.loads(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"))
    test_fresh_and_idempotent(manifest["activationScript"])
    test_merges_existing_and_clears_credits(manifest["activationScript"])
    test_refuses_symlink(manifest["activationScript"])
    test_rejects_malformed_orchestrator(manifest["activationScript"])
    test_agents_rules_and_aliases(manifest)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
