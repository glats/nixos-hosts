package gtnative

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/signal"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"syscall"
	"time"
)

// DefaultPreflightTimeout is the default timeout of one gate execution.
const DefaultPreflightTimeout = 10 * time.Minute

// preflightBranch is the branch of the mirror of the town that the preflight
// clones.
const preflightBranch = "main"

// preflightOutputLines is the number of output lines that the preflight prints
// for a failed gate.
const preflightOutputLines = 20

// sandboxWrapper is the command that runs a gate inside the agent sandbox.
const sandboxWrapper = "gt-bwrap-exec"

// preflightRunner builds the runner that executes the external commands of
// the preflight. The tests replace it, so no test ever starts a real process.
var preflightRunner = func() Runner { return ExecRunner{} }

// missingCommandPatterns match the messages that name a command the
// environment does not provide.
var missingCommandPatterns = []*regexp.Regexp{
	regexp.MustCompile(`([^\s:]+): command not found`),
	regexp.MustCompile(`"([^"]+)": executable file not found in \$PATH`),
	regexp.MustCompile(`([^\s:]+): not found`),
}

// PreflightOptions configures the preflight of a native town.
type PreflightOptions struct {
	// StateDir is the town state directory: the town root is <state>/town and
	// the bare mirror is <state>/origin.git.
	StateDir string
	// Rig is the rig whose gates are run; empty means the only rig registered
	// in the town.
	Rig string
	// Timeout is the timeout of one gate execution; zero means
	// DefaultPreflightTimeout.
	Timeout time.Duration
}

// gate is one merge-queue gate of a rig.
type gate struct {
	// Name is the name of the gate.
	Name string
	// Cmd is the shell command the gate runs.
	Cmd string
}

// Preflight runs the real merge-queue gates of a native town in the two
// execution contexts of the town: the daemon context, unsandboxed, and the
// sandbox context, inside the sandbox wrapper.
//
// The preflight never writes to the state of the town, to the mirror, to beads
// or to a project checkout. It reads the gates of the rig and the environment
// the unit declares, it clones the mirror of the town into a scratch directory
// outside every repository and it runs the gates there. The scratch directory
// is removed on every exit, including a failure and an interrupt.
//
// It exits 0 only when every gate passed in both contexts.
func Preflight(ctx context.Context, runner Runner, opts PreflightOptions, stdout, stderr io.Writer) int {
	if strings.TrimSpace(opts.StateDir) == "" {
		fmt.Fprintln(stderr, "gt-bridge preflight: --state is required")
		return ExitUsage
	}
	timeout := opts.Timeout
	switch {
	case timeout == 0:
		timeout = DefaultPreflightTimeout
	case timeout < 0:
		fmt.Fprintln(stderr, "gt-bridge preflight: --timeout must be positive")
		return ExitUsage
	}

	ctx, stop := signal.NotifyContext(ctx, os.Interrupt, syscall.SIGTERM)
	defer stop()

	town := filepath.Base(opts.StateDir)
	townRoot := filepath.Join(opts.StateDir, "town")
	originPath := filepath.Join(opts.StateDir, "origin.git")
	unit := townUnitName(town)

	rig, err := resolveRig(townRoot, opts.Rig)
	if err != nil {
		fmt.Fprintf(stderr, "gt-bridge preflight: %v\n", err)
		return ExitViolation
	}

	unitEnv, err := readUnitEnvironment(ctx, runner, unit)
	if err != nil {
		fmt.Fprintf(stderr, "gt-bridge preflight: %v\n", err)
		return ExitViolation
	}

	gates, err := readGates(filepath.Join(townRoot, rig, "config.json"))
	if err != nil {
		fmt.Fprintf(stderr, "gt-bridge preflight: %v\n", err)
		return ExitViolation
	}
	if len(gates) == 0 {
		fmt.Fprintf(stderr, "gt-bridge preflight: rig %s declares no merge-queue gate\n", rig)
		return ExitViolation
	}

	wrapper, err := findExecutable(unitEnv["PATH"], sandboxWrapper)
	if err != nil {
		fmt.Fprintf(stderr, "gt-bridge preflight: %v\n", err)
		return ExitViolation
	}

	home, err := os.UserHomeDir()
	if err != nil {
		fmt.Fprintf(stderr, "gt-bridge preflight: %v\n", err)
		return ExitViolation
	}
	env := gateEnvironment(unitEnv, home)

	scratch, err := os.MkdirTemp(preflightScratchBase(unitEnv, opts.StateDir), "gt-bridge-preflight-")
	if err != nil {
		fmt.Fprintf(stderr, "gt-bridge preflight: %v\n", err)
		return ExitViolation
	}
	defer os.RemoveAll(scratch)

	clone := filepath.Join(scratch, "clone")
	cloneCmd := Command{
		Dir:  scratch,
		Name: "git",
		Args: []string{"clone", "--quiet", "--branch", preflightBranch, originPath, clone},
	}
	res, err := runner.Run(ctx, cloneCmd)
	if err != nil {
		fmt.Fprintf(stderr, "gt-bridge preflight: cloning %s failed: %v\n", originPath, err)
		return ExitViolation
	}
	if res.ExitCode != 0 {
		fmt.Fprintf(stderr, "gt-bridge preflight: cloning %s failed: %s\n", originPath, strings.TrimSpace(res.Stderr))
		return ExitViolation
	}

	fmt.Fprintf(stdout, "rig: %s\n", rig)

	failed := false
	for _, item := range gates {
		for _, name := range []string{"daemon", "sandbox"} {
			if ctx.Err() != nil {
				fmt.Fprintln(stderr, "gt-bridge preflight: interrupted")
				return ExitViolation
			}
			cmd := Command{
				Dir:  clone,
				Name: "sh",
				Args: []string{"-c", item.Cmd},
				Env:  env,
			}
			if name == "sandbox" {
				cmd = Command{
					Dir:  clone,
					Name: wrapper,
					Args: []string{"sh", "-c", item.Cmd},
					Env:  env,
				}
			}

			gateCtx, cancel := context.WithTimeout(ctx, timeout)
			result, runErr := runner.Run(gateCtx, cmd)
			gateErr := gateCtx.Err()
			cancel()

			outcome := "pass"
			switch {
			case errors.Is(gateErr, context.DeadlineExceeded):
				outcome = "timeout"
			case runErr != nil:
				outcome = fmt.Sprintf("fail exit=%d", 127)
			case result.ExitCode != 0:
				outcome = fmt.Sprintf("fail exit=%d", result.ExitCode)
			}
			fmt.Fprintf(stdout, "gate %s %s: %s\n", item.Name, name, outcome)

			output := result.Stdout + result.Stderr
			if runErr != nil {
				output += runErr.Error()
			}
			for _, missing := range missingCommands(output) {
				fmt.Fprintf(stdout, "gate %s %s: missing command: %s\n", item.Name, name, missing)
			}
			if outcome == "pass" {
				continue
			}
			failed = true
			fmt.Fprintf(stdout, "gate %s %s: output (last %d lines):\n", item.Name, name, preflightOutputLines)
			for _, line := range lastLines(output, preflightOutputLines) {
				fmt.Fprintf(stdout, "  %s\n", line)
			}
		}
		if ctx.Err() != nil {
			fmt.Fprintln(stderr, "gt-bridge preflight: interrupted")
			return ExitViolation
		}
	}

	if failed {
		return ExitViolation
	}
	return ExitOK
}

// townUnitName is the systemd user unit of a native town.
func townUnitName(town string) string {
	return "gastown-town-" + town + ".service"
}

// preflightScratchBase returns the directory that holds the scratch clone of
// the mirror.
//
// The sandbox wrapper binds the root of the town into the sandbox and hides
// the rest of the file system, so a clone outside that root would not be
// visible to the sandbox context. The scratch never lives in the state of the
// town: the root of the town is the parent of the state of the town, and the
// scratch is a directory of its own that is removed on every exit.
func preflightScratchBase(unitEnv map[string]string, stateDir string) string {
	root := strings.TrimSpace(unitEnv["GASTOWN_ROOT"])
	if root == "" {
		return ""
	}
	root = filepath.Clean(root)
	if pathWithin(root, stateDir) {
		return ""
	}
	info, err := os.Stat(root)
	if err != nil || !info.IsDir() {
		return ""
	}
	return root
}

// pathWithin reports whether path is other or lives below it.
func pathWithin(path, other string) bool {
	path = filepath.Clean(path)
	other = filepath.Clean(other)
	if path == other {
		return true
	}
	return strings.HasPrefix(path, other+string(os.PathSeparator))
}

// readUnitEnvironment reads the environment the systemd unit declares. The
// unit file holds the declared environment, so the reading answers the
// environment of the town after a switch and before its restart.
func readUnitEnvironment(ctx context.Context, runner Runner, unit string) (map[string]string, error) {
	res, err := runner.Run(ctx, Command{
		Name: "systemctl",
		Args: []string{"--user", "show", "-p", "Environment", unit},
	})
	if err != nil {
		return nil, fmt.Errorf("reading the environment of %s: %w", unit, err)
	}
	if res.ExitCode != 0 {
		return nil, fmt.Errorf("reading the environment of %s failed: %s", unit, strings.TrimSpace(res.Stderr))
	}
	properties := parseSystemdProperties(res.Stdout)
	return parseSystemdEnvironment(properties["Environment"]), nil
}

// gateEnvironment builds the environment of a gate execution: the environment
// of the unit, plus CI and the real home of the user.
func gateEnvironment(unitEnv map[string]string, home string) []string {
	env := make(map[string]string, len(unitEnv)+2)
	for key, value := range unitEnv {
		env[key] = value
	}
	env["CI"] = "true"
	env["HOME"] = home

	keys := make([]string, 0, len(env))
	for key := range env {
		keys = append(keys, key)
	}
	sort.Strings(keys)

	out := make([]string, 0, len(keys))
	for _, key := range keys {
		out = append(out, key+"="+env[key])
	}
	return out
}

// readGates reads the merge-queue gates of a rig, in the order of their name.
func readGates(path string) ([]gate, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, fmt.Errorf("reading %s: %w", path, err)
	}
	var config struct {
		MergeQueue struct {
			Gates map[string]struct {
				Cmd string `json:"cmd"`
			} `json:"gates"`
		} `json:"merge_queue"`
	}
	if err := json.Unmarshal(data, &config); err != nil {
		return nil, fmt.Errorf("reading %s: %w", path, err)
	}

	names := make([]string, 0, len(config.MergeQueue.Gates))
	for name := range config.MergeQueue.Gates {
		names = append(names, name)
	}
	sort.Strings(names)

	gates := make([]gate, 0, len(names))
	for _, name := range names {
		cmd := strings.TrimSpace(config.MergeQueue.Gates[name].Cmd)
		if cmd == "" {
			return nil, fmt.Errorf("gate %s of %s declares no command", name, path)
		}
		gates = append(gates, gate{Name: name, Cmd: cmd})
	}
	return gates, nil
}

// findExecutable returns the path of an executable in a PATH value.
func findExecutable(pathValue, name string) (string, error) {
	for _, dir := range filepath.SplitList(pathValue) {
		if dir == "" {
			continue
		}
		candidate := filepath.Join(dir, name)
		info, err := os.Stat(candidate)
		if err != nil || info.IsDir() || info.Mode().Perm()&0o111 == 0 {
			continue
		}
		return candidate, nil
	}
	return "", fmt.Errorf("%s is not on the PATH of the unit (%q)", name, pathValue)
}

// missingCommands returns the names of the commands the output reports as
// missing, without duplicates.
func missingCommands(output string) []string {
	var names []string
	seen := map[string]bool{}
	for _, pattern := range missingCommandPatterns {
		for _, match := range pattern.FindAllStringSubmatch(output, -1) {
			name := match[1]
			if name == "" || seen[name] {
				continue
			}
			seen[name] = true
			names = append(names, name)
		}
	}
	return names
}

// lastLines returns the last lines of an output.
func lastLines(output string, count int) []string {
	trimmed := strings.TrimRight(output, "\n")
	if trimmed == "" {
		return nil
	}
	lines := strings.Split(trimmed, "\n")
	if len(lines) > count {
		lines = lines[len(lines)-count:]
	}
	return lines
}
