package gtnative

import (
	"encoding/json"
	"os"
	"path/filepath"
	"testing"
)

func TestPrepareClaudeHomeSeedsTrustAndOnboarding(t *testing.T) {
	home := t.TempDir()
	project := filepath.Join(t.TempDir(), "work")

	if err := PrepareClaudeHome(home, project); err != nil {
		t.Fatalf("PrepareClaudeHome: %v", err)
	}

	statePath := filepath.Join(home, ".claude.json")
	doc := readJSON(t, statePath)
	if got := doc["hasCompletedOnboarding"]; got != true {
		t.Errorf("hasCompletedOnboarding = %v, want true", got)
	}
	projects, ok := doc["projects"].(map[string]any)
	if !ok {
		t.Fatalf("projects missing or wrong type: %#v", doc["projects"])
	}
	entry, ok := projects[project].(map[string]any)
	if !ok {
		t.Fatalf("trust entry missing for %q: %#v", project, projects)
	}
	for _, key := range []string{"hasTrustDialogAccepted", "hasCompletedProjectOnboarding"} {
		if entry[key] != true {
			t.Errorf("project trust %s = %v, want true", key, entry[key])
		}
	}
	if entry["projectOnboardingSeenCount"] != float64(0) {
		t.Errorf("projectOnboardingSeenCount = %v, want 0", entry["projectOnboardingSeenCount"])
	}
	if _, ok := entry["allowedTools"]; !ok {
		t.Errorf("allowedTools missing from trust entry")
	}

	settings := readJSON(t, filepath.Join(home, ".claude", "settings.json"))
	if settings["skipDangerousModePermissionPrompt"] != true {
		t.Errorf("skipDangerousModePermissionPrompt = %v, want true", settings["skipDangerousModePermissionPrompt"])
	}
}

func TestPrepareClaudeHomeIsIdempotentAndPreservesKeys(t *testing.T) {
	home := t.TempDir()
	project := filepath.Join(t.TempDir(), "work")

	statePath := filepath.Join(home, ".claude.json")
	seed := map[string]any{
		"userID": "existing-user",
		"projects": map[string]any{
			"/other/project": map[string]any{"hasTrustDialogAccepted": false},
		},
	}
	writeJSON(t, statePath, seed)

	if err := PrepareClaudeHome(home, project); err != nil {
		t.Fatalf("first PrepareClaudeHome: %v", err)
	}
	first := readJSON(t, statePath)
	if first["userID"] != "existing-user" {
		t.Errorf("userID not preserved: %v", first["userID"])
	}
	projects := first["projects"].(map[string]any)
	if _, ok := projects["/other/project"]; !ok {
		t.Errorf("other project entry not preserved")
	}

	firstBytes, err := os.ReadFile(statePath)
	if err != nil {
		t.Fatalf("read state: %v", err)
	}
	if err := PrepareClaudeHome(home, project); err != nil {
		t.Fatalf("second PrepareClaudeHome: %v", err)
	}
	secondBytes, err := os.ReadFile(statePath)
	if err != nil {
		t.Fatalf("read state: %v", err)
	}
	if string(firstBytes) != string(secondBytes) {
		t.Errorf("PrepareClaudeHome is not idempotent:\nfirst:  %s\nsecond: %s", firstBytes, secondBytes)
	}
}

func TestPrepareClaudeHomeResolvesSymlinkedProject(t *testing.T) {
	home := t.TempDir()
	realDir := t.TempDir()
	link := filepath.Join(t.TempDir(), "link")
	if err := os.Symlink(realDir, link); err != nil {
		t.Fatalf("symlink: %v", err)
	}

	if err := PrepareClaudeHome(home, link); err != nil {
		t.Fatalf("PrepareClaudeHome: %v", err)
	}

	doc := readJSON(t, filepath.Join(home, ".claude.json"))
	projects := doc["projects"].(map[string]any)
	if _, ok := projects[realDir]; !ok {
		t.Errorf("trust entry keyed by symlink %q, want real path %q: %#v", link, realDir, projects)
	}
	if _, ok := projects[link]; ok {
		t.Errorf("trust entry unexpectedly keyed by unresolved symlink path")
	}
}

func TestPrepareClaudeHomeRefusesRelativePaths(t *testing.T) {
	home := t.TempDir()
	if err := PrepareClaudeHome(home, "relative/project"); err == nil {
		t.Errorf("relative project accepted, want error")
	}
	if err := PrepareClaudeHome("relative/home", filepath.Join(t.TempDir(), "work")); err == nil {
		t.Errorf("relative home accepted, want error")
	}
}

func TestClaudePrepareMainRejectsBadArgs(t *testing.T) {
	for _, args := range [][]string{nil, {"only-home"}} {
		if code := ClaudePrepareMain(args, &discardWriter{}, &discardWriter{}); code != ExitError {
			t.Errorf("ClaudePrepareMain(%v) = %d, want ExitError", args, code)
		}
	}
}

func readJSON(t *testing.T, path string) map[string]any {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("read %s: %v", path, err)
	}
	var doc map[string]any
	if err := json.Unmarshal(data, &doc); err != nil {
		t.Fatalf("unmarshal %s: %v", path, err)
	}
	return doc
}

func writeJSON(t *testing.T, path string, doc map[string]any) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		t.Fatalf("mkdir: %v", err)
	}
	data, err := json.Marshal(doc)
	if err != nil {
		t.Fatalf("marshal: %v", err)
	}
	if err := os.WriteFile(path, data, 0o600); err != nil {
		t.Fatalf("write: %v", err)
	}
}

type discardWriter struct{}

func (discardWriter) Write(p []byte) (int, error) { return len(p), nil }
