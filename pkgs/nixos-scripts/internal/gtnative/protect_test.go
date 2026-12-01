package gtnative

import (
	"bytes"
	"context"
	"strings"
	"testing"
)

func TestProtectListsProtectedPathsAndFails(t *testing.T) {
	runner := &fakeRunner{handler: func(cmd Command) (Result, error) {
		return Result{Stdout: "docs/gastown.md\nshared/opencode/permissions.nix\nsrc/main.go\n"}, nil
	}}

	var stdout, stderr bytes.Buffer
	code := Protect(context.Background(), runner, ProtectOptions{
		Repo:      "/repo",
		Base:      "main",
		Protected: []string{"docs/", "shared/opencode/permissions.nix"},
	}, &stdout, &stderr)

	if code != ExitViolation {
		t.Fatalf("exit code = %d, want %d", code, ExitViolation)
	}
	out := stdout.String()
	if !strings.Contains(out, "docs/gastown.md") {
		t.Fatalf("stdout %q does not list the protected directory hit", out)
	}
	if !strings.Contains(out, "shared/opencode/permissions.nix") {
		t.Fatalf("stdout %q does not list the protected file hit", out)
	}
	if strings.Contains(out, "src/main.go") {
		t.Fatalf("stdout %q lists an unprotected path", out)
	}
	if !strings.Contains(stderr.String(), "protected paths touched") {
		t.Fatalf("stderr %q does not report the violation", stderr.String())
	}
}

func TestProtectIsStrictlyReadOnly(t *testing.T) {
	runner := &fakeRunner{handler: func(cmd Command) (Result, error) {
		return Result{Stdout: "src/main.go\n"}, nil
	}}

	var stdout, stderr bytes.Buffer
	code := Protect(context.Background(), runner, ProtectOptions{
		Repo:      "/repo",
		Base:      "main",
		Protected: []string{"docs/"},
	}, &stdout, &stderr)

	if code != ExitOK {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitOK, stdout.String(), stderr.String())
	}
	ran := runner.ran()
	if len(ran) != 1 {
		t.Fatalf("ran %d commands (%v), want exactly one read-only git diff", len(ran), ran)
	}
	if ran[0] != "git diff --name-only origin/main..HEAD" {
		t.Fatalf("command = %q, want %q", ran[0], "git diff --name-only origin/main..HEAD")
	}
	if strings.Contains(strings.Join(ran, " "), "reset") {
		t.Fatalf("protect ran a resetting command: %v", ran)
	}
	if !strings.Contains(stdout.String(), "no protected paths touched") {
		t.Fatalf("stdout %q does not report a clean result", stdout.String())
	}
}

func TestProtectFailsWhenGitDiffFails(t *testing.T) {
	runner := &fakeRunner{handler: func(cmd Command) (Result, error) {
		return Result{Stderr: "fatal: ambiguous argument 'origin/main..HEAD'\n", ExitCode: 128}, nil
	}}

	var stdout, stderr bytes.Buffer
	code := Protect(context.Background(), runner, ProtectOptions{
		Repo: "/repo",
		Base: "main",
	}, &stdout, &stderr)

	if code != ExitError {
		t.Fatalf("exit code = %d, want %d", code, ExitError)
	}
	if !strings.Contains(stderr.String(), "git diff failed") {
		t.Fatalf("stderr %q does not report the git failure", stderr.String())
	}
}
