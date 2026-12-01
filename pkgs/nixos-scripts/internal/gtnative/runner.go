package gtnative

import (
	"bytes"
	"context"
	"errors"
	"os/exec"
	"strings"
)

// Command is one external command invocation.
type Command struct {
	// Dir is the working directory of the command; empty means the current one.
	Dir string
	// Env is the environment of the command; nil inherits the current one.
	Env []string
	// Name is the executable to run.
	Name string
	// Args are the arguments passed to the executable.
	Args []string
}

// String renders the command for logs, dry-run plans and error messages.
func (c Command) String() string {
	if len(c.Args) == 0 {
		return c.Name
	}
	return c.Name + " " + strings.Join(c.Args, " ")
}

// Result holds the outcome of an external command.
type Result struct {
	Stdout   string
	Stderr   string
	ExitCode int
}

// Runner executes external commands. Tests inject a fake implementation, so
// no test ever starts a real git, bd, gt, systemctl, tmux or journalctl
// process, and no test ever touches a live town state directory.
type Runner interface {
	Run(ctx context.Context, cmd Command) (Result, error)
	// LookPath resolves an executable, so a hand-off can refuse before it
	// changes anything.
	LookPath(file string) (string, error)
}

// ExecRunner runs commands with os/exec.
type ExecRunner struct{}

// LookPath resolves an executable in PATH.
func (ExecRunner) LookPath(file string) (string, error) {
	return exec.LookPath(file)
}

// Run executes cmd and captures its output. A non-zero exit status is
// reported through Result.ExitCode, not through the error.
func (ExecRunner) Run(ctx context.Context, cmd Command) (Result, error) {
	c := exec.CommandContext(ctx, cmd.Name, cmd.Args...)
	c.Dir = cmd.Dir
	c.Env = cmd.Env
	var stdout, stderr bytes.Buffer
	c.Stdout = &stdout
	c.Stderr = &stderr
	err := c.Run()
	res := Result{Stdout: stdout.String(), Stderr: stderr.String()}
	if err == nil {
		return res, nil
	}
	var exitErr *exec.ExitError
	if errors.As(err, &exitErr) {
		res.ExitCode = exitErr.ExitCode()
		return res, nil
	}
	return res, err
}
