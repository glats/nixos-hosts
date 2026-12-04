// Package gtnative implements the gt-bridge commands that let OpenCode drive
// native Gas Town: a read-only protected-path gate, a deterministic hand-off
// from an ODD feature document to Gas Town beads and a convoy, a read-only
// health report of a native town and a preflight that runs the real gates of
// a town in both execution contexts.
package gtnative

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"io"
	"strings"
)

// Exit codes shared by every gt-bridge command.
const (
	// ExitOK reports success.
	ExitOK = 0
	// ExitViolation reports a failed check: a protected path was touched or
	// a provider quota or authentication error was detected.
	ExitViolation = 1
	// ExitError reports an operational error.
	ExitError = 2
	// ExitRefused reports a refused hand-off: the mirror diverged or a task
	// has no Depends field.
	ExitRefused = 3
	// ExitUsage reports a usage error: a missing, unknown or invalid flag.
	ExitUsage = 64
)

// UsageText documents every command and flag of gt-bridge.
const UsageText = `Usage: gt-bridge <command> [flags]

Minimal bridge between OpenCode and native Gas Town.

Commands:
  protect   Read-only protected-path gate for the native refinery
  dispatch  Turn an ODD feature document into Gas Town beads, dependencies and a convoy
  status    Read-only health report of a native town
  preflight Run the real merge-queue gates of a town in both execution contexts
  help      Print this usage

protect flags:
  --repo <dir>       Repository to inspect (default: the current directory)
  --base <branch>    Base branch whose origin/<branch> is compared against HEAD (required)
  --protect <path>   Protected path; repeatable. An entry ending in "/" protects the whole tree

dispatch flags:
  --state <dir>      Town state directory: the town root is <state>/town and the mirror <state>/origin.git (required)
  --repo <dir>       Repository that holds the "base ready" commits (required)
  --doc <file>       ODD feature document with the "## Tasks" section (required)
  --base <branch>    Base branch of the town and of the mirror (required)
  --rig <name>       Rig that receives the work; defaults to the only rig registered in the town
  --convoy <name>    Convoy name; defaults to the feature document file name
  --dry-run          Print the plan without creating beads, dependencies, convoys or polecats

status flags:
  --state <dir>      Town state directory (required)
  --town <name>      Town name; defaults to the state directory name
  --unit <name>      systemd user unit; defaults to gastown-town-<town>.service
  --rig <name>       Rig whose polecats are listed; defaults to the only rig registered in the town

preflight flags:
  --state <dir>      Town state directory (required)
  --rig <name>       Rig whose gates are run; defaults to the only rig registered in the town
  --timeout <dur>    Timeout of one gate execution (default 10m)

preflight runs every merge-queue gate of the rig in a scratch clone of the
mirror of the town, once in the daemon context (the environment of the unit,
CI=true and the real HOME) and once in the sandbox context (the same
environment through gt-bwrap-exec). It prints one line per gate and context
and every missing command the output reports. It never writes to the state of
the town, to the mirror or to a project checkout. Run it after every
nixos-build switch that touches a town, before restarting the town.

Exit codes:
  0  success
  1  check failed (protected path touched, provider quota or authentication error detected, a failed preflight gate)
  2  operational error
  3  refused (mirror diverged, task without a Depends field)
  64 usage error

Environment:
  GASTOWN_GT    gt binary (default: gt)
  GASTOWN_BD    bd binary (default: bd)
  GASTOWN_TMUX  tmux binary (default: tmux)
`

// Main runs one gt-bridge command and returns its exit code.
func Main(args []string, stdout, stderr io.Writer) int {
	if len(args) == 0 {
		fmt.Fprint(stderr, UsageText)
		return ExitError
	}
	switch args[0] {
	case "protect":
		return runProtect(args[1:], stdout, stderr)
	case "dispatch":
		return runDispatch(args[1:], stdout, stderr)
	case "status":
		return runStatus(args[1:], stdout, stderr)
	case "preflight":
		return runPreflight(args[1:], stdout, stderr)
	case "help", "-h", "--help":
		fmt.Fprint(stdout, UsageText)
		return ExitOK
	default:
		fmt.Fprintf(stderr, "gt-bridge: unknown command %q\n\n", args[0])
		fmt.Fprint(stderr, UsageText)
		return ExitError
	}
}

// runProtect parses the flags of the protect command.
func runProtect(args []string, stdout, stderr io.Writer) int {
	fs := newFlagSet("protect", stderr)
	repo := fs.String("repo", ".", "repository to inspect")
	base := fs.String("base", "", "base branch")
	var protected stringList
	fs.Var(&protected, "protect", "protected path")
	if err := fs.Parse(args); err != nil {
		return ExitError
	}
	if fs.NArg() > 0 {
		fmt.Fprintf(stderr, "gt-bridge protect: unexpected argument %q\n", fs.Arg(0))
		return ExitError
	}
	return Protect(context.Background(), ExecRunner{}, ProtectOptions{
		Repo:      *repo,
		Base:      *base,
		Protected: protected,
	}, stdout, stderr)
}

// runDispatch parses the flags of the dispatch command.
func runDispatch(args []string, stdout, stderr io.Writer) int {
	fs := newFlagSet("dispatch", stderr)
	state := fs.String("state", "", "town state directory")
	repo := fs.String("repo", "", "repository with the base ready commits")
	doc := fs.String("doc", "", "ODD feature document")
	base := fs.String("base", "", "base branch")
	rig := fs.String("rig", "", "rig that receives the work")
	convoy := fs.String("convoy", "", "convoy name")
	dryRun := fs.Bool("dry-run", false, "print the plan without creating anything")
	if err := fs.Parse(args); err != nil {
		return ExitError
	}
	if fs.NArg() > 0 {
		fmt.Fprintf(stderr, "gt-bridge dispatch: unexpected argument %q\n", fs.Arg(0))
		return ExitError
	}
	return Dispatch(context.Background(), ExecRunner{}, DispatchOptions{
		StateDir: *state,
		Repo:     *repo,
		Doc:      *doc,
		Base:     *base,
		Rig:      *rig,
		Convoy:   *convoy,
		DryRun:   *dryRun,
	}, stdout, stderr)
}

// runStatus parses the flags of the status command.
func runStatus(args []string, stdout, stderr io.Writer) int {
	fs := newFlagSet("status", stderr)
	state := fs.String("state", "", "town state directory")
	town := fs.String("town", "", "town name")
	unit := fs.String("unit", "", "systemd user unit")
	rig := fs.String("rig", "", "rig whose polecats are listed")
	if err := fs.Parse(args); err != nil {
		return ExitError
	}
	if fs.NArg() > 0 {
		fmt.Fprintf(stderr, "gt-bridge status: unexpected argument %q\n", fs.Arg(0))
		return ExitError
	}
	return Status(context.Background(), ExecRunner{}, StatusOptions{
		StateDir: *state,
		Town:     *town,
		Unit:     *unit,
		Rig:      *rig,
	}, stdout, stderr)
}

// runPreflight parses the flags of the preflight command.
func runPreflight(args []string, stdout, stderr io.Writer) int {
	fs := newFlagSet("preflight", stderr)
	state := fs.String("state", "", "town state directory")
	rig := fs.String("rig", "", "rig whose gates are run")
	timeout := fs.Duration("timeout", DefaultPreflightTimeout, "timeout of one gate execution")
	if err := fs.Parse(args); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			fmt.Fprint(stdout, UsageText)
			return ExitOK
		}
		return ExitUsage
	}
	if fs.NArg() > 0 {
		fmt.Fprintf(stderr, "gt-bridge preflight: unexpected argument %q\n", fs.Arg(0))
		return ExitUsage
	}
	return Preflight(context.Background(), preflightRunner(), PreflightOptions{
		StateDir: *state,
		Rig:      *rig,
		Timeout:  *timeout,
	}, stdout, stderr)
}

// newFlagSet builds a flag set that reports errors without the default usage
// dump.
func newFlagSet(name string, stderr io.Writer) *flag.FlagSet {
	fs := flag.NewFlagSet("gt-bridge "+name, flag.ContinueOnError)
	fs.SetOutput(stderr)
	fs.Usage = func() {}
	return fs
}

// stringList collects a repeatable flag.
type stringList []string

func (s *stringList) String() string {
	return strings.Join(*s, ",")
}

func (s *stringList) Set(value string) error {
	*s = append(*s, value)
	return nil
}

// binaries holds the external tools gt-bridge drives.
type binaries struct {
	GT   string
	BD   string
	Tmux string
}

// binariesFromEnv resolves the external tools from the environment.
func binariesFromEnv(getenv func(string) string) binaries {
	return binaries{
		GT:   firstNonEmpty(getenv("GASTOWN_GT"), "gt"),
		BD:   firstNonEmpty(getenv("GASTOWN_BD"), "bd"),
		Tmux: firstNonEmpty(getenv("GASTOWN_TMUX"), "tmux"),
	}
}

// firstNonEmpty returns the first value that is not empty.
func firstNonEmpty(values ...string) string {
	for _, value := range values {
		if value != "" {
			return value
		}
	}
	return ""
}
