package gtnative

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"
)

// ProviderProfileEnv is the systemd environment variable that carries the
// declarative provider profile of a native town. The unit declares it and
// the town writes the applied value to <state>/applied-spec.json.
const ProviderProfileEnv = "GASTOWN_PROVIDER_PROFILE"

// AppliedSpecFile is the file where a town records the profile it started
// with.
const AppliedSpecFile = "applied-spec.json"

// systemdTimeLayout is the timestamp layout of systemctl show.
const systemdTimeLayout = "Mon 2006-01-02 15:04:05 MST"

// quotaPatterns are the known provider quota and authentication errors. They
// are matched against the tmux panes, the town event log and the journal.
var quotaPatterns = []struct {
	label string
	re    *regexp.Regexp
}{
	{"usage limit", regexp.MustCompile(`(?i)usage limit`)},
	{"rate limit", regexp.MustCompile(`(?i)rate limit`)},
	{"429", regexp.MustCompile(`\b429\b`)},
	{"Missing bearer", regexp.MustCompile(`(?i)missing bearer`)},
	{"expired or was revoked", regexp.MustCompile(`(?i)expired or was revoked`)},
	{"Not logged in", regexp.MustCompile(`(?i)not logged in`)},
	{"invalid x-api-key", regexp.MustCompile(`(?i)invalid x-api-key`)},
}

// unitInfo holds what the systemd unit says about a town.
type unitInfo struct {
	// State is the ActiveState and SubState of the unit.
	State string
	// Profile is the provider profile the unit declares.
	Profile string
	// ActiveEnter is the moment the unit entered the active state.
	ActiveEnter time.Time
	// HasActiveEnter reports whether ActiveEnter is known.
	HasActiveEnter bool
}

// StatusOptions configures the read-only health report of a native town.
type StatusOptions struct {
	// StateDir is the town state directory.
	StateDir string
	// Town is the town name; empty means the state directory name.
	Town string
	// Unit is the systemd user unit; empty means gastown-town-<town>.service.
	Unit string
	// Rig is the rig whose polecats are listed; empty means the only rig
	// registered in the town.
	Rig string
}

// Status reports the health of a native town. It never changes anything: it
// reads the systemd unit state, the applied provider profile, the Gas Town
// JSON, the town panes, the town event log and the journal.
func Status(ctx context.Context, runner Runner, opts StatusOptions, stdout, stderr io.Writer) int {
	if opts.StateDir == "" {
		fmt.Fprintln(stderr, "gt-bridge status: --state is required")
		return ExitError
	}
	town := opts.Town
	if town == "" {
		town = filepath.Base(opts.StateDir)
	}
	unit := opts.Unit
	if unit == "" {
		unit = "gastown-town-" + town + ".service"
	}
	townRoot := filepath.Join(opts.StateDir, "town")
	tmuxDir := filepath.Join(opts.StateDir, "tmux")
	bin := binariesFromEnv(os.Getenv)

	violation := false
	failure := false

	fmt.Fprintf(stdout, "town: %s\n", town)

	info, err := readUnitState(ctx, runner, unit, stdout)
	if err != nil {
		failure = true
		fmt.Fprintf(stderr, "gt-bridge status: %v\n", err)
	} else {
		fmt.Fprintf(stdout, "unit: %s %s\n", unit, info.State)
	}

	appliedProfile, appliedAt, err := readAppliedSpec(filepath.Join(opts.StateDir, AppliedSpecFile))
	if err != nil {
		failure = true
		fmt.Fprintf(stderr, "gt-bridge status: %v\n", err)
	}
	if info.Profile != "" && info.Profile != appliedProfile {
		fmt.Fprintf(stdout, "profile pending restart: declared=%s applied=%s\n", info.Profile, appliedProfile)
	} else if appliedProfile != "" {
		if appliedAt == "" {
			fmt.Fprintf(stdout, "profile: %s\n", appliedProfile)
		} else {
			fmt.Fprintf(stdout, "profile: %s (applied at %s)\n", appliedProfile, appliedAt)
		}
	}

	if reportConvoys(ctx, runner, bin, townRoot, stdout) {
		failure = true
	}
	if reportTownStatus(ctx, runner, bin, townRoot, stdout) {
		failure = true
	}
	if reportPolecats(ctx, runner, bin, townRoot, opts.Rig, stdout) {
		failure = true
	}

	quota, quotaErr := scanQuota(ctx, runner, bin, tmuxDir, townRoot, unit, info, stdout)
	if quotaErr != nil {
		failure = true
		fmt.Fprintf(stderr, "gt-bridge status: %v\n", quotaErr)
	}
	if quota {
		violation = true
	}

	switch {
	case violation:
		return ExitViolation
	case failure:
		return ExitError
	default:
		return ExitOK
	}
}

// readUnitState reads the systemd state of the town unit, the provider
// profile it declares and the moment it entered the active state.
func readUnitState(ctx context.Context, runner Runner, unit string, stdout io.Writer) (unitInfo, error) {
	cmd := Command{
		Name: "systemctl",
		Args: []string{"--user", "show", unit, "--property=ActiveState", "--property=SubState", "--property=Environment", "--property=ActiveEnterTimestamp", "--no-pager"},
	}
	res, err := runner.Run(ctx, cmd)
	if err != nil {
		reportProbeFailure(stdout, cmd, err.Error())
		return unitInfo{}, err
	}
	if res.ExitCode != 0 {
		message := strings.TrimSpace(res.Stderr)
		if strings.Contains(message, "could not be found") || strings.Contains(message, "No such file") {
			return unitInfo{State: "not found"}, nil
		}
		reportProbeFailure(stdout, cmd, message)
		return unitInfo{}, fmt.Errorf("systemctl --user show %s failed: %s", unit, message)
	}
	properties := parseSystemdProperties(res.Stdout)
	state := properties["ActiveState"]
	if sub := properties["SubState"]; sub != "" {
		state += "/" + sub
	}
	if state == "" {
		state = "unknown"
	}
	info := unitInfo{
		State:   state,
		Profile: parseSystemdEnvironment(properties["Environment"])[ProviderProfileEnv],
	}
	if entered, err := time.Parse(systemdTimeLayout, strings.TrimSpace(properties["ActiveEnterTimestamp"])); err == nil {
		info.ActiveEnter = entered
		info.HasActiveEnter = true
	}
	return info, nil
}

// readAppliedSpec reads the profile a town recorded when it started.
func readAppliedSpec(path string) (string, string, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return "", "", nil
		}
		return "", "", err
	}
	var spec struct {
		Profile   string `json:"profile"`
		AppliedAt string `json:"appliedAt"`
	}
	if err := json.Unmarshal(data, &spec); err != nil {
		return "", "", fmt.Errorf("reading %s: %w", path, err)
	}
	return spec.Profile, spec.AppliedAt, nil
}

// reportConvoys prints the open convoys of the town. It reports whether the
// probe failed.
func reportConvoys(ctx context.Context, runner Runner, bin binaries, townRoot string, stdout io.Writer) bool {
	cmd := Command{
		Dir:  townRoot,
		Name: bin.GT,
		Args: []string{"convoy", "list", "--json"},
	}
	res, err := runner.Run(ctx, cmd)
	if err != nil {
		reportProbeFailure(stdout, cmd, err.Error())
		return true
	}
	if res.ExitCode != 0 {
		reportProbeFailure(stdout, cmd, strings.TrimSpace(res.Stderr))
		return true
	}
	var convoys []struct {
		ID        string `json:"id"`
		Title     string `json:"title"`
		Status    string `json:"status"`
		Completed int    `json:"completed"`
		Total     int    `json:"total"`
	}
	if err := json.Unmarshal([]byte(res.Stdout), &convoys); err != nil {
		reportProbeFailure(stdout, cmd, err.Error())
		return true
	}
	for _, convoy := range convoys {
		fmt.Fprintf(stdout, "convoy: %s %s %s %d/%d\n", convoy.ID, convoy.Title, convoy.Status, convoy.Completed, convoy.Total)
	}
	return false
}

// reportTownStatus prints the native town status. It reports whether the
// probe failed.
func reportTownStatus(ctx context.Context, runner Runner, bin binaries, townRoot string, stdout io.Writer) bool {
	cmd := Command{
		Dir:  townRoot,
		Name: bin.GT,
		Args: []string{"status", "--json"},
	}
	res, err := runner.Run(ctx, cmd)
	if err != nil {
		reportProbeFailure(stdout, cmd, err.Error())
		return true
	}
	if res.ExitCode != 0 {
		reportProbeFailure(stdout, cmd, strings.TrimSpace(res.Stderr))
		return true
	}
	var status struct {
		Name     string `json:"name"`
		Location string `json:"location"`
		Daemon   any    `json:"daemon"`
		Dolt     any    `json:"dolt"`
		Rigs     any    `json:"rigs"`
	}
	if err := json.Unmarshal([]byte(res.Stdout), &status); err != nil {
		reportProbeFailure(stdout, cmd, err.Error())
		return true
	}
	fmt.Fprintf(stdout, "gt: town=%s location=%s daemon=%s dolt=%s rigs=%s\n",
		status.Name, status.Location, renderState(status.Daemon), renderState(status.Dolt), renderState(status.Rigs))
	return false
}

// reportPolecats prints the polecats of one rig. It reports whether the probe
// failed.
func reportPolecats(ctx context.Context, runner Runner, bin binaries, townRoot, requested string, stdout io.Writer) bool {
	rig := requested
	if rig == "" {
		rigs, err := readRigs(townRoot)
		if err != nil {
			reportProbeFailure(stdout, Command{Dir: townRoot, Name: bin.GT, Args: []string{"polecat", "list", "--json"}}, err.Error())
			return true
		}
		if len(rigs) != 1 {
			return false
		}
		rig = rigs[0]
	}
	cmd := Command{
		Dir:  townRoot,
		Name: bin.GT,
		Args: []string{"polecat", "list", rig, "--json"},
	}
	res, err := runner.Run(ctx, cmd)
	if err != nil {
		reportProbeFailure(stdout, cmd, err.Error())
		return true
	}
	if res.ExitCode != 0 {
		reportProbeFailure(stdout, cmd, strings.TrimSpace(res.Stderr))
		return true
	}
	var polecats []struct {
		Rig   string `json:"rig"`
		Name  string `json:"name"`
		State string `json:"state"`
		Issue string `json:"issue"`
	}
	if err := json.Unmarshal([]byte(res.Stdout), &polecats); err != nil {
		reportProbeFailure(stdout, cmd, err.Error())
		return true
	}
	for _, polecat := range polecats {
		fmt.Fprintf(stdout, "polecat: %s/%s %s %s\n", polecat.Rig, polecat.Name, polecat.State, polecat.Issue)
	}
	return false
}

// scanQuota looks for provider quota and authentication errors in the town
// panes, the town event log and the journal.
//
// The event log and the journal keep the history of the previous runs of the
// unit, so an error of a run that already ended would fail the status
// forever. Only the entries newer than the current start of the unit count.
func scanQuota(ctx context.Context, runner Runner, bin binaries, tmuxDir, townRoot, unit string, info unitInfo, stdout io.Writer) (bool, error) {
	found := false

	entries, err := os.ReadDir(tmuxDir)
	if err != nil && !os.IsNotExist(err) {
		return found, err
	}
	env := tmuxEnv(tmuxDir)
	for _, entry := range entries {
		if entry.IsDir() {
			continue
		}
		socket := filepath.Join(tmuxDir, entry.Name())
		res, err := runner.Run(ctx, Command{
			Env:  env,
			Name: bin.Tmux,
			Args: []string{"-S", socket, "list-panes", "-a", "-F", "#{session_name}:#{window_index}.#{pane_index}"},
		})
		if err != nil || res.ExitCode != 0 {
			continue
		}
		for _, target := range strings.Split(res.Stdout, "\n") {
			target = strings.TrimSpace(target)
			if target == "" {
				continue
			}
			capture, err := runner.Run(ctx, Command{
				Env:  env,
				Name: bin.Tmux,
				Args: []string{"-S", socket, "capture-pane", "-p", "-S", "-40", "-t", target},
			})
			if err != nil || capture.ExitCode != 0 {
				continue
			}
			if label, ok := detectQuota(capture.Stdout); ok {
				found = true
				fmt.Fprintf(stdout, "quota: %s in tmux pane %s\n", label, target)
			}
		}
	}

	eventsPath := filepath.Join(townRoot, ".events.jsonl")
	if data, err := os.ReadFile(eventsPath); err == nil {
		if info.HasActiveEnter {
			fmt.Fprintf(stdout, "events: only entries newer than %s are considered\n", info.ActiveEnter.Format(time.RFC3339))
		} else {
			fmt.Fprintln(stdout, "events: no time cutoff available, every entry is considered")
		}
		for _, line := range strings.Split(string(data), "\n") {
			line = strings.TrimSpace(line)
			if line == "" {
				continue
			}
			if info.HasActiveEnter {
				stamp, ok := eventTimestamp(line)
				if !ok || !stamp.After(info.ActiveEnter) {
					continue
				}
			}
			if label, ok := detectQuota(line); ok {
				found = true
				fmt.Fprintf(stdout, "quota: %s in %s\n", label, eventsPath)
			}
		}
	}

	journalArgs := []string{"--user", "-u", unit, "--no-pager", "-n", "200"}
	if info.HasActiveEnter {
		journalArgs = append(journalArgs, "--since", info.ActiveEnter.Format(time.RFC3339))
	}
	journal, err := runner.Run(ctx, Command{Name: "journalctl", Args: journalArgs})
	if err == nil && journal.ExitCode == 0 {
		if label, ok := detectQuota(journal.Stdout); ok {
			found = true
			fmt.Fprintf(stdout, "quota: %s in journal of %s\n", label, unit)
		}
	}
	return found, nil
}

// eventTimestamp reads the timestamp of one event log entry.
func eventTimestamp(line string) (time.Time, bool) {
	var event struct {
		TS        string `json:"ts"`
		Timestamp string `json:"timestamp"`
	}
	if err := json.Unmarshal([]byte(line), &event); err != nil {
		return time.Time{}, false
	}
	value := event.TS
	if value == "" {
		value = event.Timestamp
	}
	if value == "" {
		return time.Time{}, false
	}
	stamp, err := time.Parse(time.RFC3339, value)
	if err != nil {
		return time.Time{}, false
	}
	return stamp, true
}

// reportProbeFailure prints a failed probe in the report, with its name and
// its cause.
func reportProbeFailure(stdout io.Writer, cmd Command, cause string) {
	if cause == "" {
		cause = "unknown error"
	}
	fmt.Fprintf(stdout, "probe failed: %s: %s\n", renderCommand(cmd), cause)
}

// detectQuota reports the first known quota or authentication error in text.
func detectQuota(text string) (string, bool) {
	for _, pattern := range quotaPatterns {
		if pattern.re.MatchString(text) {
			return pattern.label, true
		}
	}
	return "", false
}

// tmuxEnv builds the environment of the tmux calls: the socket directory of
// the town, and no GT_TMUX_SOCKET, so the socket stays the one the town
// derives natively.
func tmuxEnv(tmuxDir string) []string {
	var env []string
	for _, entry := range os.Environ() {
		if strings.HasPrefix(entry, "GT_TMUX_SOCKET=") {
			continue
		}
		env = append(env, entry)
	}
	return append(env, "TMUX_TMPDIR="+tmuxDir)
}

// parseSystemdProperties parses the "Key=Value" lines of systemctl show.
func parseSystemdProperties(out string) map[string]string {
	properties := map[string]string{}
	for _, line := range strings.Split(out, "\n") {
		key, value, found := strings.Cut(strings.TrimSpace(line), "=")
		if !found || key == "" {
			continue
		}
		properties[key] = value
	}
	return properties
}

// parseSystemdEnvironment parses the Environment property of a unit.
func parseSystemdEnvironment(value string) map[string]string {
	env := map[string]string{}
	var current strings.Builder
	inQuotes := false
	fields := []string{}
	for _, r := range value {
		switch {
		case r == '"':
			inQuotes = !inQuotes
		case r == ' ' && !inQuotes:
			if current.Len() > 0 {
				fields = append(fields, current.String())
				current.Reset()
			}
		default:
			current.WriteRune(r)
		}
	}
	if current.Len() > 0 {
		fields = append(fields, current.String())
	}
	for _, field := range fields {
		key, item, found := strings.Cut(field, "=")
		if !found {
			continue
		}
		env[key] = item
	}
	return env
}

// renderState renders a JSON value of the Gas Town output in one line.
func renderState(value any) string {
	switch typed := value.(type) {
	case nil:
		return "unknown"
	case string:
		if typed == "" {
			return "unknown"
		}
		return typed
	case bool:
		if typed {
			return "yes"
		}
		return "no"
	case map[string]any:
		for _, key := range []string{"status", "state", "running"} {
			if item, ok := typed[key]; ok {
				return renderState(item)
			}
		}
	}
	data, err := json.Marshal(value)
	if err != nil {
		return "unknown"
	}
	return string(data)
}
