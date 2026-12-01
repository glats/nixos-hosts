package gastown

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

type fnExec func(Command) (Result, error)

func (f fnExec) Run(c Command) (Result, error) { return f(c) }

type swarmFake struct {
	esc, mail, polecats, peek, probe string
	calls                            []string
}

func (f *swarmFake) exec(c Command) (Result, error) {
	key := filepath.Base(c.Name) + " " + strings.Join(c.Args, " ")
	f.calls = append(f.calls, key)
	out := func(s string) (Result, error) { return Result{Stdout: []byte(s)}, nil }
	switch {
	case strings.Contains(key, " run --standalone --auto Reply"):
		return out(f.probe)
	case strings.HasPrefix(key, "gt escalate list"):
		return out(f.esc)
	case strings.HasPrefix(key, "gt mail inbox"):
		return out(f.mail)
	case strings.HasPrefix(key, "gt polecat list"):
		return out(f.polecats)
	case strings.HasPrefix(key, "gt peek"):
		return out(f.peek)
	}
	return out("")
}

func newSwarm(t *testing.T, f *swarmFake, chain ...string) *Swarm {
	t.Helper()
	state := t.TempDir()
	c := testConfig()
	c.State = state
	s := &Swarm{R: &Runner{Config: c, Exec: fnExec(f.exec)}, Self: "/nix/gastown-run", Out: io.Discard,
		Cfg: SwarmConfig{Project: "toy", Checks: []string{"true"}, Chains: map[string][]string{"polecat": chain, "mayor": {chain[0]}}, DoltPort: 45900, MaxPolecats: 2}}
	if err := os.MkdirAll(filepath.Join(s.Town(), "settings"), 0o700); err != nil {
		t.Fatal(err)
	}
	return s
}

func notifications(t *testing.T, s *Swarm) []map[string]string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(s.Dir(), "notifications.jsonl"))
	if err != nil {
		return nil
	}
	var out []map[string]string
	for _, line := range strings.Split(strings.TrimSpace(string(data)), "\n") {
		var m map[string]string
		if json.Unmarshal([]byte(line), &m) == nil {
			out = append(out, m)
		}
	}
	return out
}

func TestTickNotifiesNewEscalationsOnceAndDetectsCompletion(t *testing.T) {
	f := &swarmFake{esc: `[{"id":"hq-1","title":"[HIGH] license?","description":"which license","status":"open"},` +
		`{"id":"hq-2","title":"[LOW] goal complete","description":"all done","status":"open"},{"id":"hq-3","title":"old","status":"closed"}]`,
		mail: `[]`, polecats: `[]`}
	s := newSwarm(t, f, "codex:m1:low")
	s.saveState(&WatchState{Gated: map[string]GateResult{"toy-1@abc": {Status: "pass", At: time.Now()}}})
	st := s.Tick(time.Now())
	got := notifications(t, s)
	if len(got) != 2 || got[0]["severity"] != "high" || !strings.Contains(got[0]["title"], "license?") || got[1]["title"] != "Goal complete" || !st.Complete {
		t.Fatalf("unexpected notifications: %v complete=%v", got, st.Complete)
	}
	s.Tick(time.Now())
	if again := notifications(t, s); len(again) != 2 {
		t.Fatalf("an escalation must be announced once, got %d", len(again))
	}
}

func TestTickSurfacesUnreadMayorMailOnceAndIgnoresReadMail(t *testing.T) {
	f := &swarmFake{esc: `[]`, polecats: `[]`, mail: `[{"id":"m1","from":"mayor/","subject":"Which database?","body":"A or B","read":false},{"id":"m2","subject":"old","read":true}]`}
	s := newSwarm(t, f, "codex:m1:low")
	s.Tick(time.Now())
	s.Tick(time.Now())
	got := notifications(t, s)
	if len(got) != 1 || !strings.Contains(got[0]["title"], "Which database?") {
		t.Fatalf("unexpected: %v", got)
	}
}

func TestTickSwitchesWorkerAgentWhenTheCurrentOneHitsALimit(t *testing.T) {
	f := &swarmFake{esc: `[]`, mail: `[]`, polecats: `[{"name":"obsidian","session_running":true}]`, peek: "You've hit your usage limit. Try again at 3 PM."}
	s := newSwarm(t, f, "codex:m1:low", "codex:m2:low")
	now := time.Date(2026, 11, 5, 12, 0, 0, 0, time.UTC)
	st := s.Tick(now)
	if st.Active["polecat"] != "codex-m2-low" {
		t.Fatalf("expected the fallback agent, got %q", st.Active["polecat"])
	}
	cfg := readFile(t, filepath.Join(s.Town(), "settings", "config.json"))
	if !strings.Contains(cfg, `"polecat": "codex-m2-low"`) || !strings.Contains(cfg, `"default_agent": "codex-m2-low"`) {
		t.Fatalf("settings not rewritten:\n%s", cfg)
	}
	titles := ""
	for _, n := range notifications(t, s) {
		titles += n["title"] + "|"
	}
	if !strings.Contains(titles, "Provider limit on codex-m1-low") || !strings.Contains(titles, "Switched worker agent") {
		t.Fatalf("missing notifications: %s", titles)
	}
	f.peek = "all fine"
	st = s.Tick(now.Add(time.Minute))
	if st.Active["polecat"] != "codex-m2-low" {
		t.Fatal("must stay on the healthy fallback while the first cools down")
	}
	st = s.Tick(now.Add(31 * time.Minute))
	if st.Active["polecat"] != "codex-m1-low" {
		t.Fatalf("must return to the preferred agent after its cooldown, got %q", st.Active["polecat"])
	}
}

func TestTickPausesDispatchWhenEveryProviderIsLimitedAndResumes(t *testing.T) {
	f := &swarmFake{esc: `[]`, mail: `[]`, polecats: `[{"name":"obsidian","session_running":true}]`, peek: "rate limit exceeded"}
	s := newSwarm(t, f, "codex:m1:low", "codex:m2:low")
	now := time.Date(2026, 11, 5, 12, 0, 0, 0, time.UTC)
	s.Tick(now)
	st := s.Tick(now.Add(time.Minute))
	if !st.Paused || !strings.Contains(strings.Join(f.calls, "\n"), "gt scheduler pause") {
		t.Fatalf("dispatch must pause when every agent is limited: paused=%v calls=%v", st.Paused, f.calls)
	}
	f.peek = "fine"
	st = s.Tick(now.Add(45 * time.Minute))
	if st.Paused || !strings.Contains(strings.Join(f.calls, "\n"), "gt scheduler resume") {
		t.Fatalf("dispatch must resume once an agent recovers: paused=%v", st.Paused)
	}
}

const monthlyLimit = "Error: you (glatswalker) have reached your monthly usage limit, upgrade for higher limits: https://ollama.com/upgrade"

func probingSwarm(t *testing.T, f *swarmFake, chain ...string) *Swarm {
	t.Helper()
	s := newSwarm(t, f, chain...)
	s.R.Config.OpenCode, s.R.Config.NativeHome = "/nix/opencode", "/home/u"
	return s
}

func titlesOf(t *testing.T, s *Swarm) string {
	t.Helper()
	titles := ""
	for _, n := range notifications(t, s) {
		titles += n["severity"] + ":" + n["title"] + "|"
	}
	return titles
}

func TestTickProbesAnOpenCodeAgentWhoseWorkersDieAndWarnsOnAMonthlyLimit(t *testing.T) {
	f := &swarmFake{esc: `[]`, mail: `[]`, polecats: `[{"name":"obsidian","session_running":false}]`, probe: monthlyLimit}
	s := probingSwarm(t, f, "opencode:ollama-cloud/m1", "opencode:ollama-cloud/m2")
	now := time.Date(2026, 11, 5, 12, 0, 0, 0, time.UTC)
	st := s.Tick(now)
	if !st.Paused || !strings.Contains(strings.Join(f.calls, "\n"), "gt scheduler pause") {
		t.Fatalf("dispatch must pause when every probed agent is limited: paused=%v", st.Paused)
	}
	got := titlesOf(t, s)
	for _, want := range []string{"high:Provider limit on opencode-ollama-cloud-m1", "high:Provider limit on opencode-ollama-cloud-m2", "critical:All providers are limited"} {
		if !strings.Contains(got, want) {
			t.Fatalf("missing %q in %s", want, got)
		}
	}
	if body := notifications(t, s)[0]["body"]; !strings.Contains(body, "monthly usage limit") {
		t.Fatalf("the warning must carry the provider's words, got %q", body)
	}
}

func TestTickProbeWarnsOncePerChangeAndAnnouncesRecovery(t *testing.T) {
	f := &swarmFake{esc: `[]`, mail: `[]`, polecats: `[]`, probe: monthlyLimit}
	s := probingSwarm(t, f, "opencode:ollama-cloud/m1")
	now := time.Date(2026, 11, 5, 12, 0, 0, 0, time.UTC)
	s.Tick(now)
	s.Tick(now.Add(31 * time.Minute))
	s.Tick(now.Add(62 * time.Minute))
	limits := strings.Count(titlesOf(t, s), "Provider limit on")
	if limits != 1 {
		t.Fatalf("a standing limit must be announced once, got %d: %s", limits, titlesOf(t, s))
	}
	f.probe = "> build\nok\n"
	st := s.Tick(now.Add(93 * time.Minute))
	if st.Paused || !strings.Contains(titlesOf(t, s), "Provider recovered on opencode-ollama-cloud-m1") {
		t.Fatalf("recovery must be announced and dispatch resumed: paused=%v %s", st.Paused, titlesOf(t, s))
	}
}

func TestTickKeepsTheAgentRegistryInSyncWithTheChains(t *testing.T) {
	f := &swarmFake{esc: `[]`, mail: `[]`, polecats: `[]`}
	s := probingSwarm(t, f, "opencode:openai/gpt-6.1-sol:medium", "opencode:openai/gpt-6-luna:medium")
	registry := filepath.Join(s.Town(), "settings", "agents.json")
	if err := os.WriteFile(registry, []byte(`{"version":1,"agents":{"stale":{"name":"stale"}}}`), 0o600); err != nil {
		t.Fatal(err)
	}
	s.Tick(time.Date(2026, 11, 5, 12, 0, 0, 0, time.UTC))
	got := readFile(t, registry)
	for _, want := range []string{`"opencode-openai-gpt-6-1-sol-medium"`, `"opencode-openai-gpt-6-luna-medium"`} {
		if !strings.Contains(got, want) {
			t.Fatalf("registry missing %s:\n%s", want, got)
		}
	}
	if strings.Contains(got, "stale") {
		t.Fatalf("a stale preset must not survive:\n%s", got)
	}
	info, _ := os.Stat(registry)
	first := info.ModTime()
	s.Tick(time.Date(2026, 11, 5, 12, 1, 0, 0, time.UTC))
	if again, _ := os.Stat(registry); !again.ModTime().Equal(first) {
		t.Fatal("an unchanged registry must not be rewritten")
	}
}

func TestTickProbeDoesNotPingMoreOftenThanEveryThirtyMinutes(t *testing.T) {
	f := &swarmFake{esc: `[]`, mail: `[]`, polecats: `[]`, probe: "ok"}
	s := probingSwarm(t, f, "opencode:ollama-cloud/m1")
	now := time.Date(2026, 11, 5, 12, 0, 0, 0, time.UTC)
	s.Tick(now)
	s.Tick(now.Add(5 * time.Minute))
	if n := strings.Count(strings.Join(f.calls, "\n"), "Reply with exactly"); n != 1 {
		t.Fatalf("expected one probe in 5 minutes, got %d", n)
	}
	s.Tick(now.Add(31 * time.Minute))
	if n := strings.Count(strings.Join(f.calls, "\n"), "Reply with exactly"); n != 2 {
		t.Fatalf("expected a second probe after 30 minutes, got %d", n)
	}
}

func TestAgentPresetConfinesAndRefusesUnknownSpecs(t *testing.T) {
	c := testConfig()
	c.Codex, c.NativeHome = "/nix/codex", "/home/u"
	name, preset, err := AgentPreset(c, "/nix/gastown-run", "/state/town", "codex:gpt-5.6-luna:low", nil)
	if err != nil || name != "codex-gpt-5-6-luna-low" {
		t.Fatalf("name=%q err=%v", name, err)
	}
	args := strings.Join(preset["args"].([]string), "\x00")
	for _, want := range []string{"confine", "--root\x00/state/town", "--real-home\x00/home/u", "--home-bind\x00.codex/auth.json", "--trust-codex-project",
		"--\x00/nix/codex", "model_reasoning_effort=\"low\"", "--dangerously-bypass-approvals-and-sandbox"} {
		if !strings.Contains(args, want) {
			t.Errorf("preset missing %q", strings.ReplaceAll(want, "\x00", " "))
		}
	}
	for _, bad := range []string{"codex:onlymodel", "claude:x", "opencode:x", ""} {
		if _, _, err := AgentPreset(c, "/x", "/state/town", bad, nil); err == nil {
			t.Errorf("accepted %q", bad)
		}
	}
}

func TestSwitchingAgentsPreservesOtherTownSettings(t *testing.T) {
	f := &swarmFake{esc: `[]`, mail: `[]`, polecats: `[{"name":"o","session_running":true}]`, peek: "You've hit your usage limit"}
	s := newSwarm(t, f, "codex:m1:low", "codex:m2:low")
	path := filepath.Join(s.Town(), "settings", "config.json")
	if err := os.WriteFile(path, []byte(`{"type":"town-settings","version":1,"default_agent":"x","role_agents":{},"scheduler":{"max_polecats":2},"other":"keep"}`), 0o600); err != nil {
		t.Fatal(err)
	}
	s.Tick(time.Now())
	data := readFile(t, path)
	for _, want := range []string{`"max_polecats": 2`, `"other": "keep"`, `"polecat": "codex-m2-low"`} {
		if !strings.Contains(data, want) {
			t.Fatalf("settings lost %q:\n%s", want, data)
		}
	}
}

func TestIdleCompletePolicy(t *testing.T) {
	now := time.Date(2026, 11, 5, 12, 0, 0, 0, time.UTC)
	quiet := now.Add(-5 * time.Minute)
	cases := []struct {
		name   string
		st     WatchState
		active bool
		want   bool
	}{
		{"quiet with gated work", WatchState{Gated: map[string]GateResult{"a": {Status: "pass"}}, LastActivity: quiet}, false, true},
		{"recent activity", WatchState{Gated: map[string]GateResult{"a": {Status: "pass"}}, LastActivity: now.Add(-time.Minute)}, false, false},
		{"workers still active", WatchState{Gated: map[string]GateResult{"a": {Status: "pass"}}, LastActivity: quiet}, true, false},
		{"nothing gated yet", WatchState{LastActivity: quiet}, false, false},
		{"already complete", WatchState{Complete: true, Gated: map[string]GateResult{"a": {Status: "pass"}}, LastActivity: quiet}, false, false},
	}
	for _, tc := range cases {
		if got := IdleComplete(&tc.st, now, 4*time.Minute, tc.active); got != tc.want {
			t.Errorf("%s: got %v want %v", tc.name, got, tc.want)
		}
	}
}

func rigWithBranch(t *testing.T, s *Swarm) {
	t.Helper()
	f := newGateFixture(t, map[string]string{"main.go": "package main\n"}, func(w string) { writeIn(t, w, "abs.go", "package main\n") })
	if err := os.MkdirAll(filepath.Dir(s.RigRepo()), 0o700); err != nil {
		t.Fatal(err)
	}
	gitIn(t, filepath.Dir(f.rig), "clone", "-q", "--bare", f.rig, s.RigRepo())
	gitIn(t, filepath.Dir(f.staging), "clone", "-q", "--bare", f.staging, s.Staging())
}

func TestTickGatesAFinishedBranchNotifiesAndWakesTheMayor(t *testing.T) {
	f := &swarmFake{esc: `[]`, mail: `[]`, polecats: `[]`}
	exec := func(c Command) (Result, error) {
		key := filepath.Base(c.Name) + " " + strings.Join(c.Args, " ")
		if strings.HasPrefix(key, "bd show") {
			return Result{Stdout: []byte(`[{"id":"toy-1","status":"closed"}]`)}, nil
		}
		return f.exec(c)
	}
	s := newSwarm(t, f, "codex:m1:low")
	s.R.Exec = fnExec(exec)
	rigWithBranch(t, s)
	st := s.Tick(time.Now())
	if len(st.Gated) != 1 {
		t.Fatalf("branch not gated: %+v", st.Gated)
	}
	calls := strings.Join(f.calls, "\n")
	if !strings.Contains(calls, "gt polecat nuke toy/a --force") {
		t.Fatalf("the finished worker must be released: %s", calls)
	}
	if !strings.Contains(calls, "gt nudge mayor") || !strings.Contains(calls, "toy-1") {
		t.Fatalf("the Mayor must be told the verdict: %s", calls)
	}
	titles := ""
	for _, n := range notifications(t, s) {
		titles += n["title"] + "|"
	}
	if !strings.Contains(titles, "Ready for review: toy-1") {
		t.Fatalf("missing review notification: %s", titles)
	}
	s.Tick(time.Now())
	if again := strings.Count(strings.Join(f.calls, "\n"), "gt nudge mayor"); again != 1 {
		t.Fatalf("a verdict must wake the Mayor once, got %d", again)
	}
}

func TestGoalCompleteWithoutAVerifiedBranchIsRejected(t *testing.T) {
	f := &swarmFake{esc: `[{"id":"hq-9","title":"[LOW] goal complete","description":"Sum implemented, commit 54ec50b","status":"open"}]`, mail: `[]`, polecats: `[]`}
	s := newSwarm(t, f, "codex:m1:low")
	st := s.Tick(time.Now())
	if st.Complete {
		t.Fatal("a model's claim must not complete the goal when nothing passed the gate")
	}
	got := notifications(t, s)
	if len(got) != 1 || got[0]["severity"] != "high" || !strings.Contains(got[0]["title"], "no verified") {
		t.Fatalf("expected a high alert about the unverified claim, got %v", got)
	}
}

func TestOnlyBranchesGatedAfterTheGoalCountAsVerified(t *testing.T) {
	goalAt := time.Date(2026, 11, 5, 12, 0, 0, 0, time.UTC)
	st := &WatchState{GoalAt: goalAt, Gated: map[string]GateResult{
		"old@1": {Status: "pass", At: goalAt.Add(-time.Hour)},
		"bad@2": {Status: "fail", At: goalAt.Add(time.Minute)},
	}}
	if VerifiedSinceGoal(st) != 0 {
		t.Fatal("an old pass and a failed gate must not count")
	}
	st.Gated["new@3"] = GateResult{Status: "pass", At: goalAt.Add(time.Minute)}
	if VerifiedSinceGoal(st) != 1 {
		t.Fatal("a pass after the goal must count")
	}
}

func TestMayorMailIsLabelledUnverified(t *testing.T) {
	f := &swarmFake{esc: `[]`, polecats: `[]`, mail: `[{"id":"m1","from":"mayor/","subject":"Sum implementation complete","body":"commit 54ec50b","read":false}]`}
	s := newSwarm(t, f, "codex:m1:low")
	s.Tick(time.Now())
	got := notifications(t, s)
	if len(got) != 1 || !strings.Contains(got[0]["title"], "unverified") || !strings.Contains(got[0]["body"], "not verified") {
		t.Fatalf("Mayor claims must be labelled, got %v", got)
	}
}

func TestEscalationSeverityFallsBackToTheDescription(t *testing.T) {
	f := &swarmFake{mail: `[]`, polecats: `[]`, esc: `[{"id":"hq-1","title":"Should Sum return 0?","description":"Should Sum return 0?\n\nseverity: high\nreason: options","status":"open"}]`}
	s := newSwarm(t, f, "codex:m1:low")
	s.Tick(time.Now())
	got := notifications(t, s)
	if len(got) != 1 || got[0]["severity"] != "high" {
		t.Fatalf("severity must come from the description when the title has no prefix: %v", got)
	}
}

func TestDownRemovesTheTemporaryTmuxDirectory(t *testing.T) {
	f := &swarmFake{}
	s := newSwarm(t, f, "codex:m1:low")
	t.Setenv("XDG_RUNTIME_DIR", t.TempDir())
	if err := os.MkdirAll(s.TmuxDir(), 0o700); err != nil {
		t.Fatal(err)
	}
	s.Down()
	if _, err := os.Stat(s.TmuxDir()); !os.IsNotExist(err) {
		t.Fatal("the tmux directory must be removed on down")
	}
}

func TestOpenCodePresetIsConfinedStandaloneAndNeverEmbedsTheKey(t *testing.T) {
	c := testConfig()
	c.OpenCode, c.NativeHome = "/nix/opencode", "/home/u"
	name, preset, err := AgentPreset(c, "/nix/gastown-run", "/state/town", "opencode:nvidia/nemotron-3-ultra-550b-a55b", nil)
	if err != nil || name != "opencode-nvidia-nemotron-3-ultra-550b-a55b" {
		t.Fatalf("name=%q err=%v", name, err)
	}
	args := strings.Join(preset["args"].([]string), "\x00")
	for _, want := range []string{"confine", "--env\x00NVIDIA_API_KEY", "--env\x00OPENCODE_PERMISSION", "--env\x00OPENCODE_CONFIG_CONTENT",
		"--\x00/nix/opencode\x00--standalone\x00--auto"} {
		if !strings.Contains(args, want) {
			t.Errorf("args missing %q", strings.ReplaceAll(want, "\x00", " "))
		}
	}
	if strings.Contains(args, "--home-bind") {
		t.Error("opencode must not bind any part of the real home")
	}
	env := preset["env"].(map[string]string)
	cfg := env["OPENCODE_CONFIG_CONTENT"]
	for _, want := range []string{`"model":"nvidia/nemotron-3-ultra-550b-a55b"`, `{env:NVIDIA_API_KEY}`, `integrate.api.nvidia.com`} {
		if !strings.Contains(cfg, want) {
			t.Errorf("inline config missing %q: %s", want, cfg)
		}
	}
	if preset["prompt_mode"] != "none" {
		t.Errorf("the startup prompt must go through Gas Town's nudge, got %v", preset["prompt_mode"])
	}
}

func TestOpenCodePresetRejectsUnknownProvidersAndMissingBinary(t *testing.T) {
	c := testConfig()
	c.OpenCode = "/nix/opencode"
	for _, spec := range []string{"opencode:unknown/model", "opencode:nvidia", "opencode:"} {
		if _, _, err := AgentPreset(c, "/x", "/state/town", spec, nil); err == nil {
			t.Errorf("accepted %q", spec)
		}
	}
	c.OpenCode = ""
	if _, _, err := AgentPreset(c, "/x", "/state/town", "opencode:nvidia/m", nil); err == nil {
		t.Error("a missing opencode binary must be an error")
	}
}

func TestOpenAIPresetUsesTheAgentsOwnLoginAndSetsTheEffort(t *testing.T) {
	c := testConfig()
	c.OpenCode, c.NativeHome = "/nix/opencode", "/home/u"
	name, preset, err := AgentPreset(c, "/nix/gastown-run", "/state/town", "opencode:openai/gpt-6.1-sol:high", nil)
	if err != nil || name != "opencode-openai-gpt-6-1-sol-high" {
		t.Fatalf("name=%q err=%v", name, err)
	}
	args := strings.Join(preset["args"].([]string), "\x00")
	for _, want := range []string{"confine", "--env\x00OPENCODE_PERMISSION", "--env\x00OPENCODE_CONFIG_CONTENT", "--\x00/nix/opencode\x00--standalone\x00--auto"} {
		if !strings.Contains(args, want) {
			t.Errorf("args missing %q", strings.ReplaceAll(want, "\x00", " "))
		}
	}
	for _, banned := range []string{"--home-bind", "API_KEY", "--env\x00\x00"} {
		if strings.Contains(args, banned) {
			t.Errorf("a login-based provider must not expose %q: %s", banned, strings.ReplaceAll(args, "\x00", " "))
		}
	}
	cfg := preset["env"].(map[string]string)["OPENCODE_CONFIG_CONTENT"]
	for _, want := range []string{`"model":"openai/gpt-6.1-sol"`, `"reasoningEffort":"high"`, `"resource":"openai"`} {
		if !strings.Contains(cfg, want) {
			t.Errorf("inline config missing %q: %s", want, cfg)
		}
	}
	for _, banned := range []string{"apiKey", "baseURL", "package"} {
		if strings.Contains(cfg, banned) {
			t.Errorf("the built-in provider must not be redefined (%q): %s", banned, cfg)
		}
	}
	if _, _, ok := ProbeCommand(preset); !ok {
		t.Fatal("an openai agent must be probed like any opencode agent")
	}
}

func TestOpenAIPresetWithoutEffortLeavesTheModelDefault(t *testing.T) {
	c := testConfig()
	c.OpenCode = "/nix/opencode"
	name, preset, err := AgentPreset(c, "/x", "/state/town", "opencode:openai/gpt-6-luna", nil)
	if err != nil || name != "opencode-openai-gpt-6-luna" {
		t.Fatalf("name=%q err=%v", name, err)
	}
	if cfg := preset["env"].(map[string]string)["OPENCODE_CONFIG_CONTENT"]; strings.Contains(cfg, "reasoningEffort") || !strings.Contains(cfg, `"model":"openai/gpt-6-luna"`) {
		t.Fatalf("unexpected config: %s", cfg)
	}
	if got := AgentEnvNames([]string{"opencode:openai/gpt-6-luna", "opencode:openai/gpt-6.1-sol:high"}, nil); len(got) != 0 {
		t.Fatalf("a login-based provider needs no environment variable, got %v", got)
	}
}

func TestAnthropicPresetUsesTheAgentsOwnLogin(t *testing.T) {
	c := testConfig()
	c.OpenCode, c.NativeHome = "/nix/opencode", "/home/u"
	name, preset, err := AgentPreset(c, "/nix/gastown-run", "/state/town", "opencode:anthropic/claude-haiku-5-5", nil)
	if err != nil || name != "opencode-anthropic-claude-haiku-5-5" {
		t.Fatalf("name=%q err=%v", name, err)
	}
	args := strings.Join(preset["args"].([]string), "\x00")
	for _, banned := range []string{"--home-bind", "API_KEY", "CLAUDE_CODE_OAUTH_TOKEN", "--env\x00\x00"} {
		if strings.Contains(args, banned) {
			t.Errorf("a login-based provider must not expose %q: %s", banned, strings.ReplaceAll(args, "\x00", " "))
		}
	}
	cfg := preset["env"].(map[string]string)["OPENCODE_CONFIG_CONTENT"]
	for _, want := range []string{`"model":"anthropic/claude-haiku-5-5"`, `"resource":"anthropic"`} {
		if !strings.Contains(cfg, want) {
			t.Errorf("inline config missing %q: %s", want, cfg)
		}
	}
	for _, banned := range []string{"apiKey", "baseURL", "package", "reasoningEffort"} {
		if strings.Contains(cfg, banned) {
			t.Errorf("the built-in provider must not be redefined (%q): %s", banned, cfg)
		}
	}
	if _, _, ok := ProbeCommand(preset); !ok {
		t.Fatal("an anthropic agent must be probed like any opencode agent")
	}
	if got := AgentEnvNames([]string{"opencode:anthropic/claude-sonnet-5-5"}, nil); len(got) != 0 {
		t.Fatalf("a login-based provider needs no environment variable, got %v", got)
	}
}

func TestAgentEnvNamesCoverEveryProviderAKeyIsNeededFor(t *testing.T) {
	got := AgentEnvNames([]string{"codex:m:low", "opencode:nvidia/m"}, []string{"EXTRA_KEY"})
	if strings.Join(got, ",") != "EXTRA_KEY,NVIDIA_API_KEY" {
		t.Fatalf("got %v", got)
	}
}

func TestProbeCommandTurnsAnOpenCodePresetIntoAOneShotRun(t *testing.T) {
	c := testConfig()
	c.OpenCode, c.NativeHome = "/nix/opencode", "/home/u"
	_, preset, err := AgentPreset(c, "/nix/gastown-run", "/state/town", "opencode:nvidia/nvidia/nemotron-3-ultra-550b-a55b", nil)
	if err != nil {
		t.Fatal(err)
	}
	cmd, env, ok := ProbeCommand(preset)
	if !ok || cmd.Name != "/nix/gastown-run" {
		t.Fatalf("probe not built: %+v ok=%v", cmd, ok)
	}
	args := strings.Join(cmd.Args, "\x00")
	if !strings.Contains(args, "--\x00/nix/opencode\x00run\x00--standalone\x00--auto\x00") || strings.HasSuffix(args, "--standalone\x00--auto") {
		t.Fatalf("expected a one-shot run, got %q", strings.ReplaceAll(args, "\x00", " "))
	}
	if env["OPENCODE_CONFIG_CONTENT"] == "" {
		t.Fatal("the probe must carry the same inline config as the agent")
	}
	_, codexPreset, _ := AgentPreset(c, "/nix/gastown-run", "/state/town", "codex:m:low", nil)
	if _, _, ok := ProbeCommand(codexPreset); ok {
		t.Fatal("codex agents use subscription quota and are not probed")
	}
}

func TestProbeVerdictReadsTheProviderAnswer(t *testing.T) {
	if ok, _ := ProbeVerdict("> build · x\nok\n"); !ok {
		t.Fatal("a plain ok answer is healthy")
	}
	ok, why := ProbeVerdict("Error: The model 'x' has reached its end of life on 2026-08-07 and is no longer available.")
	if ok || !strings.Contains(why, "end of life") {
		t.Fatalf("EOL must be unhealthy with the reason: %v %q", ok, why)
	}
	if ok, _ := ProbeVerdict("Error: Provider request failed with HTTP 404: 404 page not found"); ok {
		t.Fatal("404 must be unhealthy")
	}
	if ok, _ := ProbeVerdict(""); ok {
		t.Fatal("no answer must be unhealthy")
	}
}

func TestSwarmEnvironmentCarriesOnlyTheProviderKeysTheAgentsNeed(t *testing.T) {
	t.Setenv("NVIDIA_API_KEY", "nv-secret")
	t.Setenv("GROQ_API_KEY", "groq-secret")
	t.Setenv("AWS_SECRET_ACCESS_KEY", "leak")
	f := &swarmFake{}
	s := newSwarm(t, f, "opencode:nvidia/nvidia/nemotron-3-ultra-550b-a55b", "codex:m:low")
	text := strings.Join(s.env(), "\n")
	if !strings.Contains(text, "NVIDIA_API_KEY=nv-secret") {
		t.Fatal("the opencode provider key must reach the processes that start the agents")
	}
	for _, leak := range []string{"GROQ_API_KEY", "AWS_SECRET_ACCESS_KEY"} {
		if strings.Contains(text, leak) {
			t.Fatalf("%s must not be forwarded", leak)
		}
	}
}

func gitRefIn(t *testing.T, repo string, args ...string) string {
	t.Helper()
	return gitIn(t, repo, args...)
}

func TestAllGatedIgnoresBranchesWithoutChangesAndBlocksOnPendingWork(t *testing.T) {
	f := &swarmFake{esc: `[]`, mail: `[]`, polecats: `[]`}
	state := "closed"
	exec := func(c Command) (Result, error) {
		if strings.HasPrefix(filepath.Base(c.Name)+" "+strings.Join(c.Args, " "), "bd show") {
			return Result{Stdout: []byte(`[{"id":"toy-1","status":"` + state + `"}]`)}, nil
		}
		return f.exec(c)
	}
	s := newSwarm(t, f, "codex:m1:low")
	s.R.Exec = fnExec(exec)
	rigWithBranch(t, s)
	main := strings.TrimSpace(gitRefIn(t, s.RigRepo(), "rev-parse", "main"))
	gitRefIn(t, s.RigRepo(), "branch", "polecat/idle/toy-9+zz", main)

	st := s.loadState()
	if s.allGated(st) {
		t.Fatal("a branch with commits and no verdict is pending work")
	}
	st = s.Tick(time.Now())
	if !s.allGated(st) {
		t.Fatalf("once the changed branch is gated, an empty identity branch must not block: %+v", st.Gated)
	}
	state = "open"
	gitRefIn(t, s.RigRepo(), "update-ref", "refs/heads/polecat/b/toy-2+aa", strings.TrimSpace(gitRefIn(t, s.RigRepo(), "rev-parse", "polecat/a/toy-1+x")))
	if s.allGated(s.loadState()) {
		t.Fatal("a branch whose task is still open and has no verdict is pending")
	}
}

func TestShouldFinishDoesNotWaitForeverOnAnUnexplainedBranch(t *testing.T) {
	now := time.Date(2026, 11, 5, 12, 0, 0, 0, time.UTC)
	quiet := 4 * time.Minute
	done := WatchState{Complete: true, LastActivity: now.Add(-10 * time.Minute)}
	cases := []struct {
		name     string
		st       WatchState
		gated    bool
		active   bool
		wantStop bool
	}{
		{"complete and every branch gated", WatchState{Complete: true, LastActivity: now}, true, false, true},
		{"complete, unexplained branch, but quiet for long", done, false, false, true},
		{"complete, unexplained branch, recent activity", WatchState{Complete: true, LastActivity: now.Add(-time.Minute)}, false, false, false},
		{"complete but workers still active", done, true, true, false},
		{"not complete", WatchState{LastActivity: now.Add(-time.Hour)}, true, false, false},
	}
	for _, tc := range cases {
		if got := ShouldFinish(&tc.st, now, quiet, tc.gated, tc.active); got != tc.wantStop {
			t.Errorf("%s: got %v want %v", tc.name, got, tc.wantStop)
		}
	}
}

func TestRulesTellTheMayorWhichPathsAreProtected(t *testing.T) {
	s := newSwarm(t, &swarmFake{}, "codex:m1:low")
	s.Cfg.Protect = []string{"main.go", "cmd/"}
	rules := s.rules()
	for _, want := range []string{"main.go, cmd/", "gt escalate -s HIGH", "gt sling <bead> toy --merge=local", "Never start tmux"} {
		if !strings.Contains(rules, want) {
			t.Errorf("rules missing %q", want)
		}
	}
}

func TestClaudePresetUsesOnlyTheSubscriptionTokenAndIsConfined(t *testing.T) {
	t.Setenv("ANTHROPIC_API_KEY", "sk-leak")
	c := testConfig()
	c.Claude, c.NativeHome = "/nix/claude", "/home/u"
	name, preset, err := AgentPreset(c, "/nix/gastown-run", "/state/town", "claude:sonnet", []string{"EXTRA_KEY"})
	if err != nil || name != "claude-sonnet" {
		t.Fatalf("name=%q err=%v", name, err)
	}
	args := strings.Join(preset["args"].([]string), "\x00")
	for _, want := range []string{"confine", "--prepare-claude", "--env\x00CLAUDE_CODE_OAUTH_TOKEN", "--\x00/nix/claude\x00--dangerously-skip-permissions\x00--model\x00sonnet"} {
		if !strings.Contains(args, want) {
			t.Errorf("args missing %q", strings.ReplaceAll(want, "\x00", " "))
		}
	}
	if strings.Contains(args, "--home-bind") {
		t.Error("claude must not bind any part of the real home: a refresh inside the sandbox could rotate the user's login away")
	}
	for _, leak := range []string{"ANTHROPIC_API_KEY", "sk-leak", "ANTHROPIC_AUTH_TOKEN"} {
		if strings.Contains(args, leak) || strings.Contains(fmt.Sprint(preset["env"]), leak) {
			t.Errorf("%s must never reach the claude agent", leak)
		}
	}
	if preset["prompt_mode"] != "arg" || preset["ready_prompt_prefix"] != "❯ " {
		t.Errorf("prompt mode/prefix wrong: %v %v", preset["prompt_mode"], preset["ready_prompt_prefix"])
	}
	names, _ := preset["process_names"].([]string)
	if !strings.Contains(strings.Join(names, ","), "claude") {
		t.Errorf("process_names must include claude: %v", names)
	}
}

func TestClaudePresetNeedsTheBinaryAndAModel(t *testing.T) {
	c := testConfig()
	c.NativeHome = "/home/u"
	if _, _, err := AgentPreset(c, "/x", "/state/town", "claude:sonnet", nil); err == nil {
		t.Fatal("claude without GASTOWN_CLAUDE must be refused")
	}
	c.Claude = "/nix/claude"
	if _, _, err := AgentPreset(c, "/x", "/state/town", "claude:", nil); err == nil {
		t.Fatal("claude without a model must be refused")
	}
}

func TestSwarmEnvironmentNeverForwardsAnthropicKeys(t *testing.T) {
	t.Setenv("ANTHROPIC_API_KEY", "sk-leak")
	f := &swarmFake{}
	s := newSwarm(t, f, "claude:sonnet")
	if strings.Contains(strings.Join(s.env(), "\n"), "ANTHROPIC") {
		t.Fatal("anthropic keys must not be forwarded to the swarm environment")
	}
}

func TestClaudePresetIsNotProbed(t *testing.T) {
	c := testConfig()
	c.Claude, c.NativeHome = "/nix/claude", "/home/u"
	_, preset, _ := AgentPreset(c, "/nix/gastown-run", "/state/town", "claude:opus", nil)
	if _, _, ok := ProbeCommand(preset); ok {
		t.Fatal("claude agents use subscription quota and are not probed")
	}
}

func TestSwarmEnvironmentForwardsTheClaudeSubscriptionToken(t *testing.T) {
	t.Setenv("CLAUDE_CODE_OAUTH_TOKEN", "tok-sub")
	t.Setenv("ANTHROPIC_API_KEY", "sk-leak")
	s := newSwarm(t, &swarmFake{}, "claude:sonnet")
	text := strings.Join(s.env(), "\n")
	if !strings.Contains(text, "CLAUDE_CODE_OAUTH_TOKEN=tok-sub") || strings.Contains(text, "ANTHROPIC") {
		t.Fatalf("only the subscription token may be forwarded: %q", text)
	}
}

func TestOllamaCloudPresetIsConfinedStandaloneAndNeverEmbedsTheKey(t *testing.T) {
	t.Setenv("OLLAMA_API_KEY", "ol-secret")
	c := testConfig()
	c.OpenCode, c.NativeHome = "/nix/opencode", "/home/u"
	name, preset, err := AgentPreset(c, "/nix/gastown-run", "/state/town", "opencode:ollama-cloud/glm-5.3-flash", nil)
	if err != nil || name != "opencode-ollama-cloud-glm-5-3-flash" {
		t.Fatalf("name=%q err=%v", name, err)
	}
	args := strings.Join(preset["args"].([]string), "\x00")
	for _, want := range []string{"--env\x00OLLAMA_API_KEY", "--\x00/nix/opencode\x00--standalone\x00--auto"} {
		if !strings.Contains(args, want) {
			t.Errorf("args missing %q", strings.ReplaceAll(want, "\x00", " "))
		}
	}
	if strings.Contains(args, "--home-bind") || strings.Contains(args, "ol-secret") {
		t.Error("ollama-cloud must not bind the home or carry the key in argv")
	}
	cfg := preset["env"].(map[string]string)["OPENCODE_CONFIG_CONTENT"]
	for _, want := range []string{`"model":"ollama-cloud/glm-5.3-flash"`, `{env:OLLAMA_API_KEY}`, `https://ollama.com/v1`} {
		if !strings.Contains(cfg, want) {
			t.Errorf("inline config missing %q: %s", want, cfg)
		}
	}
	if strings.Contains(cfg, "ol-secret") {
		t.Error("the key must never be embedded in the inline config")
	}
	if got := AgentEnvNames([]string{"opencode:ollama-cloud/glm-5.3-flash"}, nil); len(got) != 1 || got[0] != "OLLAMA_API_KEY" {
		t.Errorf("env names = %v", got)
	}
}

func TestEveryAgentKindGetsThePolecatContractReadOnly(t *testing.T) {
	c := testConfig()
	c.OpenCode, c.Claude, c.PolecatContract = "/nix/opencode", "/nix/claude", "/nix/store/x/share/gastown/polecat-odd.md"
	for spec, dest := range map[string]string{"codex:m:low": ".codex/AGENTS.md", "claude:sonnet": ".claude/CLAUDE.md", "opencode:nvidia/m": ".config/opencode/AGENTS.md"} {
		_, preset, err := AgentPreset(c, "/nix/gastown-run", "/state/town", spec, nil)
		if err != nil {
			t.Fatal(err)
		}
		args := strings.Join(preset["args"].([]string), "\x00")
		if !strings.Contains(args, "--ro-file\x00"+c.PolecatContract+"="+dest) {
			t.Errorf("%s: contract not mounted at %s: %q", spec, dest, strings.ReplaceAll(args, "\x00", " "))
		}
	}
	c.PolecatContract = ""
	_, preset, _ := AgentPreset(c, "/nix/gastown-run", "/state/town", "codex:m:low", nil)
	if strings.Contains(strings.Join(preset["args"].([]string), " "), "--ro-file") {
		t.Error("without a contract file no mount is added")
	}
}

func TestPolecatContractStatesTheWorkerRules(t *testing.T) {
	data, err := os.ReadFile("polecat-odd.md")
	if err != nil {
		t.Fatal(err)
	}
	text := string(data)
	for _, rule := range []string{"gt hook", "Never launch subagents", "RED", "GREEN", "Change only the files the bead requires", ".beads/",
		"Never move, rename or restructure", "gt escalate -s HIGH", "gt done", "re-runs every check", "ignores this file"} {
		if !strings.Contains(text, rule) {
			t.Errorf("contract is missing %q", rule)
		}
	}
}

func TestUpWritesTheMayorOfTheCurrentChainsBeforeStartingIt(t *testing.T) {
	f := &swarmFake{esc: `[]`, mail: `[]`, polecats: `[]`}
	s := probingSwarm(t, f, "opencode:anthropic/claude-sonnet-5-5", "opencode:anthropic/claude-haiku-5-5")
	s.Cfg.DoltPort = 45999
	s.Cfg.Chains["mayor"] = []string{"opencode:anthropic/claude-opus-5-5"}
	stale := `{"type":"town-settings","version":1,"role_agents":{"mayor":"claude-opus","polecat":"claude-sonnet"}}`
	path := filepath.Join(s.Town(), "settings", "config.json")
	if err := os.WriteFile(path, []byte(stale), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := s.Up(); err != nil {
		t.Fatal(err)
	}
	var settings struct {
		RoleAgents map[string]string `json:"role_agents"`
	}
	if err := json.Unmarshal([]byte(readFile(t, path)), &settings); err != nil {
		t.Fatal(err)
	}
	if settings.RoleAgents["mayor"] != "opencode-anthropic-claude-opus-5-5" || settings.RoleAgents["polecat"] != "opencode-anthropic-claude-sonnet-5-5" {
		t.Fatalf("the mayor must start with the configured chains, got %v", settings.RoleAgents)
	}
	registry := readFile(t, filepath.Join(s.Town(), "settings", "agents.json"))
	if !strings.Contains(registry, `"opencode-anthropic-claude-opus-5-5"`) {
		t.Fatalf("the registry must hold the mayor agent before it starts: %s", registry)
	}
}

func TestTickResetsAnActiveAgentThatLeftTheChainWithoutReportingASwitch(t *testing.T) {
	f := &swarmFake{esc: `[]`, mail: `[]`, polecats: `[]`}
	s := probingSwarm(t, f, "claude:haiku", "opencode:openai/gpt-6.1-terra")
	s.R.Config.Claude = "/nix/claude"
	state := `{"active":{"polecat":"claude-sonnet"},"cooldowns":{}}`
	if err := os.WriteFile(filepath.Join(s.Dir(), "watch.json"), []byte(state), 0o600); err != nil {
		t.Fatal(err)
	}
	st := s.Tick(time.Date(2026, 11, 5, 12, 0, 0, 0, time.UTC))
	if st.Active["polecat"] != "claude-haiku" {
		t.Fatalf("the active agent must follow the configured chain, got %q", st.Active["polecat"])
	}
	if strings.Contains(titlesOf(t, s), "Switched worker agent") {
		t.Fatalf("an agent that merely left the chain is not a fallback: %s", titlesOf(t, s))
	}
	cfg := readFile(t, filepath.Join(s.Town(), "settings", "config.json"))
	if !strings.Contains(cfg, `"polecat": "claude-haiku"`) {
		t.Fatalf("settings not rewritten:\n%s", cfg)
	}
}

func TestUpTurnsOffTheConfiguredDaemonPatrolsAndKeepsTheRest(t *testing.T) {
	f := &swarmFake{esc: `[]`, mail: `[]`, polecats: `[]`}
	s := probingSwarm(t, f, "opencode:anthropic/claude-sonnet-5-5")
	s.Cfg.DoltPort = 45998
	s.R.Config.DisabledPatrols = []string{"witness"}
	path := filepath.Join(s.Town(), "mayor", "daemon.json")
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		t.Fatal(err)
	}
	original := `{"type":"daemon-patrol-config","version":1,"patrols":{"refinery":{"enabled":true,"interval":"5m"},"witness":{"enabled":true,"interval":"5m","rigs":["toy"]}}}`
	if err := os.WriteFile(path, []byte(original), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := s.Up(); err != nil {
		t.Fatal(err)
	}
	var cfg struct {
		Type    string `json:"type"`
		Patrols map[string]struct {
			Enabled  bool     `json:"enabled"`
			Interval string   `json:"interval"`
			Rigs     []string `json:"rigs"`
		} `json:"patrols"`
	}
	if err := json.Unmarshal([]byte(readFile(t, path)), &cfg); err != nil {
		t.Fatal(err)
	}
	if cfg.Patrols["witness"].Enabled || cfg.Patrols["witness"].Interval != "5m" || len(cfg.Patrols["witness"].Rigs) != 1 {
		t.Fatalf("the witness patrol must be off with its other fields intact: %+v", cfg.Patrols["witness"])
	}
	if !cfg.Patrols["refinery"].Enabled || cfg.Type != "daemon-patrol-config" {
		t.Fatalf("the other patrols must stay as they were: %+v", cfg)
	}
}

func TestUpRestoresDeclaredWitnessInExistingTown(t *testing.T) {
	s := probingSwarm(t, &swarmFake{esc: `[]`, mail: `[]`, polecats: `[]`}, "claude:haiku")
	s.Cfg.DoltPort = 45998
	env := map[string]string{"HOME": "/home/u", "GASTOWN_GT": "/g", "GASTOWN_BD": "/b", "GASTOWN_TMUX": "/t", "GASTOWN_CODEX": "/c", "GASTOWN_BWRAP": "/w", "GASTOWN_BASH": "/sh", "GASTOWN_TOOL_PATH": "/tp", "GASTOWN_SYSTEM_PATH": "/sp", "GASTOWN_ENABLE_WITNESS": "1", "GASTOWN_DISABLED_PATROLS": "wisp_reaper"}
	env["HOME"] = t.TempDir()
	env["GASTOWN_CLAUDE"] = "/claude"
	env["GASTOWN_STATE"] = s.R.Config.State
	c, err := ConfigFromEnv(func(k string) string { return env[k] })
	if err != nil {
		t.Fatal(err)
	}
	s.R.Config = c
	path := filepath.Join(s.Town(), "mayor", "daemon.json")
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(`{"patrols":{"witness":{"enabled":false,"interval":"5m"},"wisp_reaper":{"enabled":true},"refinery":{"enabled":false}}}`), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := s.Up(); err != nil {
		t.Fatal(err)
	}
	var got struct{ Patrols map[string]map[string]any }
	if err := json.Unmarshal([]byte(readFile(t, path)), &got); err != nil {
		t.Fatal(err)
	}
	if got.Patrols["witness"]["enabled"] != true || got.Patrols["witness"]["interval"] != "5m" || got.Patrols["wisp_reaper"]["enabled"] != false || got.Patrols["refinery"]["enabled"] != false {
		t.Fatalf("unexpected patrol state: %v", got.Patrols)
	}
}

func TestUpLeavesTheDaemonConfigAloneWhenNoPatrolIsDisabled(t *testing.T) {
	f := &swarmFake{esc: `[]`, mail: `[]`, polecats: `[]`}
	s := probingSwarm(t, f, "opencode:anthropic/claude-sonnet-5-5")
	s.Cfg.DoltPort = 45997
	path := filepath.Join(s.Town(), "mayor", "daemon.json")
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		t.Fatal(err)
	}
	original := `{"patrols":{"witness":{"enabled":true}}}`
	if err := os.WriteFile(path, []byte(original), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := s.Up(); err != nil {
		t.Fatal(err)
	}
	if got := readFile(t, path); got != original {
		t.Fatalf("daemon.json must be untouched, got %s", got)
	}
}
