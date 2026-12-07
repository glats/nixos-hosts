#!/usr/bin/env python3
import json
import os
import pathlib
import subprocess
import unittest


def probe() -> dict:
    manifest_path = os.environ.get("OPENCODE_EXTRA_OPTIONS_MANIFEST")
    if manifest_path:
        return json.loads(pathlib.Path(manifest_path).read_text(encoding="utf-8"))
    expression = (
        'let self = builtins.getFlake (toString ./.); '
        'in import ./checks/opencode-extra-options/probe.nix { inherit self; }'
    )
    result = subprocess.run(
        ["nix", "eval", "--impure", "--json", "--expr", expression],
        cwd=pathlib.Path.cwd(),
        capture_output=True,
        text=True,
        check=False,
    )
    assert result.returncode == 0, result.stderr
    return json.loads(result.stdout)


class OpencodeExtraOptionsTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.result = probe()

    def test_defaults_leave_rendered_opencode_config_unchanged(self) -> None:
        self.assertEqual(self.result["defaults"]["extraSkillSources"], [])
        self.assertEqual(self.result["defaults"]["extraAgentsMdSources"], [])
        self.assertEqual(self.result["defaults"]["extraPermissionRules"], [])
        self.assertTrue(self.result["defaults"]["emptyConfigUnchanged"])

    def test_each_nonempty_option_is_independent_and_opencode_only(self) -> None:
        additions = self.result["additions"]
        self.assertTrue(additions["extraSkillSourceReachedOpenCode"])
        self.assertTrue(additions["extraAgentsSourceReachedOpenCode"])
        self.assertTrue(additions["extraPermissionAppended"])
        self.assertTrue(additions["openfangSkillSourcesRemainIsolated"])
        self.assertTrue(additions["skillSourcesReachOpenCodeOnly"])
        self.assertTrue(additions["agentsSourcesReachOpenCodeOnly"])


if __name__ == "__main__":
    unittest.main()
