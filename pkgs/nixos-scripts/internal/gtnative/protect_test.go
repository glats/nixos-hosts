package gtnative

import (
	"bytes"
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestProtectListsProtectedPathsAndFails(t *testing.T) {
	runner := &fakeRunner{handler: func(cmd Command) (Result, error) {
		return Result{Stdout: "docs/gastown.md\x00shared/opencode/permissions.nix\x00src/main.go\x00"}, nil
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
	if ran[0] != "git diff --name-only --no-renames -z origin/main..HEAD" {
		t.Fatalf("command = %q, want %q", ran[0], "git diff --name-only --no-renames -z origin/main..HEAD")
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

// protectRepo builds a repository with one commit and an origin/main ref.
func protectRepo(t *testing.T) string {
	t.Helper()
	gitAvailable(t)
	repo := filepath.Join(t.TempDir(), "repo")
	if err := os.MkdirAll(repo, 0o755); err != nil {
		t.Fatalf("mkdir %s: %v", repo, err)
	}
	runGit(t, repo, "init", "--quiet", "--initial-branch", "main", ".")
	runGit(t, repo, "config", "user.email", "test@example.com")
	runGit(t, repo, "config", "user.name", "Test")
	return repo
}

func TestProtectRefusesRenamedProtectedFile(t *testing.T) {
	repo := protectRepo(t)
	writeFile(t, filepath.Join(repo, "main.go"), "package main\n")
	runGit(t, repo, "add", "main.go")
	runGit(t, repo, "commit", "--quiet", "-m", "first")
	runGit(t, repo, "update-ref", "refs/remotes/origin/main", "HEAD")
	runGit(t, repo, "mv", "main.go", "other.go")
	runGit(t, repo, "commit", "--quiet", "-m", "rename")

	var stdout, stderr bytes.Buffer
	code := Protect(context.Background(), ExecRunner{}, ProtectOptions{
		Repo:      repo,
		Base:      "main",
		Protected: []string{"main.go"},
	}, &stdout, &stderr)

	if code != ExitViolation {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitViolation, stdout.String(), stderr.String())
	}
	if !strings.Contains(stdout.String(), "main.go") {
		t.Fatalf("stdout %q does not list the renamed protected file", stdout.String())
	}
}

func TestProtectRefusesNonASCIIProtectedFile(t *testing.T) {
	repo := protectRepo(t)
	writeFile(t, filepath.Join(repo, "docs", "señal.md"), "one\n")
	runGit(t, repo, "add", ".")
	runGit(t, repo, "commit", "--quiet", "-m", "first")
	runGit(t, repo, "update-ref", "refs/remotes/origin/main", "HEAD")
	writeFile(t, filepath.Join(repo, "docs", "señal.md"), "two\n")
	runGit(t, repo, "commit", "--quiet", "-am", "second")

	var stdout, stderr bytes.Buffer
	code := Protect(context.Background(), ExecRunner{}, ProtectOptions{
		Repo:      repo,
		Base:      "main",
		Protected: []string{"docs/señal.md"},
	}, &stdout, &stderr)

	if code != ExitViolation {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitViolation, stdout.String(), stderr.String())
	}
	if !strings.Contains(stdout.String(), "señal.md") {
		t.Fatalf("stdout %q does not list the protected non-ASCII file", stdout.String())
	}
}

func TestProtectRefusesNonASCIIFileInProtectedDirectory(t *testing.T) {
	repo := protectRepo(t)
	writeFile(t, filepath.Join(repo, "docs", "café.md"), "one\n")
	runGit(t, repo, "add", ".")
	runGit(t, repo, "commit", "--quiet", "-m", "first")
	runGit(t, repo, "update-ref", "refs/remotes/origin/main", "HEAD")
	writeFile(t, filepath.Join(repo, "docs", "café.md"), "two\n")
	runGit(t, repo, "commit", "--quiet", "-am", "second")

	var stdout, stderr bytes.Buffer
	code := Protect(context.Background(), ExecRunner{}, ProtectOptions{
		Repo:      repo,
		Base:      "main",
		Protected: []string{"docs/"},
	}, &stdout, &stderr)

	if code != ExitViolation {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitViolation, stdout.String(), stderr.String())
	}
	if !strings.Contains(stdout.String(), "café.md") {
		t.Fatalf("stdout %q does not list the non-ASCII file of the protected directory", stdout.String())
	}
}
