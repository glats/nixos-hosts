package gtnative

import (
	"bytes"
	"context"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

// preflightFixture builds the state directory of a town: the town root, the
// bare mirror and the rig registry.
func preflightFixture(t *testing.T, rigs string) string {
	t.Helper()
	state := filepath.Join(t.TempDir(), "towns", "reimbursement")
	for _, dir := range []string{
		filepath.Join(state, "town", "mayor"),
		filepath.Join(state, "origin.git"),
	} {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatalf("mkdir %s: %v", dir, err)
		}
	}
	writeFile(t, filepath.Join(state, "town", "mayor", "rigs.json"), rigs)
	return state
}

// preflightGates writes the merge-queue gates of a rig.
func preflightGates(t *testing.T, state, rig, gates string) {
	t.Helper()
	writeFile(t, filepath.Join(state, "town", rig, "config.json"), gates)
}

// preflightWrapper writes a fake sandbox wrapper in a directory and returns
// the directory, so the preflight finds it in the PATH of the unit.
func preflightWrapper(t *testing.T) string {
	t.Helper()
	dir := t.TempDir()
	path := filepath.Join(dir, "gt-bwrap-exec")
	writeFile(t, path, "#!/bin/sh\nexit 0\n")
	if err := os.Chmod(path, 0o755); err != nil {
		t.Fatalf("chmod %s: %v", path, err)
	}
	return dir
}

// preflightGate is the outcome of one gate execution.
type preflightGate struct {
	Stdout   string
	Stderr   string
	ExitCode int
	Err      error
}

// preflightHandler answers the probes of a preflight: the environment of the
// unit, the clone of the mirror and the gate executions.
func preflightHandler(t *testing.T, unitEnv string, gates map[string]preflightGate) func(Command) (Result, error) {
	t.Helper()
	return func(cmd Command) (Result, error) {
		switch {
		case cmd.Name == "systemctl":
			return Result{Stdout: "Environment=" + unitEnv + "\n"}, nil
		case cmd.Name == "git":
			destination := cmd.Args[len(cmd.Args)-1]
			if err := os.MkdirAll(destination, 0o755); err != nil {
				return Result{}, err
			}
			return Result{}, nil
		case cmd.Name == "sh" || strings.HasSuffix(cmd.Name, "gt-bwrap-exec"):
			gate := cmd.Args[len(cmd.Args)-1]
			outcome, ok := gates[gate]
			if !ok {
				return Result{}, fmt.Errorf("unexpected gate: %s", gate)
			}
			return Result{
				Stdout:   outcome.Stdout,
				Stderr:   outcome.Stderr,
				ExitCode: outcome.ExitCode,
			}, outcome.Err
		}
		return Result{ExitCode: 127}, fmt.Errorf("unexpected command: %s", cmd)
	}
}

// useFakeRunner makes the gt-bridge commands run with a fake runner for the
// duration of the test.
func useFakeRunner(t *testing.T, runner Runner) {
	t.Helper()
	previous := preflightRunner
	preflightRunner = func() Runner { return runner }
	t.Cleanup(func() { preflightRunner = previous })
}

// preflightClone returns the destination of the clone the preflight asked for.
func preflightClone(t *testing.T, runner *fakeRunner) string {
	t.Helper()
	for _, cmd := range runner.ranCommands() {
		if cmd.Name == "git" && len(cmd.Args) > 0 && cmd.Args[0] == "clone" {
			return cmd.Args[len(cmd.Args)-1]
		}
	}
	t.Fatalf("preflight did not clone the mirror: %v", runner.ran())
	return ""
}

// preflightSnapshot records the content of a directory tree.
func preflightSnapshot(t *testing.T, root string) map[string]string {
	t.Helper()
	snapshot := map[string]string{}
	err := filepath.WalkDir(root, func(path string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		relative, err := filepath.Rel(root, path)
		if err != nil {
			return err
		}
		if entry.IsDir() {
			snapshot[relative] = "<dir>"
			return nil
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		snapshot[relative] = string(data)
		return nil
	})
	if err != nil {
		t.Fatalf("walking %s: %v", root, err)
	}
	return snapshot
}

func TestPreflightRunsEveryGateInBothContexts(t *testing.T) {
	state := preflightFixture(t, `{"rigs":{"gastown":{"beads":{"prefix":"gt"}}}}`)
	preflightGates(t, state, "gastown", `{"merge_queue":{"gates":{
		"10-checks-1":{"cmd":"sh scripts/check","phase":"pre-merge"},
		"00-protect":{"cmd":"gt-bridge protect --repo . --base main","phase":"post-squash"}}}}`)
	wrapper := preflightWrapper(t)
	root := t.TempDir()
	unitEnv := "PATH=" + wrapper + " GASTOWN_ROOT=" + root + " GASTOWN_SYSTEM_PATH=" + wrapper
	runner := &fakeRunner{handler: preflightHandler(t, unitEnv, map[string]preflightGate{
		"sh scripts/check":                       {},
		"gt-bridge protect --repo . --base main": {},
	})}
	useFakeRunner(t, runner)

	var stdout, stderr bytes.Buffer
	code := Main([]string{"preflight", "--state", state}, &stdout, &stderr)
	if code != ExitOK {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitOK, stdout.String(), stderr.String())
	}

	out := stdout.String()
	for _, want := range []string{
		"gate 00-protect daemon: pass",
		"gate 00-protect sandbox: pass",
		"gate 10-checks-1 daemon: pass",
		"gate 10-checks-1 sandbox: pass",
	} {
		if !strings.Contains(out, want) {
			t.Fatalf("stdout %q does not contain %q", out, want)
		}
	}

	previous := -1
	for _, want := range []string{
		"gate 00-protect daemon: pass",
		"gate 00-protect sandbox: pass",
		"gate 10-checks-1 daemon: pass",
		"gate 10-checks-1 sandbox: pass",
	} {
		index := strings.Index(out, want)
		if index <= previous {
			t.Fatalf("stdout %q does not report the gates in sorted order", out)
		}
		previous = index
	}

	clone := preflightClone(t, runner)
	if !strings.HasPrefix(clone, root+string(os.PathSeparator)) {
		t.Fatalf("clone %q is not under the root of the town, so the sandbox cannot see it", clone)
	}
	if strings.HasPrefix(clone, state+string(os.PathSeparator)) {
		t.Fatalf("clone %q is inside the town state", clone)
	}
	for _, cmd := range runner.ranCommands() {
		if cmd.Name == "git" && len(cmd.Args) > 1 && cmd.Args[0] == "clone" {
			if cmd.Args[1] != "--quiet" {
				t.Fatalf("clone command = %q, want the quiet clone", cmd)
			}
			if !strings.Contains(cmd.String(), "main") {
				t.Fatalf("clone command = %q, want the main branch", cmd)
			}
			if !strings.Contains(cmd.String(), filepath.Join(state, "origin.git")) {
				t.Fatalf("clone command = %q, want the mirror of the town", cmd)
			}
		}
	}
}

func TestPreflightUsesTheSystemTempDirectoryWithoutATownRoot(t *testing.T) {
	state := preflightFixture(t, `{"rigs":{"gastown":{"beads":{"prefix":"gt"}}}}`)
	preflightGates(t, state, "gastown", `{"merge_queue":{"gates":{
		"00-protect":{"cmd":"gt-bridge protect --repo . --base main","phase":"post-squash"}}}}`)
	wrapper := preflightWrapper(t)
	unitEnv := "PATH=" + wrapper + " GASTOWN_SYSTEM_PATH=" + wrapper
	runner := &fakeRunner{handler: preflightHandler(t, unitEnv, map[string]preflightGate{
		"gt-bridge protect --repo . --base main": {},
	})}
	useFakeRunner(t, runner)

	var stdout, stderr bytes.Buffer
	if code := Main([]string{"preflight", "--state", state}, &stdout, &stderr); code != ExitOK {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitOK, stdout.String(), stderr.String())
	}
	clone := preflightClone(t, runner)
	if !strings.HasPrefix(clone, os.TempDir()+string(os.PathSeparator)) {
		t.Fatalf("clone %q is not in a scratch directory of the system", clone)
	}
}

func TestPreflightKeepsTheScratchOutOfTheTownState(t *testing.T) {
	state := preflightFixture(t, `{"rigs":{"gastown":{"beads":{"prefix":"gt"}}}}`)
	preflightGates(t, state, "gastown", `{"merge_queue":{"gates":{
		"00-protect":{"cmd":"gt-bridge protect --repo . --base main","phase":"post-squash"}}}}`)
	wrapper := preflightWrapper(t)
	unitEnv := "PATH=" + wrapper + " GASTOWN_ROOT=" + state + " GASTOWN_SYSTEM_PATH=" + wrapper
	runner := &fakeRunner{handler: preflightHandler(t, unitEnv, map[string]preflightGate{
		"gt-bridge protect --repo . --base main": {},
	})}
	useFakeRunner(t, runner)

	var stdout, stderr bytes.Buffer
	if code := Main([]string{"preflight", "--state", state}, &stdout, &stderr); code != ExitOK {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitOK, stdout.String(), stderr.String())
	}
	clone := preflightClone(t, runner)
	if strings.HasPrefix(clone, state+string(os.PathSeparator)) {
		t.Fatalf("clone %q is inside the town state", clone)
	}
}

func TestPreflightRemovesTheScratchDirectory(t *testing.T) {
	state := preflightFixture(t, `{"rigs":{"gastown":{"beads":{"prefix":"gt"}}}}`)
	preflightGates(t, state, "gastown", `{"merge_queue":{"gates":{
		"00-protect":{"cmd":"gt-bridge protect --repo . --base main","phase":"post-squash"}}}}`)
	wrapper := preflightWrapper(t)
	unitEnv := "PATH=" + wrapper + " GASTOWN_SYSTEM_PATH=" + wrapper
	runner := &fakeRunner{handler: preflightHandler(t, unitEnv, map[string]preflightGate{
		"gt-bridge protect --repo . --base main": {ExitCode: 1},
	})}
	useFakeRunner(t, runner)

	var stdout, stderr bytes.Buffer
	code := Main([]string{"preflight", "--state", state}, &stdout, &stderr)
	if code != ExitViolation {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitViolation, stdout.String(), stderr.String())
	}
	clone := preflightClone(t, runner)
	if _, err := os.Stat(clone); !os.IsNotExist(err) {
		t.Fatalf("scratch clone %q still exists after a failed gate", clone)
	}
}

func TestPreflightReadsTheUnitEnvironmentAndRunsTheGateInBothContexts(t *testing.T) {
	state := preflightFixture(t, `{"rigs":{"gastown":{"beads":{"prefix":"gt"}}}}`)
	preflightGates(t, state, "gastown", `{"merge_queue":{"gates":{
		"00-protect":{"cmd":"gt-bridge protect --repo . --base main","phase":"post-squash"}}}}`)
	wrapper := preflightWrapper(t)
	unitEnv := "PATH=" + wrapper + " GASTOWN_ROOT=/state GASTOWN_SYSTEM_PATH=" + wrapper + " HOME=/unit/home"
	runner := &fakeRunner{handler: preflightHandler(t, unitEnv, map[string]preflightGate{
		"gt-bridge protect --repo . --base main": {},
	})}
	useFakeRunner(t, runner)

	var stdout, stderr bytes.Buffer
	if code := Main([]string{"preflight", "--state", state}, &stdout, &stderr); code != ExitOK {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitOK, stdout.String(), stderr.String())
	}

	environment := []string{}
	daemonSeen := false
	sandboxSeen := false
	for _, cmd := range runner.ranCommands() {
		if cmd.Name == "systemctl" {
			want := "systemctl --user show -p Environment gastown-town-reimbursement.service"
			if cmd.String() != want {
				t.Fatalf("unit command = %q, want %q", cmd, want)
			}
			continue
		}
		if cmd.Name == "sh" {
			daemonSeen = true
			if len(cmd.Args) != 2 || cmd.Args[0] != "-c" {
				t.Fatalf("daemon gate command = %q, want the shell command", cmd)
			}
		}
		if strings.HasSuffix(cmd.Name, "gt-bwrap-exec") {
			sandboxSeen = true
			if len(cmd.Args) != 3 || cmd.Args[0] != "sh" || cmd.Args[1] != "-c" {
				t.Fatalf("sandbox gate command = %q, want the shell command", cmd)
			}
			if cmd.Name != filepath.Join(wrapper, "gt-bwrap-exec") {
				t.Fatalf("sandbox gate command = %q, want the wrapper of the unit PATH", cmd)
			}
		}
		if cmd.Name == "sh" || strings.HasSuffix(cmd.Name, "gt-bwrap-exec") {
			environment = cmd.Env
		}
	}
	if !daemonSeen || !sandboxSeen {
		t.Fatalf("preflight did not run the gate in both contexts: %v", runner.ran())
	}

	home, err := os.UserHomeDir()
	if err != nil {
		t.Fatalf("home: %v", err)
	}
	joined := strings.Join(environment, " ")
	for _, want := range []string{
		"CI=true",
		"HOME=" + home,
		"PATH=" + wrapper,
		"GASTOWN_ROOT=/state",
		"GASTOWN_SYSTEM_PATH=" + wrapper,
	} {
		if !strings.Contains(joined, want) {
			t.Fatalf("gate environment %q does not contain %q", joined, want)
		}
	}
	if strings.Contains(joined, "HOME=/unit/home") {
		t.Fatalf("gate environment %q keeps the HOME of the unit", joined)
	}
}

func TestPreflightReportsAFailedGateAndKeepsRunning(t *testing.T) {
	state := preflightFixture(t, `{"rigs":{"gastown":{"beads":{"prefix":"gt"}}}}`)
	preflightGates(t, state, "gastown", `{"merge_queue":{"gates":{
		"00-protect":{"cmd":"gt-bridge protect --repo . --base main","phase":"post-squash"},
		"10-checks-1":{"cmd":"sh scripts/check","phase":"pre-merge"}}}}`)
	wrapper := preflightWrapper(t)
	unitEnv := "PATH=" + wrapper + " GASTOWN_SYSTEM_PATH=" + wrapper
	runner := &fakeRunner{handler: preflightHandler(t, unitEnv, map[string]preflightGate{
		"gt-bridge protect --repo . --base main": {ExitCode: 3},
		"sh scripts/check":                       {},
	})}
	useFakeRunner(t, runner)

	var stdout, stderr bytes.Buffer
	code := Main([]string{"preflight", "--state", state}, &stdout, &stderr)
	if code != ExitViolation {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitViolation, stdout.String(), stderr.String())
	}
	out := stdout.String()
	if !strings.Contains(out, "gate 00-protect daemon: fail exit=3") {
		t.Fatalf("stdout %q does not report the failed gate", out)
	}
	if !strings.Contains(out, "gate 10-checks-1 daemon: pass") {
		t.Fatalf("stdout %q does not report the gate that ran after the failure", out)
	}
}

func TestPreflightReportsTheMissingCommandsOfTheOutput(t *testing.T) {
	state := preflightFixture(t, `{"rigs":{"gastown":{"beads":{"prefix":"gt"}}}}`)
	preflightGates(t, state, "gastown", `{"merge_queue":{"gates":{
		"10-checks-1":{"cmd":"sh scripts/check","phase":"pre-merge"}}}}`)
	wrapper := preflightWrapper(t)
	unitEnv := "PATH=" + wrapper + " GASTOWN_SYSTEM_PATH=" + wrapper
	runner := &fakeRunner{handler: preflightHandler(t, unitEnv, map[string]preflightGate{
		"sh scripts/check": {
			Stderr:   "sh: 1: gofmt: not found\nexec: \"golangci-lint\": executable file not found in $PATH\nmake: cc: command not found\n",
			ExitCode: 127,
		},
	})}
	useFakeRunner(t, runner)

	var stdout, stderr bytes.Buffer
	code := Main([]string{"preflight", "--state", state}, &stdout, &stderr)
	if code != ExitViolation {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitViolation, stdout.String(), stderr.String())
	}
	out := stdout.String()
	for _, want := range []string{
		"missing command: gofmt",
		"missing command: golangci-lint",
		"missing command: cc",
	} {
		if !strings.Contains(out, want) {
			t.Fatalf("stdout %q does not report %q", out, want)
		}
	}
}

func TestPreflightPrintsTheLastOutputLinesOfAFailure(t *testing.T) {
	state := preflightFixture(t, `{"rigs":{"gastown":{"beads":{"prefix":"gt"}}}}`)
	preflightGates(t, state, "gastown", `{"merge_queue":{"gates":{
		"10-checks-1":{"cmd":"sh scripts/check","phase":"pre-merge"}}}}`)
	wrapper := preflightWrapper(t)
	unitEnv := "PATH=" + wrapper + " GASTOWN_SYSTEM_PATH=" + wrapper
	lines := make([]string, 0, 30)
	for index := 1; index <= 30; index++ {
		lines = append(lines, fmt.Sprintf("line %d", index))
	}
	runner := &fakeRunner{handler: preflightHandler(t, unitEnv, map[string]preflightGate{
		"sh scripts/check": {Stdout: strings.Join(lines, "\n") + "\n", ExitCode: 1},
	})}
	useFakeRunner(t, runner)

	var stdout, stderr bytes.Buffer
	if code := Main([]string{"preflight", "--state", state}, &stdout, &stderr); code != ExitViolation {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitViolation, stdout.String(), stderr.String())
	}
	out := stdout.String()
	if !strings.Contains(out, "line 30") {
		t.Fatalf("stdout %q does not print the last output line", out)
	}
	if strings.Contains(out, "line 10") {
		t.Fatalf("stdout %q prints more than the last 20 output lines", out)
	}
	if printed := strings.Count(out, "  line "); printed != 40 {
		t.Fatalf("stdout %q prints %d output lines, want 20 per failing context", out, printed)
	}
}

func TestPreflightReportsATimeout(t *testing.T) {
	state := preflightFixture(t, `{"rigs":{"gastown":{"beads":{"prefix":"gt"}}}}`)
	preflightGates(t, state, "gastown", `{"merge_queue":{"gates":{
		"10-checks-1":{"cmd":"sh scripts/check","phase":"pre-merge"}}}}`)
	wrapper := preflightWrapper(t)
	unitEnv := "PATH=" + wrapper + " GASTOWN_SYSTEM_PATH=" + wrapper
	runner := &fakeRunner{handlerCtx: func(ctx context.Context, cmd Command) (Result, error) {
		switch {
		case cmd.Name == "systemctl":
			return Result{Stdout: "Environment=" + unitEnv + "\n"}, nil
		case cmd.Name == "git":
			destination := cmd.Args[len(cmd.Args)-1]
			if err := os.MkdirAll(destination, 0o755); err != nil {
				return Result{}, err
			}
			return Result{}, nil
		}
		<-ctx.Done()
		return Result{}, ctx.Err()
	}}
	useFakeRunner(t, runner)

	var stdout, stderr bytes.Buffer
	code := Main([]string{"preflight", "--state", state, "--timeout", "50ms"}, &stdout, &stderr)
	if code != ExitViolation {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitViolation, stdout.String(), stderr.String())
	}
	if !strings.Contains(stdout.String(), "gate 10-checks-1 daemon: timeout") {
		t.Fatalf("stdout %q does not report the timeout", stdout.String())
	}
}

func TestPreflightNeverWritesToTheTown(t *testing.T) {
	state := preflightFixture(t, `{"rigs":{"gastown":{"beads":{"prefix":"gt"}}}}`)
	preflightGates(t, state, "gastown", `{"merge_queue":{"gates":{
		"10-checks-1":{"cmd":"sh scripts/check","phase":"pre-merge"}}}}`)
	wrapper := preflightWrapper(t)
	unitEnv := "PATH=" + wrapper + " GASTOWN_SYSTEM_PATH=" + wrapper
	runner := &fakeRunner{handler: preflightHandler(t, unitEnv, map[string]preflightGate{
		"sh scripts/check": {ExitCode: 1},
	})}
	useFakeRunner(t, runner)

	before := preflightSnapshot(t, state)

	var stdout, stderr bytes.Buffer
	if code := Main([]string{"preflight", "--state", state}, &stdout, &stderr); code != ExitViolation {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitViolation, stdout.String(), stderr.String())
	}

	after := preflightSnapshot(t, state)
	if !reflect.DeepEqual(before, after) {
		t.Fatalf("preflight changed the town state: before %v, after %v", before, after)
	}
	for _, cmd := range runner.ranCommands() {
		if strings.HasPrefix(cmd.Dir, state) {
			t.Fatalf("command %q runs inside the town state", cmd)
		}
		switch cmd.Name {
		case "bd", "gt":
			t.Fatalf("preflight ran %q", cmd)
		}
		if cmd.Name == "git" && len(cmd.Args) > 0 {
			switch cmd.Args[0] {
			case "fetch", "push", "commit", "merge", "reset", "update-ref":
				t.Fatalf("preflight ran a mutating git command: %s", cmd)
			}
		}
	}
}

func TestPreflightRunsTheRigOfTheFlag(t *testing.T) {
	state := preflightFixture(t, `{"rigs":{"gastown":{"beads":{"prefix":"gt"}},"other":{"beads":{"prefix":"gt"}}}}`)
	preflightGates(t, state, "gastown", `{"merge_queue":{"gates":{
		"00-protect":{"cmd":"gt-bridge protect --repo . --base main","phase":"post-squash"}}}}`)
	preflightGates(t, state, "other", `{"merge_queue":{"gates":{
		"10-checks-1":{"cmd":"sh scripts/check","phase":"pre-merge"}}}}`)
	wrapper := preflightWrapper(t)
	unitEnv := "PATH=" + wrapper + " GASTOWN_SYSTEM_PATH=" + wrapper
	runner := &fakeRunner{handler: preflightHandler(t, unitEnv, map[string]preflightGate{
		"sh scripts/check":                       {},
		"gt-bridge protect --repo . --base main": {},
	})}
	useFakeRunner(t, runner)

	var stdout, stderr bytes.Buffer
	code := Main([]string{"preflight", "--state", state, "--rig", "other"}, &stdout, &stderr)
	if code != ExitOK {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitOK, stdout.String(), stderr.String())
	}
	out := stdout.String()
	if !strings.Contains(out, "gate 10-checks-1 daemon: pass") {
		t.Fatalf("stdout %q does not report the gates of the requested rig", out)
	}
	if strings.Contains(out, "gate 00-protect") {
		t.Fatalf("stdout %q reports the gates of another rig", out)
	}
}

func TestPreflightReportsAMissingSandboxWrapper(t *testing.T) {
	state := preflightFixture(t, `{"rigs":{"gastown":{"beads":{"prefix":"gt"}}}}`)
	preflightGates(t, state, "gastown", `{"merge_queue":{"gates":{
		"10-checks-1":{"cmd":"sh scripts/check","phase":"pre-merge"}}}}`)
	runner := &fakeRunner{handler: preflightHandler(t, "PATH=/nonexistent GASTOWN_SYSTEM_PATH=/nonexistent", map[string]preflightGate{
		"sh scripts/check": {},
	})}
	useFakeRunner(t, runner)

	var stdout, stderr bytes.Buffer
	code := Main([]string{"preflight", "--state", state}, &stdout, &stderr)
	if code != ExitViolation {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitViolation, stdout.String(), stderr.String())
	}
	if !strings.Contains(stderr.String(), "gt-bwrap-exec") {
		t.Fatalf("stderr %q does not name the missing sandbox wrapper", stderr.String())
	}
	if len(runner.ranContaining("scripts/check")) != 0 {
		t.Fatalf("preflight ran a gate without the sandbox wrapper: %v", runner.ran())
	}
}

func TestPreflightReportsAMissingGateConfiguration(t *testing.T) {
	state := preflightFixture(t, `{"rigs":{"gastown":{"beads":{"prefix":"gt"}}}}`)
	runner := &fakeRunner{handler: preflightHandler(t, "PATH=/nonexistent", nil)}
	useFakeRunner(t, runner)

	var stdout, stderr bytes.Buffer
	code := Main([]string{"preflight", "--state", state}, &stdout, &stderr)
	if code != ExitViolation {
		t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitViolation, stdout.String(), stderr.String())
	}
	if !strings.Contains(stderr.String(), "config.json") {
		t.Fatalf("stderr %q does not name the missing gate configuration", stderr.String())
	}
}

func TestPreflightUsageErrors(t *testing.T) {
	state := preflightFixture(t, `{"rigs":{"gastown":{"beads":{"prefix":"gt"}}}}`)
	preflightGates(t, state, "gastown", `{"merge_queue":{"gates":{
		"10-checks-1":{"cmd":"sh scripts/check","phase":"pre-merge"}}}}`)

	cases := []struct {
		name string
		args []string
	}{
		{"no state", []string{"preflight"}},
		{"unexpected argument", []string{"preflight", "--state", state, "extra"}},
		{"unknown flag", []string{"preflight", "--state", state, "--bogus"}},
		{"invalid timeout", []string{"preflight", "--state", state, "--timeout", "soon"}},
		{"negative timeout", []string{"preflight", "--state", state, "--timeout", "-1s"}},
	}
	for _, tt := range cases {
		t.Run(tt.name, func(t *testing.T) {
			runner := &fakeRunner{handler: preflightHandler(t, "", nil)}
			useFakeRunner(t, runner)

			var stdout, stderr bytes.Buffer
			code := Main(tt.args, &stdout, &stderr)
			if code != ExitUsage {
				t.Fatalf("exit code = %d, want %d (stdout %q, stderr %q)", code, ExitUsage, stdout.String(), stderr.String())
			}
			if len(runner.ran()) != 0 {
				t.Fatalf("usage error still ran %v", runner.ran())
			}
		})
	}
}

func TestUsageTextDocumentsThePreflight(t *testing.T) {
	for _, want := range []string{
		"preflight",
		"--timeout",
		"gt-bwrap-exec",
		"nixos-build switch",
		"64 usage error",
	} {
		if !strings.Contains(UsageText, want) {
			t.Fatalf("usage text does not document %q", want)
		}
	}
}

func TestPreflightHelpPrintsTheUsage(t *testing.T) {
	var stdout, stderr bytes.Buffer
	if code := Main([]string{"preflight", "--help"}, &stdout, &stderr); code != ExitOK {
		t.Fatalf("exit code = %d, want %d (stderr %q)", code, ExitOK, stderr.String())
	}
	if !strings.Contains(stdout.String(), "preflight flags:") {
		t.Fatalf("stdout %q does not document the flags of the preflight", stdout.String())
	}
}
