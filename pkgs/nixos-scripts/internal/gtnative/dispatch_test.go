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

const dispatchDoc = `## Tasks

- [x] T0 | S1 | Depends: none | Already done.
- [ ] T1 | S1 | Depends: T0 | Ready task.
- [ ] T2 | S1 | Depends: T1 | Blocked task.
`

func dispatchFixture(t *testing.T) (stateDir, repoDir, docPath string) {
	t.Helper()
	root := t.TempDir()
	stateDir = filepath.Join(root, "town-state")
	repoDir = filepath.Join(root, "repo")
	docPath = filepath.Join(root, "feature.md")

	writeFile(t, filepath.Join(stateDir, "town", "mayor", "rigs.json"), `{"rigs":{"gastown":{"beads":{"prefix":"gt"}}}}`)
	writeFile(t, filepath.Join(stateDir, "origin.git", "HEAD"), "ref: refs/heads/main\n")
	writeFile(t, docPath, dispatchDoc)
	if err := os.MkdirAll(filepath.Join(stateDir, "origin.git", "refs"), 0o755); err != nil {
		t.Fatalf("mkdir: %v", err)
	}
	return stateDir, repoDir, docPath
}

func gitHandler(t *testing.T, mergeBaseExit int) func(Command) (Result, error) {
	t.Helper()
	return func(cmd Command) (Result, error) {
		switch {
		case cmd.Name == "git" && cmd.Args[0] == "rev-parse":
			return Result{Stdout: "0123456789abcdef\n"}, nil
		case cmd.Name == "git" && cmd.Args[0] == "merge-base":
			return Result{ExitCode: mergeBaseExit}, nil
		}
		return Result{ExitCode: 127}, fmt.Errorf("unexpected command: %s", cmd)
	}
}

// beadStore simulates the beads database of a town.
type beadStore struct {
	labels map[string]string
	seq    int
	failAt int
}

func (s *beadStore) handle(cmd Command) (Result, error) {
	switch cmd.Args[0] {
	case "list":
		label := argValue(cmd.Args, "--label")
		if id, ok := s.labels[label]; ok {
			return Result{Stdout: fmt.Sprintf("[{\"id\":%q,\"labels\":[%q]}]", id, label)}, nil
		}
		return Result{Stdout: "[]"}, nil
	case "create":
		s.seq++
		if s.failAt == s.seq {
			return Result{Stderr: "dolt is not running\n", ExitCode: 1}, nil
		}
		id := fmt.Sprintf("gt-bead%d", s.seq)
		s.labels[argValue(cmd.Args, "--labels")] = id
		return Result{Stdout: id + "\n"}, nil
	}
	return Result{}, nil
}

// argValue returns the value that follows a flag.
func argValue(args []string, flag string) string {
	for i, arg := range args {
		if arg == flag && i+1 < len(args) {
			return args[i+1]
		}
	}
	return ""
}

func TestDispatchRefusesDivergedMirror(t *testing.T) {
	stateDir, repoDir, docPath := dispatchFixture(t)

	runner := &fakeRunner{handler: func(cmd Command) (Result, error) {
		switch {
		case cmd.Name == "git" && cmd.Args[0] == "rev-parse":
			return Result{Stdout: "0123456789abcdef\n"}, nil
		case cmd.Name == "git" && cmd.Args[0] == "merge-base":
			return Result{ExitCode: 1}, nil
		}
		return Result{ExitCode: 127}, fmt.Errorf("unexpected command: %s", cmd)
	}}

	var stdout, stderr bytes.Buffer
	code := Dispatch(context.Background(), runner, DispatchOptions{
		StateDir: stateDir,
		Repo:     repoDir,
		Doc:      docPath,
		Base:     "main",
	}, &stdout, &stderr)

	if code != ExitRefused {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitRefused, stdout.String(), stderr.String())
	}
	errOut := stderr.String()
	wantFetch := fmt.Sprintf("git -C %s fetch %s main", repoDir, filepath.Join(stateDir, "origin.git"))
	if !strings.Contains(errOut, wantFetch) {
		t.Fatalf("stderr %q does not contain the review command %q", errOut, wantFetch)
	}
	if !strings.Contains(errOut, "log HEAD..FETCH_HEAD") {
		t.Fatalf("stderr %q does not contain the log review command", errOut)
	}
	for _, ran := range runner.ran() {
		if strings.Contains(ran, "fetch") || strings.HasPrefix(ran, "bd ") || strings.HasPrefix(ran, "gt ") {
			t.Fatalf("refused dispatch still mutated state: %q", ran)
		}
	}
}

func TestDispatchDryRunPlansWithoutMutating(t *testing.T) {
	stateDir, repoDir, docPath := dispatchFixture(t)

	runner := &fakeRunner{handler: gitHandler(t, 0)}

	var stdout, stderr bytes.Buffer
	code := Dispatch(context.Background(), runner, DispatchOptions{
		StateDir: stateDir,
		Repo:     repoDir,
		Doc:      docPath,
		Base:     "main",
		DryRun:   true,
	}, &stdout, &stderr)

	if code != ExitOK {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitOK, stdout.String(), stderr.String())
	}
	plan := stdout.String()
	for _, want := range []string{
		"plan: bd create",
		"plan: bd dep add",
		"plan: gt convoy create",
		"plan: gt sling --no-convoy",
	} {
		if !strings.Contains(plan, want) {
			t.Fatalf("dry-run plan %q does not contain %q", plan, want)
		}
	}
	for _, ran := range runner.ran() {
		if strings.Contains(ran, "fetch") || strings.HasPrefix(ran, "bd create") || strings.HasPrefix(ran, "bd dep") || strings.HasPrefix(ran, "gt ") {
			t.Fatalf("dry run executed a mutating command: %q", ran)
		}
	}
}

func TestDispatchCreatesBeadsDepsConvoyAndSlingsReadyTasks(t *testing.T) {
	stateDir, repoDir, docPath := dispatchFixture(t)

	beads := 0
	runner := &fakeRunner{handler: func(cmd Command) (Result, error) {
		switch cmd.Name {
		case "git":
			switch cmd.Args[0] {
			case "rev-parse":
				return Result{Stdout: "0123456789abcdef\n"}, nil
			case "merge-base", "fetch":
				return Result{}, nil
			}
		case "bd":
			if want := filepath.Join(stateDir, "town", "gastown"); cmd.Dir != want {
				t.Errorf("bd %s cwd = %q, want rig database at %q", cmd.Args[0], cmd.Dir, want)
			}
			switch cmd.Args[0] {
			case "list":
				return Result{Stdout: "[]"}, nil
			case "create":
				beads++
				return Result{Stdout: fmt.Sprintf("gt-bead%d\n", beads)}, nil
			case "dep":
				return Result{}, nil
			}
		case "gt":
			return Result{}, nil
		}
		return Result{ExitCode: 127}, fmt.Errorf("unexpected command: %s", cmd)
	}}

	var stdout, stderr bytes.Buffer
	code := Dispatch(context.Background(), runner, DispatchOptions{
		StateDir: stateDir,
		Repo:     repoDir,
		Doc:      docPath,
		Base:     "main",
	}, &stdout, &stderr)

	if code != ExitOK {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitOK, stdout.String(), stderr.String())
	}

	creates := runner.ranContaining("bd create")
	if len(creates) != 2 {
		t.Fatalf("bd create ran %d times (%v), want 2", len(creates), creates)
	}
	if !strings.Contains(creates[0], "T1") || !strings.Contains(creates[1], "T2") {
		t.Fatalf("bd create did not follow document order: %v", creates)
	}

	deps := runner.ranContaining("bd dep add")
	if len(deps) != 1 {
		t.Fatalf("bd dep add ran %d times (%v), want 1", len(deps), deps)
	}
	if !strings.Contains(deps[0], "gt-bead2 gt-bead1") {
		t.Fatalf("bd dep add = %q, want the dependent bead before the blocker", deps[0])
	}

	convoys := runner.ranContaining("gt convoy create")
	if len(convoys) != 1 {
		t.Fatalf("gt convoy create ran %d times (%v), want 1", len(convoys), convoys)
	}
	if !strings.Contains(convoys[0], "--merge mr") || !strings.Contains(convoys[0], "--base-branch main") {
		t.Fatalf("gt convoy create = %q, want the merge queue and the base branch", convoys[0])
	}
	if !strings.Contains(convoys[0], "gt-bead1") || !strings.Contains(convoys[0], "gt-bead2") {
		t.Fatalf("gt convoy create = %q, want every created bead", convoys[0])
	}

	slings := runner.ranContaining("gt sling")
	if len(slings) != 1 {
		t.Fatalf("gt sling ran %d times (%v), want 1", len(slings), slings)
	}
	if !strings.Contains(slings[0], "--no-convoy gt-bead1 gastown") {
		t.Fatalf("gt sling = %q, want the ready bead slung without a second convoy", slings[0])
	}
}

func TestDispatchRefusesTaskWithoutDepends(t *testing.T) {
	stateDir, repoDir, _ := dispatchFixture(t)
	docPath := filepath.Join(t.TempDir(), "feature.md")
	writeFile(t, docPath, "## Tasks\n\n- [ ] T1 | S1 | No depends field here.\n")

	runner := &fakeRunner{handler: gitHandler(t, 0)}

	var stdout, stderr bytes.Buffer
	code := Dispatch(context.Background(), runner, DispatchOptions{
		StateDir: stateDir,
		Repo:     repoDir,
		Doc:      docPath,
		Base:     "main",
	}, &stdout, &stderr)

	if code != ExitRefused {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitRefused, stdout.String(), stderr.String())
	}
	if !strings.Contains(stderr.String(), "Depends") {
		t.Fatalf("stderr %q does not report the missing Depends field", stderr.String())
	}
	for _, ran := range runner.ran() {
		if strings.HasPrefix(ran, "bd ") || strings.HasPrefix(ran, "gt ") {
			t.Fatalf("refused dispatch still created state: %q", ran)
		}
	}
}

func TestDispatchRefusesUnknownDependency(t *testing.T) {
	stateDir, repoDir, _ := dispatchFixture(t)
	docPath := filepath.Join(t.TempDir(), "feature.md")
	writeFile(t, docPath, "## Tasks\n\n- [ ] T1 | S1 | Depends: T9 | Task with an unknown dependency.\n")

	runner := &fakeRunner{handler: gitHandler(t, 0)}

	var stdout, stderr bytes.Buffer
	code := Dispatch(context.Background(), runner, DispatchOptions{
		StateDir: stateDir,
		Repo:     repoDir,
		Doc:      docPath,
		Base:     "main",
	}, &stdout, &stderr)

	if code != ExitRefused {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitRefused, stdout.String(), stderr.String())
	}
	if !strings.Contains(stderr.String(), "T9") {
		t.Fatalf("stderr %q does not name the unknown dependency", stderr.String())
	}
	for _, ran := range runner.ran() {
		if strings.Contains(ran, "fetch") || strings.HasPrefix(ran, "bd ") || strings.HasPrefix(ran, "gt ") {
			t.Fatalf("refused dispatch still mutated state: %q", ran)
		}
	}
}

func TestDispatchAcceptsDependencyOnCheckedTask(t *testing.T) {
	stateDir, repoDir, docPath := dispatchFixture(t)

	runner := &fakeRunner{handler: func(cmd Command) (Result, error) {
		switch cmd.Name {
		case "git":
			switch cmd.Args[0] {
			case "rev-parse":
				return Result{Stdout: "0123456789abcdef\n"}, nil
			case "merge-base", "fetch":
				return Result{}, nil
			}
		case "bd":
			switch cmd.Args[0] {
			case "list":
				return Result{Stdout: "[]"}, nil
			case "create":
				return Result{Stdout: "gt-bead1\n"}, nil
			}
			return Result{}, nil
		case "gt":
			return Result{}, nil
		}
		return Result{ExitCode: 127}, fmt.Errorf("unexpected command: %s", cmd)
	}}

	var stdout, stderr bytes.Buffer
	code := Dispatch(context.Background(), runner, DispatchOptions{
		StateDir: stateDir,
		Repo:     repoDir,
		Doc:      docPath,
		Base:     "main",
	}, &stdout, &stderr)

	if code != ExitOK {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitOK, stdout.String(), stderr.String())
	}
	slings := runner.ranContaining("gt sling")
	if len(slings) != 1 {
		t.Fatalf("gt sling ran %d times (%v), want the task whose dependency is done", len(slings), slings)
	}
}

func TestDispatchReusesBeadsOnRetry(t *testing.T) {
	stateDir, repoDir, docPath := dispatchFixture(t)

	store := &beadStore{labels: map[string]string{}, failAt: 2}
	first := &fakeRunner{handler: func(cmd Command) (Result, error) {
		if cmd.Name == "git" {
			switch cmd.Args[0] {
			case "rev-parse":
				return Result{Stdout: "0123456789abcdef\n"}, nil
			case "merge-base", "fetch":
				return Result{}, nil
			}
		}
		if cmd.Name == "bd" {
			return store.handle(cmd)
		}
		if cmd.Name == "gt" {
			return Result{}, nil
		}
		return Result{ExitCode: 127}, fmt.Errorf("unexpected command: %s", cmd)
	}}

	var stdout, stderr bytes.Buffer
	code := Dispatch(context.Background(), first, DispatchOptions{
		StateDir: stateDir,
		Repo:     repoDir,
		Doc:      docPath,
		Base:     "main",
	}, &stdout, &stderr)
	if code == ExitOK {
		t.Fatalf("the first dispatch did not fail (stdout %q)", stdout.String())
	}
	if len(store.labels) != 1 {
		t.Fatalf("the first dispatch left %d beads, want 1", len(store.labels))
	}

	store.failAt = 0
	second := &fakeRunner{handler: first.handler}
	stdout.Reset()
	stderr.Reset()
	code = Dispatch(context.Background(), second, DispatchOptions{
		StateDir: stateDir,
		Repo:     repoDir,
		Doc:      docPath,
		Base:     "main",
	}, &stdout, &stderr)
	if code != ExitOK {
		t.Fatalf("the retry failed with %d (stdout %q, stderr %q)", code, stdout.String(), stderr.String())
	}
	if creates := second.ranContaining("bd create"); len(creates) != 1 {
		t.Fatalf("the retry created %d beads (%v), want only the missing one", len(creates), creates)
	}
	slings := second.ranContaining("gt sling")
	if len(slings) != 1 || !strings.Contains(slings[0], "gt-bead1") {
		t.Fatalf("the retry did not reuse the first bead: %v", slings)
	}
	convoys := second.ranContaining("gt convoy create")
	if len(convoys) != 1 || !strings.Contains(convoys[0], "gt-bead1") {
		t.Fatalf("the retry convoy does not carry the reused bead: %v", convoys)
	}
}

func TestDispatchStopsWhenExistingBeadLookupFails(t *testing.T) {
	stateDir, repoDir, docPath := dispatchFixture(t)
	store := &beadStore{labels: map[string]string{}}
	runner := &fakeRunner{handler: func(cmd Command) (Result, error) {
		if cmd.Name == "git" {
			switch cmd.Args[0] {
			case "rev-parse":
				return Result{Stdout: "0123456789abcdef\n"}, nil
			case "merge-base", "fetch":
				return Result{}, nil
			}
		}
		if cmd.Name == "bd" {
			if cmd.Args[0] == "list" {
				return Result{ExitCode: 1, Stderr: "lookup unavailable"}, nil
			}
			return store.handle(cmd)
		}
		return Result{}, nil
	}}
	var stdout, stderr bytes.Buffer
	code := Dispatch(context.Background(), runner, DispatchOptions{
		StateDir: stateDir, Repo: repoDir, Doc: docPath, Base: "main",
	}, &stdout, &stderr)
	if code != ExitError || !strings.Contains(stderr.String(), "lookup unavailable") {
		t.Errorf("exit=%d, stderr=%q; want lookup error", code, stderr.String())
	}
	if len(store.labels) != 0 || len(runner.ranContaining("bd create")) != 0 || len(runner.ranContaining("gt ")) != 0 {
		t.Errorf("lookup failure still created work: stdout=%q, beads=%v", stdout.String(), store.labels)
	}
}

func TestDispatchStopsWhenBeadLookupFails(t *testing.T) {
	stateDir, repoDir, docPath := dispatchFixture(t)
	runner := &fakeRunner{handler: func(cmd Command) (Result, error) {
		if cmd.Name == "git" && cmd.Args[0] == "rev-parse" {
			return Result{Stdout: "0123456789abcdef\n"}, nil
		}
		if cmd.Name == "bd" && cmd.Args[0] == "list" {
			return Result{ExitCode: 1, Stderr: "lookup unavailable"}, nil
		}
		return Result{}, nil
	}}

	var stdout, stderr bytes.Buffer
	code := Dispatch(context.Background(), runner, DispatchOptions{
		StateDir: stateDir,
		Repo:     repoDir,
		Doc:      docPath,
		Base:     "main",
	}, &stdout, &stderr)
	if code != ExitError || !strings.Contains(stderr.String(), "lookup unavailable") {
		t.Errorf("exit code = %d, stderr = %q; want failure reporting the lookup error", code, stderr.String())
	}
	for _, cmd := range []string{"bd create", "bd dep", "gt convoy create", "gt sling"} {
		if ran := runner.ranContaining(cmd); len(ran) != 0 {
			t.Errorf("failed lookup still dispatched work: %v", ran)
		}
	}
}

func TestDispatchPreflightFailsWhenToolIsMissing(t *testing.T) {
	stateDir, repoDir, docPath := dispatchFixture(t)

	runner := &fakeRunner{handler: gitHandler(t, 0)}
	runner.lookPath = func(file string) (string, error) {
		if file == "bd" {
			return "", fmt.Errorf("exec: %q: executable file not found in $PATH", file)
		}
		return filepath.Join("/usr/bin", file), nil
	}

	var stdout, stderr bytes.Buffer
	code := Dispatch(context.Background(), runner, DispatchOptions{
		StateDir: stateDir,
		Repo:     repoDir,
		Doc:      docPath,
		Base:     "main",
	}, &stdout, &stderr)

	if code != ExitError {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitError, stdout.String(), stderr.String())
	}
	if !strings.Contains(stderr.String(), "bd") {
		t.Fatalf("stderr %q does not name the missing tool", stderr.String())
	}
	for _, ran := range runner.ran() {
		if strings.Contains(ran, "fetch") || strings.HasPrefix(ran, "bd ") || strings.HasPrefix(ran, "gt ") {
			t.Fatalf("the preflight failed but state was mutated: %q", ran)
		}
	}
}

func TestDispatchRefusesMissingBaseBranch(t *testing.T) {
	stateDir, repoDir, docPath := dispatchFixture(t)

	runner := &fakeRunner{handler: func(cmd Command) (Result, error) {
		if cmd.Name == "git" && cmd.Args[0] == "rev-parse" {
			return Result{Stderr: "fatal: ambiguous argument 'refs/heads/main'\n", ExitCode: 128}, nil
		}
		return Result{ExitCode: 127}, fmt.Errorf("unexpected command: %s", cmd)
	}}

	var stdout, stderr bytes.Buffer
	code := Dispatch(context.Background(), runner, DispatchOptions{
		StateDir: stateDir,
		Repo:     repoDir,
		Doc:      docPath,
		Base:     "main",
	}, &stdout, &stderr)

	if code != ExitError {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitError, stdout.String(), stderr.String())
	}
	if !strings.Contains(stderr.String(), "has no branch main") {
		t.Fatalf("stderr %q does not name the missing branch", stderr.String())
	}
}
