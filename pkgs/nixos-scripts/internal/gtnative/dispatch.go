package gtnative

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
)

// DispatchOptions configures the hand-off from an ODD feature document to
// Gas Town.
type DispatchOptions struct {
	// StateDir is the town state directory: the town root is <state>/town and
	// the bare mirror is <state>/origin.git.
	StateDir string
	// Repo is the user repository that holds the "base ready" commits.
	Repo string
	// Doc is the ODD feature document with the "## Tasks" section.
	Doc string
	// Base is the base branch of the town and of the mirror.
	Base string
	// Rig is the rig that receives the work. Empty means the only rig
	// registered in the town.
	Rig string
	// Convoy is the convoy name. Empty means the feature document file name.
	Convoy string
	// DryRun prints the plan without creating anything.
	DryRun bool
}

// Dispatch turns the unchecked tasks of an ODD feature document into Gas Town
// beads, dependencies and a convoy.
//
// The order is deliberate: the document is validated first, then the mirror
// is checked for divergence, and only then is anything created. A refusal
// never leaves half-created state behind.
func Dispatch(ctx context.Context, runner Runner, opts DispatchOptions, stdout, stderr io.Writer) int {
	if opts.StateDir == "" || opts.Repo == "" || opts.Doc == "" || opts.Base == "" {
		fmt.Fprintln(stderr, "gt-bridge dispatch: --state, --repo, --doc and --base are required")
		return ExitError
	}

	bin := binariesFromEnv(os.Getenv)

	// Preflight: the hand-off refuses before it changes anything when a tool
	// it needs is missing.
	for _, tool := range []string{bin.BD, bin.GT} {
		if _, err := runner.LookPath(tool); err != nil {
			fmt.Fprintf(stderr, "gt-bridge dispatch: %s is not available: %v\n", tool, err)
			return ExitError
		}
	}

	doc, err := os.ReadFile(opts.Doc)
	if err != nil {
		fmt.Fprintf(stderr, "gt-bridge dispatch: reading %s: %v\n", opts.Doc, err)
		return ExitError
	}
	tasks, err := ParseTasks(string(doc))
	if err != nil {
		fmt.Fprintf(stderr, "gt-bridge dispatch: %v\n", err)
		return ExitRefused
	}

	townRoot := filepath.Join(opts.StateDir, "town")
	originPath := filepath.Join(opts.StateDir, "origin.git")
	if err := requireDir(townRoot); err != nil {
		fmt.Fprintf(stderr, "gt-bridge dispatch: %v\n", err)
		return ExitError
	}
	if err := requireDir(originPath); err != nil {
		fmt.Fprintf(stderr, "gt-bridge dispatch: %v\n", err)
		return ExitError
	}
	repo, err := filepath.Abs(opts.Repo)
	if err != nil {
		fmt.Fprintf(stderr, "gt-bridge dispatch: %v\n", err)
		return ExitError
	}

	// Every dependency must name a task of the section. A dependency on an
	// already done task is satisfied; an unknown one is refused.
	known := make(map[string]bool, len(tasks))
	for _, task := range tasks {
		known[task.ID] = true
	}
	for _, task := range tasks {
		if task.Done {
			continue
		}
		for _, dep := range task.Depends {
			if known[dep] {
				continue
			}
			fmt.Fprintf(stderr, "gt-bridge dispatch: task %s depends on unknown task %s\n", task.ID, dep)
			return ExitRefused
		}
	}

	// Read-only mirror check: the mirror may only be fast-forwarded when it
	// is an ancestor of the base branch of the repository.
	repoTip, err := gitRevParse(ctx, runner, repo, opts.Base)
	if err != nil {
		fmt.Fprintf(stderr, "gt-bridge dispatch: %v\n", err)
		return ExitError
	}
	if repoTip == "" {
		fmt.Fprintf(stderr, "gt-bridge dispatch: %s has no branch %s\n", repo, opts.Base)
		return ExitError
	}
	originTip, err := gitRevParse(ctx, runner, originPath, opts.Base)
	if err != nil {
		fmt.Fprintf(stderr, "gt-bridge dispatch: %v\n", err)
		return ExitError
	}
	if originTip != "" {
		res, err := runner.Run(ctx, Command{
			Dir:  repo,
			Name: "git",
			Args: []string{"merge-base", "--is-ancestor", originTip, repoTip},
		})
		if err != nil {
			fmt.Fprintf(stderr, "gt-bridge dispatch: %v\n", err)
			return ExitError
		}
		if res.ExitCode != 0 {
			fmt.Fprintf(stderr, "gt-bridge dispatch: %s has commits that %s does not contain\n", originPath, repo)
			fmt.Fprintf(stderr, "review: git -C %s fetch %s %s\n", repo, originPath, opts.Base)
			fmt.Fprintf(stderr, "review: git -C %s log HEAD..FETCH_HEAD\n", repo)
			return ExitRefused
		}
	}

	rig, err := resolveRig(townRoot, opts.Rig)
	if err != nil {
		fmt.Fprintf(stderr, "gt-bridge dispatch: %v\n", err)
		return ExitError
	}
	rigDir := filepath.Join(townRoot, rig)

	convoy := opts.Convoy
	if convoy == "" {
		convoy = convoyNameFromDoc(opts.Doc)
	}

	pending, ready := splitReadyTasks(tasks)
	if len(ready) == 0 {
		fmt.Fprintln(stdout, "no ready task to dispatch")
		return ExitOK
	}

	// Fast-forward the mirror. It is the first mutating step.
	fetch := Command{
		Dir:  originPath,
		Name: "git",
		Args: []string{"fetch", repo, "refs/heads/" + opts.Base + ":refs/heads/" + opts.Base},
	}
	if opts.DryRun {
		printPlan(stdout, fetch)
	} else {
		res, err := runner.Run(ctx, fetch)
		if err != nil {
			fmt.Fprintf(stderr, "gt-bridge dispatch: %v\n", err)
			return ExitError
		}
		if res.ExitCode != 0 {
			fmt.Fprintf(stderr, "gt-bridge dispatch: fast-forwarding %s failed: %s\n", originPath, strings.TrimSpace(res.Stderr))
			return ExitError
		}
		fmt.Fprintf(stdout, "sync: %s fast-forwarded to %s (%s)\n", originPath, repoTip, opts.Base)
	}

	beadIDs := make(map[string]string, len(pending))
	for _, task := range pending {
		label := beadLabel(opts.StateDir, opts.Doc, task.ID)
		if !opts.DryRun {
			id, err := findBeadByLabel(ctx, runner, bin, rigDir, label)
			if err != nil {
				fmt.Fprintf(stderr, "gt-bridge dispatch: cannot reuse the bead of task %s: %v\n", task.ID, err)
				return ExitError
			} else if id != "" {
				beadIDs[task.ID] = id
				fmt.Fprintf(stdout, "bead: %s -> %s (reused)\n", task.ID, id)
				continue
			}
		}
		create := Command{
			Dir:  rigDir,
			Name: bin.BD,
			Args: []string{
				"create",
				"--title", taskTitle(task),
				"--description", task.Description,
				"--type", "task",
				"--labels", label,
				"--silent",
			},
		}
		if opts.DryRun {
			printPlan(stdout, create)
			beadIDs[task.ID] = beadPlaceholder(task.ID)
			continue
		}
		res, err := runner.Run(ctx, create)
		if err != nil {
			fmt.Fprintf(stderr, "gt-bridge dispatch: %v\n", err)
			return ExitError
		}
		if res.ExitCode != 0 {
			fmt.Fprintf(stderr, "gt-bridge dispatch: bd create failed: %s\n", strings.TrimSpace(res.Stderr))
			return ExitError
		}
		id := strings.TrimSpace(res.Stdout)
		if id == "" {
			fmt.Fprintf(stderr, "gt-bridge dispatch: bd create returned no bead id for task %s\n", task.ID)
			return ExitError
		}
		beadIDs[task.ID] = id
		fmt.Fprintf(stdout, "bead: %s -> %s\n", task.ID, id)
	}

	for _, task := range pending {
		for _, dep := range task.Depends {
			depTask, ok := findTask(tasks, dep)
			if !ok || depTask.Done {
				continue
			}
			add := Command{
				Dir:  rigDir,
				Name: bin.BD,
				Args: []string{"dep", "add", beadIDs[task.ID], beadIDs[dep]},
			}
			if opts.DryRun {
				printPlan(stdout, add)
				continue
			}
			res, err := runner.Run(ctx, add)
			if err != nil {
				fmt.Fprintf(stderr, "gt-bridge dispatch: %v\n", err)
				return ExitError
			}
			if res.ExitCode != 0 {
				fmt.Fprintf(stderr, "gt-bridge dispatch: bd dep add failed: %s\n", strings.TrimSpace(res.Stderr))
				return ExitError
			}
			fmt.Fprintf(stdout, "dep: %s depends on %s\n", task.ID, dep)
		}
	}

	// The convoy carries every bead of the hand-off, so its progress also
	// counts the tasks that wait for a dependency.
	convoyBeads := make([]string, 0, len(pending))
	for _, task := range pending {
		convoyBeads = append(convoyBeads, beadIDs[task.ID])
	}
	readyBeads := make([]string, 0, len(ready))
	for _, task := range ready {
		readyBeads = append(readyBeads, beadIDs[task.ID])
	}
	convoyCmd := Command{
		Dir:  townRoot,
		Name: bin.GT,
		Args: append([]string{
			"convoy", "create", convoy,
			"--merge", "mr",
			"--base-branch", opts.Base,
		}, convoyBeads...),
	}
	if opts.DryRun {
		printPlan(stdout, convoyCmd)
	} else {
		res, err := runner.Run(ctx, convoyCmd)
		if err != nil {
			fmt.Fprintf(stderr, "gt-bridge dispatch: %v\n", err)
			return ExitError
		}
		if res.ExitCode != 0 {
			fmt.Fprintf(stderr, "gt-bridge dispatch: gt convoy create failed: %s\n", strings.TrimSpace(res.Stderr))
			return ExitError
		}
		fmt.Fprintf(stdout, "convoy: %s created with %d issue(s)\n", convoy, len(convoyBeads))
	}

	for _, task := range ready {
		sling := Command{
			Dir:  townRoot,
			Name: bin.GT,
			Args: []string{"sling", "--no-convoy", beadIDs[task.ID], rig},
		}
		if opts.DryRun {
			printPlan(stdout, sling)
			continue
		}
		res, err := runner.Run(ctx, sling)
		if err != nil {
			fmt.Fprintf(stderr, "gt-bridge dispatch: %v\n", err)
			return ExitError
		}
		if res.ExitCode != 0 {
			fmt.Fprintf(stderr, "gt-bridge dispatch: gt sling failed: %s\n", strings.TrimSpace(res.Stderr))
			return ExitError
		}
		fmt.Fprintf(stdout, "sling: %s -> %s in rig %s\n", task.ID, beadIDs[task.ID], rig)
	}
	return ExitOK
}

// beadLabel is the stable key of the bead of a task. A retried hand-off finds
// the bead by this label and reuses it instead of creating a duplicate.
func beadLabel(stateDir, docPath, taskID string) string {
	sum := sha256.Sum256([]byte(stateDir + "\x00" + docPath + "\x00" + taskID))
	return "gtbridge-" + hex.EncodeToString(sum[:6])
}

// findBeadByLabel returns the ID of the bead that carries the label, or an
// empty ID when the town has no such bead yet.
func findBeadByLabel(ctx context.Context, runner Runner, bin binaries, dir, label string) (string, error) {
	cmd := Command{
		Dir:  dir,
		Name: bin.BD,
		Args: []string{"list", "--label", label, "--json", "--limit", "0", "--status", "all"},
	}
	res, err := runner.Run(ctx, cmd)
	if err != nil {
		return "", err
	}
	if res.ExitCode != 0 {
		return "", fmt.Errorf("bd list failed: %s", strings.TrimSpace(res.Stderr))
	}
	var beads []struct {
		ID     string   `json:"id"`
		Labels []string `json:"labels"`
	}
	if err := json.Unmarshal([]byte(res.Stdout), &beads); err != nil {
		return "", fmt.Errorf("reading bd list output: %w", err)
	}
	for _, bead := range beads {
		for _, candidate := range bead.Labels {
			if candidate == label {
				return bead.ID, nil
			}
		}
	}
	return "", nil
}

// splitReadyTasks separates the unchecked tasks from the ones whose
// dependencies are already satisfied.
func splitReadyTasks(tasks []Task) (pending, ready []Task) {
	for _, task := range tasks {
		if task.Done {
			continue
		}
		pending = append(pending, task)
	}
	for _, task := range pending {
		blocked := false
		for _, dep := range task.Depends {
			depTask, ok := findTask(tasks, dep)
			if !ok || !depTask.Done {
				blocked = true
				break
			}
		}
		if !blocked {
			ready = append(ready, task)
		}
	}
	return pending, ready
}

// findTask looks a task up by identifier.
func findTask(tasks []Task, id string) (Task, bool) {
	for _, task := range tasks {
		if task.ID == id {
			return task, true
		}
	}
	return Task{}, false
}

// gitRevParse resolves a branch tip. An empty tip means the branch does not
// exist yet.
func gitRevParse(ctx context.Context, runner Runner, dir, branch string) (string, error) {
	res, err := runner.Run(ctx, Command{
		Dir:  dir,
		Name: "git",
		Args: []string{"rev-parse", "--verify", "refs/heads/" + branch},
	})
	if err != nil {
		return "", err
	}
	if res.ExitCode != 0 {
		return "", nil
	}
	return strings.TrimSpace(res.Stdout), nil
}

// resolveRig returns the rig that receives the work.
func resolveRig(townRoot, requested string) (string, error) {
	if requested != "" {
		return requested, nil
	}
	rigs, err := readRigs(townRoot)
	if err != nil {
		return "", err
	}
	switch len(rigs) {
	case 0:
		return "", fmt.Errorf("no rig is registered in %s, pass --rig", filepath.Join(townRoot, "mayor", "rigs.json"))
	case 1:
		return rigs[0], nil
	default:
		return "", fmt.Errorf("%d rigs are registered (%s), pass --rig", len(rigs), strings.Join(rigs, ", "))
	}
}

// readRigs reads the rig registry of a town.
func readRigs(townRoot string) ([]string, error) {
	path := filepath.Join(townRoot, "mayor", "rigs.json")
	data, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return nil, nil
		}
		return nil, err
	}
	var registry struct {
		Rigs map[string]json.RawMessage `json:"rigs"`
	}
	if err := json.Unmarshal(data, &registry); err != nil {
		return nil, fmt.Errorf("reading %s: %w", path, err)
	}
	rigs := make([]string, 0, len(registry.Rigs))
	for name := range registry.Rigs {
		rigs = append(rigs, name)
	}
	sort.Strings(rigs)
	return rigs, nil
}

// convoyNameFromDoc derives the convoy name from the feature document name.
func convoyNameFromDoc(doc string) string {
	base := filepath.Base(doc)
	return strings.TrimSuffix(base, filepath.Ext(base))
}

// beadPlaceholder names a bead that a dry run does not create.
func beadPlaceholder(taskID string) string {
	return "<bead:" + taskID + ">"
}

// printPlan writes one planned command.
func printPlan(stdout io.Writer, cmd Command) {
	fmt.Fprintf(stdout, "plan: %s", renderCommand(cmd))
	if cmd.Dir != "" {
		fmt.Fprintf(stdout, " [cwd: %s]", cmd.Dir)
	}
	fmt.Fprintln(stdout)
}

// renderCommand renders a command with quoted arguments.
func renderCommand(cmd Command) string {
	parts := make([]string, 0, len(cmd.Args)+1)
	parts = append(parts, cmd.Name)
	for _, arg := range cmd.Args {
		parts = append(parts, quoteArg(arg))
	}
	return strings.Join(parts, " ")
}

// quoteArg quotes an argument that carries whitespace or quotes.
func quoteArg(arg string) string {
	if arg == "" {
		return `""`
	}
	if strings.ContainsAny(arg, " \t\n\"'") {
		return strconv.Quote(arg)
	}
	return arg
}

// requireDir reports a missing directory.
func requireDir(path string) error {
	info, err := os.Stat(path)
	if err != nil {
		return fmt.Errorf("%s is not available: %w", path, err)
	}
	if !info.IsDir() {
		return fmt.Errorf("%s is not a directory", path)
	}
	return nil
}
