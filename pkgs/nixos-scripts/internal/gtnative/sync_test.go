package gtnative

import (
	"bytes"
	"context"
	"fmt"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// hybridRunner runs git for real and answers every other command with the
// fake, so the mirror contract is proven against real git without ever
// touching a live town.
type hybridRunner struct {
	real Runner
	fake Runner
}

func (h hybridRunner) Run(ctx context.Context, cmd Command) (Result, error) {
	if cmd.Name == "git" {
		return h.real.Run(ctx, cmd)
	}
	return h.fake.Run(ctx, cmd)
}

// LookPath resolves the tools through the fake side.
func (h hybridRunner) LookPath(file string) (string, error) {
	return h.fake.LookPath(file)
}

// gitAvailable skips the test when git is not installed.
func gitAvailable(t *testing.T) {
	t.Helper()
	if _, err := exec.LookPath("git"); err != nil {
		t.Skip("git is not available")
	}
}

// runGit runs git in dir and fails the test when it errors.
func runGit(t *testing.T, dir string, args ...string) string {
	t.Helper()
	cmd := exec.Command("git", args...)
	cmd.Dir = dir
	out, err := cmd.CombinedOutput()
	if err != nil {
		t.Fatalf("git %s: %v\n%s", strings.Join(args, " "), err, out)
	}
	return strings.TrimSpace(string(out))
}

// mirrorFixture builds a repository with one commit pushed to a bare mirror
// that lives in the town state directory.
func mirrorFixture(t *testing.T, state string) (origin, repo string) {
	t.Helper()
	gitAvailable(t)
	origin = filepath.Join(state, "origin.git")
	repo = filepath.Join(t.TempDir(), "repo")
	runGit(t, state, "init", "--quiet", "--bare", origin)
	runGit(t, state, "init", "--quiet", repo)
	runGit(t, repo, "config", "user.email", "test@example.com")
	runGit(t, repo, "config", "user.name", "Test")
	writeFile(t, filepath.Join(repo, "a.txt"), "one\n")
	runGit(t, repo, "add", "a.txt")
	runGit(t, repo, "commit", "--quiet", "-m", "one")
	runGit(t, repo, "branch", "-M", "main")
	runGit(t, repo, "push", "--quiet", origin, "main")
	runGit(t, origin, "symbolic-ref", "HEAD", "refs/heads/main")
	return origin, repo
}

func TestDispatchFastForwardsTheMirror(t *testing.T) {
	state := t.TempDir()
	origin, repo := mirrorFixture(t, state)

	// A commit that only the repository has: the mirror must catch up.
	writeFile(t, filepath.Join(repo, "b.txt"), "two\n")
	runGit(t, repo, "add", "b.txt")
	runGit(t, repo, "commit", "--quiet", "-m", "two")

	writeFile(t, filepath.Join(state, "town", "mayor", "rigs.json"), `{"rigs":{"gastown":{"beads":{"prefix":"gt"}}}}`)
	doc := filepath.Join(t.TempDir(), "feature.md")
	writeFile(t, doc, "## Tasks\n\n- [ ] T1 | S1 | Depends: none | Ready task.\n")

	fake := &fakeRunner{handler: func(cmd Command) (Result, error) {
		switch cmd.Name {
		case "bd":
			switch cmd.Args[0] {
			case "list":
				return Result{Stdout: "[]\n"}, nil
			case "create":
				return Result{Stdout: "gt-bead1\n"}, nil
			}
			return Result{}, nil
		case "gt":
			return Result{}, nil
		}
		return Result{ExitCode: 127}, fmt.Errorf("unexpected command: %s", cmd)
	}}
	runner := hybridRunner{real: ExecRunner{}, fake: fake}

	var stdout, stderr bytes.Buffer
	code := Dispatch(context.Background(), runner, DispatchOptions{
		StateDir: state,
		Repo:     repo,
		Doc:      doc,
		Base:     "main",
	}, &stdout, &stderr)

	if code != ExitOK {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitOK, stdout.String(), stderr.String())
	}
	originTip := runGit(t, origin, "rev-parse", "refs/heads/main")
	repoTip := runGit(t, repo, "rev-parse", "refs/heads/main")
	if originTip != repoTip {
		t.Fatalf("mirror tip %s does not match the repository tip %s", originTip, repoTip)
	}
	if len(fake.ranContaining("bd create")) != 1 {
		t.Fatalf("dispatch did not create exactly one bead: %v", fake.ran())
	}
}

func TestDispatchRefusesToOverwriteMirrorWork(t *testing.T) {
	state := t.TempDir()
	origin, repo := mirrorFixture(t, state)

	// A worker commits into the mirror: the repository does not have it.
	worker := filepath.Join(t.TempDir(), "worker")
	runGit(t, state, "clone", "--quiet", "--branch", "main", origin, worker)
	runGit(t, worker, "config", "user.email", "worker@example.com")
	runGit(t, worker, "config", "user.name", "Worker")
	writeFile(t, filepath.Join(worker, "w.txt"), "work\n")
	runGit(t, worker, "add", "w.txt")
	runGit(t, worker, "commit", "--quiet", "-m", "worker")
	runGit(t, worker, "push", "--quiet", "origin", "main")
	workerTip := runGit(t, origin, "rev-parse", "refs/heads/main")

	writeFile(t, filepath.Join(state, "town", "mayor", "rigs.json"), `{"rigs":{"gastown":{"beads":{"prefix":"gt"}}}}`)
	doc := filepath.Join(t.TempDir(), "feature.md")
	writeFile(t, doc, "## Tasks\n\n- [ ] T1 | S1 | Depends: none | Ready task.\n")

	fake := &fakeRunner{handler: func(cmd Command) (Result, error) {
		return Result{ExitCode: 127}, fmt.Errorf("unexpected command: %s", cmd)
	}}
	runner := hybridRunner{real: ExecRunner{}, fake: fake}

	var stdout, stderr bytes.Buffer
	code := Dispatch(context.Background(), runner, DispatchOptions{
		StateDir: state,
		Repo:     repo,
		Doc:      doc,
		Base:     "main",
	}, &stdout, &stderr)

	if code != ExitRefused {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitRefused, stdout.String(), stderr.String())
	}
	if !strings.Contains(stderr.String(), "git -C "+repo+" fetch "+origin+" main") {
		t.Fatalf("stderr %q does not print the review command", stderr.String())
	}
	if got := runGit(t, origin, "rev-parse", "refs/heads/main"); got != workerTip {
		t.Fatalf("mirror tip %s changed to %s: accepted work was overwritten", workerTip, got)
	}
	if len(fake.ran()) != 0 {
		t.Fatalf("refused dispatch still ran %v", fake.ran())
	}
}
