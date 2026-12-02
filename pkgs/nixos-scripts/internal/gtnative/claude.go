package gtnative

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
)

// PrepareClaudeHome answers Claude Code's first-run dialogs (onboarding, theme,
// workspace trust, bypass-permissions notice) in an isolated agent home so a
// headless patrol never stops at them. Existing settings are preserved and it
// is idempotent. The trust entry is keyed by the resolved real path of project,
// matching the path Claude Code resolves for the workspace.
func PrepareClaudeHome(home, project string) error {
	if !filepath.IsAbs(home) {
		return fmt.Errorf("home path must be absolute: %s", home)
	}
	if !filepath.IsAbs(project) {
		return fmt.Errorf("project path must be absolute: %s", project)
	}
	resolved, err := filepath.EvalSymlinks(project)
	if err == nil {
		project = resolved
	}

	state := filepath.Join(home, ".claude.json")
	doc := map[string]any{}
	if data, err := os.ReadFile(state); err == nil {
		_ = json.Unmarshal(data, &doc)
	}
	doc["hasCompletedOnboarding"] = true
	doc["theme"] = "dark"
	projects, _ := doc["projects"].(map[string]any)
	if projects == nil {
		projects = map[string]any{}
	}
	entry, _ := projects[project].(map[string]any)
	if entry == nil {
		entry = map[string]any{}
	}
	entry["hasTrustDialogAccepted"] = true
	entry["hasCompletedProjectOnboarding"] = true
	entry["projectOnboardingSeenCount"] = float64(0)
	if _, ok := entry["allowedTools"]; !ok {
		entry["allowedTools"] = []any{}
	}
	projects[project] = entry
	doc["projects"] = projects
	if err := writeJSONAtomic(state, doc); err != nil {
		return err
	}

	settingsPath := filepath.Join(home, ".claude", "settings.json")
	settings := map[string]any{}
	if data, err := os.ReadFile(settingsPath); err == nil {
		_ = json.Unmarshal(data, &settings)
	}
	settings["theme"] = "dark"
	settings["skipDangerousModePermissionPrompt"] = true
	return writeJSONAtomic(settingsPath, settings)
}

// ClaudePrepareMain is the entry point of the gt-bwrap-prepare command: it
// seeds the isolated agent home so a Claude Code patrol starts unattended.
func ClaudePrepareMain(args []string, stdout, stderr io.Writer) int {
	if len(args) != 2 {
		fmt.Fprintln(stderr, "usage: gt-bwrap-prepare <home> <project>")
		return ExitError
	}
	if err := PrepareClaudeHome(args[0], args[1]); err != nil {
		fmt.Fprintf(stderr, "gt-bwrap-prepare: %v\n", err)
		return ExitError
	}
	return ExitOK
}

// writeJSONAtomic writes doc to path atomically so concurrent agents sharing
// one agent home never observe a torn file.
func writeJSONAtomic(path string, doc map[string]any) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	data, err := json.MarshalIndent(doc, "", "  ")
	if err != nil {
		return err
	}
	data = append(data, '\n')
	tmp, err := os.CreateTemp(filepath.Dir(path), filepath.Base(path)+".tmp-*")
	if err != nil {
		return err
	}
	tmpName := tmp.Name()
	if _, err := tmp.Write(data); err != nil {
		tmp.Close()
		os.Remove(tmpName)
		return err
	}
	if err := tmp.Chmod(0o600); err != nil {
		tmp.Close()
		os.Remove(tmpName)
		return err
	}
	if err := tmp.Close(); err != nil {
		os.Remove(tmpName)
		return err
	}
	return os.Rename(tmpName, path)
}
