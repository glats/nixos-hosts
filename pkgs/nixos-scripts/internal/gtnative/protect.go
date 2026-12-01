package gtnative

import (
	"context"
	"fmt"
	"io"
	"strings"
)

// ProtectOptions configures the protected-path gate.
type ProtectOptions struct {
	// Repo is the repository to inspect; empty means the current directory.
	Repo string
	// Base is the base branch whose "origin/<base>" is compared against HEAD.
	Base string
	// Protected lists the protected paths.
	Protected []string
}

// Protect reports the protected paths touched by the current change.
//
// The gate is strictly read-only: it runs exactly one git invocation,
// "git diff --name-only --no-renames -z origin/<base>..HEAD", and never
// resets the checkout. Rename detection is off, so a renamed protected file
// shows both sides, and the NUL separated output keeps non-ASCII paths
// unquoted. Rolling a rejected change back is the refinery's own job.
func Protect(ctx context.Context, runner Runner, opts ProtectOptions, stdout, stderr io.Writer) int {
	if strings.TrimSpace(opts.Base) == "" {
		fmt.Fprintln(stderr, "gt-bridge protect: --base is required")
		return ExitError
	}
	repo := opts.Repo
	if repo == "" {
		repo = "."
	}

	cmd := Command{
		Dir:  repo,
		Name: "git",
		Args: []string{"diff", "--name-only", "--no-renames", "-z", "origin/" + opts.Base + "..HEAD"},
	}
	res, err := runner.Run(ctx, cmd)
	if err != nil {
		fmt.Fprintf(stderr, "gt-bridge protect: %v\n", err)
		return ExitError
	}
	if res.ExitCode != 0 {
		fmt.Fprintf(stderr, "gt-bridge protect: git diff failed: %s\n", strings.TrimSpace(res.Stderr))
		return ExitError
	}

	var touched []string
	for _, path := range strings.Split(res.Stdout, "\x00") {
		path = strings.TrimSpace(path)
		if path == "" {
			continue
		}
		if isProtectedPath(path, opts.Protected) {
			touched = append(touched, path)
		}
	}
	if len(touched) == 0 {
		fmt.Fprintln(stdout, "no protected paths touched")
		return ExitOK
	}

	fmt.Fprintln(stdout, "protected paths touched:")
	for _, path := range touched {
		fmt.Fprintf(stdout, "  %s\n", path)
	}
	fmt.Fprintf(stderr, "gt-bridge protect: %d protected paths touched\n", len(touched))
	return ExitViolation
}

// isProtectedPath reports whether path is protected. An entry matches the
// exact path, or every path below it when the entry ends with a slash.
func isProtectedPath(path string, protected []string) bool {
	for _, entry := range protected {
		if entry == "" {
			continue
		}
		if path == entry {
			return true
		}
		if strings.HasSuffix(entry, "/") && strings.HasPrefix(path, entry) {
			return true
		}
	}
	return false
}
