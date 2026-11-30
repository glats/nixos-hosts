package gastown

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func declareUnit(t *testing.T, c *Config) {
	t.Helper()
	c.ConfigHome = t.TempDir()
	units := filepath.Join(c.ConfigHome, "systemd", "user")
	if err := os.MkdirAll(units, 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(units, "gastown-campaign-p.service"), []byte("[Service]\n"), 0o600); err != nil {
		t.Fatal(err)
	}
}

func TestDeclaredCampaignRefusesHandStartsAndChainEdits(t *testing.T) {
	cases := []struct {
		name string
		main func(Config, []string, *bytes.Buffer, *bytes.Buffer) int
		args []string
	}{
		{"campaign start", runCampaign, []string{"start", "p", "resume"}},
		{"campaign exec", runCampaign, []string{"exec", "p"}},
		{"swarm run", runSwarm, []string{"run", "--goal", "g", "p"}},
		{"swarm up", runSwarm, []string{"up", "p"}},
		{"swarm chains", runSwarm, []string{"chains", "p", "CHAINS"}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			c, dir, file := chainsFixture(t, `{"mayor":["claude:opus"],"polecat":["claude:haiku"]}`)
			declareUnit(t, &c)
			stop := filepath.Join(dir, "STOP")
			if err := os.WriteFile(stop, []byte("stop\n"), 0o600); err != nil {
				t.Fatal(err)
			}
			args := append([]string(nil), tc.args...)
			for i := range args {
				if args[i] == "CHAINS" {
					args[i] = file
				}
			}
			var out, errOut bytes.Buffer
			code := tc.main(c, args, &out, &errOut)
			if code != 1 {
				t.Fatalf("exit %d, want 1; stderr %q", code, errOut.String())
			}
			for _, want := range []string{
				"p is declared in Nix (home.gastown.campaigns.p)",
				`"` + tc.name + `" runs only inside its service`,
				"rm -f " + stop + " && systemctl --user start gastown-campaign-p",
				"do not edit swarm.json",
			} {
				if !strings.Contains(errOut.String(), want) {
					t.Fatalf("stderr %q lacks %q", errOut.String(), want)
				}
			}
			if got := readFile(t, filepath.Join(dir, "swarm.json")); got != chainsSwarmJSON {
				t.Fatalf("swarm.json changed:\n%s", got)
			}
			if _, err := os.Stat(stop); err != nil {
				t.Fatalf("STOP removed: %v", err)
			}
			entries, _ := os.ReadDir(dir)
			if len(entries) != 2 {
				t.Fatalf("swarm directory changed: %v", entries)
			}
		})
	}
}

func TestDeclaredCampaignServiceAppliesChains(t *testing.T) {
	c, dir, file := chainsFixture(t, `{"mayor":["claude:opus"],"polecat":["claude:haiku"]}`)
	declareUnit(t, &c)
	c.ManagedService = true
	code, out, errOut := runChains(c, file)
	if code != 0 || !strings.Contains(out, "chains updated") {
		t.Fatalf("exit %d out %q err %q", code, out, errOut)
	}
	if !strings.Contains(readFile(t, filepath.Join(dir, "swarm.json")), "claude:opus") {
		t.Fatal("chains not applied")
	}
}

func TestUndeclaredCampaignStillAcceptsChainEdits(t *testing.T) {
	c, dir, file := chainsFixture(t, `{"mayor":["claude:opus"],"polecat":["claude:haiku"]}`)
	c.ConfigHome = t.TempDir()
	code, out, errOut := runChains(c, file)
	if code != 0 || !strings.Contains(out, "chains updated") {
		t.Fatalf("exit %d out %q err %q", code, out, errOut)
	}
	if !strings.Contains(readFile(t, filepath.Join(dir, "swarm.json")), "claude:opus") {
		t.Fatal("chains not applied")
	}
}

func runCampaign(c Config, args []string, out, errOut *bytes.Buffer) int {
	return CampaignMain(c, args, out, errOut)
}

func runSwarm(c Config, args []string, out, errOut *bytes.Buffer) int {
	return SwarmMain(c, args, out, errOut)
}

func TestConfigFromEnvReadsConfigHomeAndServiceMarker(t *testing.T) {
	env := map[string]string{"GASTOWN_GT": "x", "GASTOWN_BD": "x", "GASTOWN_TMUX": "x", "GASTOWN_CODEX": "x",
		"GASTOWN_BWRAP": "x", "GASTOWN_BASH": "x", "GASTOWN_TOOL_PATH": "x", "GASTOWN_SYSTEM_PATH": "x", "HOME": "/home/u"}
	c, err := ConfigFromEnv(func(k string) string { return env[k] })
	if err != nil || c.ConfigHome != "/home/u/.config" || c.ManagedService {
		t.Fatalf("got %q %v %v", c.ConfigHome, c.ManagedService, err)
	}
	env["XDG_CONFIG_HOME"] = "/cfg"
	env["GASTOWN_MANAGED_SERVICE"] = "1"
	c, err = ConfigFromEnv(func(k string) string { return env[k] })
	if err != nil || c.ConfigHome != "/cfg" || !c.ManagedService {
		t.Fatalf("got %q %v %v", c.ConfigHome, c.ManagedService, err)
	}
}
