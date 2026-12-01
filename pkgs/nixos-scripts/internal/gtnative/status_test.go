package gtnative

import (
	"bytes"
	"context"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func statusFixture(t *testing.T, appliedSpec string) string {
	t.Helper()
	state := t.TempDir()
	writeFile(t, filepath.Join(state, "town", "mayor", "rigs.json"), `{"rigs":{"gastown":{"beads":{"prefix":"gt"}}}}`)
	writeFile(t, filepath.Join(state, "town", ".events.jsonl"), "")
	if err := os.MkdirAll(filepath.Join(state, "tmux"), 0o755); err != nil {
		t.Fatalf("mkdir tmux: %v", err)
	}
	writeFile(t, filepath.Join(state, "tmux", "gastown-abc123"), "")
	if appliedSpec != "" {
		writeFile(t, filepath.Join(state, "applied-spec.json"), appliedSpec)
	}
	return state
}

// statusHandler answers the probes of a healthy town.
func statusHandler(pane string, environment string, activeEnter string) func(Command) (Result, error) {
	return func(cmd Command) (Result, error) {
		switch cmd.Name {
		case "systemctl":
			return Result{Stdout: fmt.Sprintf("ActiveState=active\nSubState=running\nEnvironment=%s\nActiveEnterTimestamp=%s\n", environment, activeEnter)}, nil
		case "gt":
			switch cmd.Args[0] {
			case "convoy":
				return Result{Stdout: `[{"id":"hq-cv-1","title":"Work: T1","status":"open","completed":0,"total":2}]`}, nil
			case "status":
				return Result{Stdout: `{"name":"beads","location":"/state/town","daemon":{"running":true},"dolt":{"up":true}}`}, nil
			case "polecat":
				return Result{Stdout: `[{"rig":"gastown","name":"furiosa","state":"working","issue":"gt-bead1"}]`}, nil
			}
		case "tmux":
			if cmd.Args[2] == "list-panes" {
				return Result{Stdout: "gastown:0.0\n"}, nil
			}
			return Result{Stdout: pane}, nil
		case "journalctl":
			return Result{}, nil
		}
		return Result{ExitCode: 127}, fmt.Errorf("unexpected command: %s", cmd)
	}
}

const unitStart = "Mon 2026-12-01 10:00:00 UTC"

func TestStatusDetectsQuotaErrorInTownPane(t *testing.T) {
	state := statusFixture(t, `{"profile":"anthropic/claude"}`)
	runner := &fakeRunner{handler: statusHandler("Error: The usage limit has been reached\n", "", unitStart)}

	var stdout, stderr bytes.Buffer
	code := Status(context.Background(), runner, StatusOptions{StateDir: state}, &stdout, &stderr)

	if code != ExitViolation {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitViolation, stdout.String(), stderr.String())
	}
	out := stdout.String()
	if !strings.Contains(out, "usage limit") {
		t.Fatalf("stdout %q does not report the quota error", out)
	}
	if !strings.Contains(out, "quota") {
		t.Fatalf("stdout %q does not label the quota finding", out)
	}
}

func TestStatusDetectsQuotaErrorInJournal(t *testing.T) {
	state := statusFixture(t, `{"profile":"anthropic/claude"}`)
	runner := &fakeRunner{handler: func(cmd Command) (Result, error) {
		if cmd.Name == "journalctl" {
			return Result{Stdout: "polecat: Error: 429 Too Many Requests\n"}, nil
		}
		return statusHandler("", "", unitStart)(cmd)
	}}

	var stdout, stderr bytes.Buffer
	code := Status(context.Background(), runner, StatusOptions{StateDir: state}, &stdout, &stderr)

	if code != ExitViolation {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitViolation, stdout.String(), stderr.String())
	}
	if !strings.Contains(stdout.String(), "429") {
		t.Fatalf("stdout %q does not report the journal quota error", stdout.String())
	}
}

func TestStatusDetectsPendingProfileRestart(t *testing.T) {
	state := statusFixture(t, `{"profile":"anthropic/sonnet"}`)
	runner := &fakeRunner{handler: statusHandler("all good\n", "GASTOWN_PROVIDER_PROFILE=anthropic/claude", unitStart)}

	var stdout, stderr bytes.Buffer
	code := Status(context.Background(), runner, StatusOptions{StateDir: state}, &stdout, &stderr)

	if code != ExitOK {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitOK, stdout.String(), stderr.String())
	}
	out := stdout.String()
	if !strings.Contains(out, "profile pending restart") {
		t.Fatalf("stdout %q does not report the pending profile restart", out)
	}
	if !strings.Contains(out, "anthropic/claude") || !strings.Contains(out, "anthropic/sonnet") {
		t.Fatalf("stdout %q does not show the declared and the applied profile", out)
	}
}

func TestStatusReportsHealthyTown(t *testing.T) {
	state := statusFixture(t, `{"profile":"anthropic/claude"}`)
	runner := &fakeRunner{handler: statusHandler("all good\n", "GASTOWN_PROVIDER_PROFILE=anthropic/claude", unitStart)}

	var stdout, stderr bytes.Buffer
	code := Status(context.Background(), runner, StatusOptions{StateDir: state}, &stdout, &stderr)

	if code != ExitOK {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitOK, stdout.String(), stderr.String())
	}
	out := stdout.String()
	for _, want := range []string{"town:", "unit:", "profile:", "convoy:", "polecat:"} {
		if !strings.Contains(out, want) {
			t.Fatalf("stdout %q does not contain %q", out, want)
		}
	}
	if strings.Contains(out, "profile pending restart") {
		t.Fatalf("stdout %q reports a pending restart for a matching profile", out)
	}
}

func TestStatusReportsFailedProbe(t *testing.T) {
	state := statusFixture(t, `{"profile":"anthropic/claude"}`)
	runner := &fakeRunner{handler: func(cmd Command) (Result, error) {
		if cmd.Name == "gt" && cmd.Args[0] == "polecat" {
			return Result{Stderr: "gt: unknown rig gastown\n", ExitCode: 1}, nil
		}
		return statusHandler("all good\n", "GASTOWN_PROVIDER_PROFILE=anthropic/claude", unitStart)(cmd)
	}}

	var stdout, stderr bytes.Buffer
	code := Status(context.Background(), runner, StatusOptions{StateDir: state, Rig: "gastown"}, &stdout, &stderr)

	if code != ExitError {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitError, stdout.String(), stderr.String())
	}
	out := stdout.String()
	if !strings.Contains(out, "gt polecat list gastown --json") {
		t.Fatalf("stdout %q does not name the failed probe", out)
	}
	if !strings.Contains(out, "unknown rig gastown") {
		t.Fatalf("stdout %q does not carry the error cause of the failed probe", out)
	}
}

func TestStatusIgnoresEventsOlderThanTheUnitStart(t *testing.T) {
	state := statusFixture(t, `{"profile":"anthropic/claude"}`)
	writeFile(t, filepath.Join(state, "town", ".events.jsonl"),
		"{\"ts\":\"2020-01-01T00:00:00Z\",\"type\":\"agent\",\"payload\":{\"message\":\"usage limit reached\"}}\n")
	runner := &fakeRunner{handler: statusHandler("all good\n", "GASTOWN_PROVIDER_PROFILE=anthropic/claude", unitStart)}

	var stdout, stderr bytes.Buffer
	code := Status(context.Background(), runner, StatusOptions{StateDir: state}, &stdout, &stderr)

	if code != ExitOK {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitOK, stdout.String(), stderr.String())
	}
	if !strings.Contains(stdout.String(), "newer than") {
		t.Fatalf("stdout %q does not report the time cutoff", stdout.String())
	}
}

func TestStatusScansEventsWithoutAUnitStartTime(t *testing.T) {
	state := statusFixture(t, `{"profile":"anthropic/claude"}`)
	writeFile(t, filepath.Join(state, "town", ".events.jsonl"),
		"{\"ts\":\"2020-01-01T00:00:00Z\",\"type\":\"agent\",\"payload\":{\"message\":\"usage limit reached\"}}\n")
	runner := &fakeRunner{handler: statusHandler("all good\n", "GASTOWN_PROVIDER_PROFILE=anthropic/claude", "")}

	var stdout, stderr bytes.Buffer
	code := Status(context.Background(), runner, StatusOptions{StateDir: state}, &stdout, &stderr)

	if code != ExitViolation {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitViolation, stdout.String(), stderr.String())
	}
	if !strings.Contains(stdout.String(), "no time cutoff") {
		t.Fatalf("stdout %q does not say that every event was considered", stdout.String())
	}
}

func TestStatusSurvivesMissingTmuxAndJournalctl(t *testing.T) {
	state := statusFixture(t, `{"profile":"anthropic/claude"}`)
	runner := &fakeRunner{handler: func(cmd Command) (Result, error) {
		switch cmd.Name {
		case "tmux", "journalctl":
			return Result{}, fmt.Errorf("%s: executable file not found", cmd.Name)
		}
		return statusHandler("all good\n", "GASTOWN_PROVIDER_PROFILE=anthropic/claude", unitStart)(cmd)
	}}

	var stdout, stderr bytes.Buffer
	code := Status(context.Background(), runner, StatusOptions{StateDir: state}, &stdout, &stderr)

	if code != ExitOK {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitOK, stdout.String(), stderr.String())
	}
	if !strings.Contains(stdout.String(), "town:") {
		t.Fatalf("stdout %q does not report the town", stdout.String())
	}
}

func TestStatusReadsTmuxThroughTheTownSocketDirectory(t *testing.T) {
	state := statusFixture(t, `{"profile":"anthropic/claude"}`)
	runner := &fakeRunner{handler: statusHandler("all good\n", "GASTOWN_PROVIDER_PROFILE=anthropic/claude", unitStart)}

	var stdout, stderr bytes.Buffer
	if code := Status(context.Background(), runner, StatusOptions{StateDir: state}, &stdout, &stderr); code != ExitOK {
		t.Fatalf("exit code = %d, want %d (stderr %q)", code, ExitOK, stderr.String())
	}

	captures := runner.ranContaining("capture-pane")
	if len(captures) == 0 {
		t.Fatal("status did not capture any tmux pane")
	}
	if !strings.Contains(captures[0], "-p -S -40") {
		t.Fatalf("capture command = %q, want the documented pane capture flags", captures[0])
	}
	for _, cmd := range runner.ranCommands() {
		if cmd.Name != "tmux" {
			continue
		}
		if !strings.Contains(strings.Join(cmd.Env, " "), "TMUX_TMPDIR="+filepath.Join(state, "tmux")) {
			t.Fatalf("tmux command %q does not set TMUX_TMPDIR", cmd)
		}
		for _, entry := range cmd.Env {
			if strings.HasPrefix(entry, "GT_TMUX_SOCKET=") {
				t.Fatalf("tmux command %q sets GT_TMUX_SOCKET", cmd)
			}
		}
	}
}
