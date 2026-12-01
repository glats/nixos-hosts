package gtnative

import (
	"errors"
	"fmt"
	"strings"
)

// errNotATask marks a line that is not a task entry of an ODD feature
// document.
var errNotATask = errors.New("not a task line")

// Task is one entry of the "## Tasks" section of an ODD feature document.
type Task struct {
	// ID is the task identifier, for example "T5".
	ID string
	// Done reports whether the task is already checked.
	Done bool
	// Depends holds the task identifiers read from the explicit "Depends:"
	// field. It is empty for "Depends: none".
	Depends []string
	// Summary is the free-form text that follows the "Depends:" field.
	Summary string
	// Description is the whole task line.
	Description string
	// Line is the 1-based line number in the document.
	Line int
}

// ParseTasks reads the task lines of an ODD feature document.
//
// Only the explicit "Depends:" field of an unchecked task is authoritative.
// A missing field is an error, so the hand-off fails closed instead of
// guessing an order, while free-form prose in any other field (for example
// "Status: pending (after T1-T4)") is ignored.
func ParseTasks(doc string) ([]Task, error) {
	var tasks []Task
	for i, line := range strings.Split(doc, "\n") {
		task, hasDepends, err := parseTaskLine(line, i+1)
		if errors.Is(err, errNotATask) {
			continue
		}
		if err != nil {
			return nil, err
		}
		if !task.Done && !hasDepends {
			return nil, fmt.Errorf("task %s (line %d) has no Depends: field", task.ID, task.Line)
		}
		tasks = append(tasks, task)
	}
	return tasks, nil
}

// parseTaskLine parses one task line. It returns errNotATask when the line
// carries no task entry.
func parseTaskLine(line string, lineNo int) (Task, bool, error) {
	trimmed := strings.TrimSpace(line)
	var done bool
	switch {
	case strings.HasPrefix(trimmed, "- [ ] "):
	case strings.HasPrefix(trimmed, "- [x] "), strings.HasPrefix(trimmed, "- [X] "):
		done = true
	default:
		return Task{}, false, errNotATask
	}

	segments := strings.Split(strings.TrimSpace(trimmed[len("- [ ] "):]), "|")
	task := Task{Done: done, Description: trimmed, Line: lineNo}
	task.ID = strings.TrimSpace(segments[0])
	if task.ID == "" {
		return Task{}, false, errNotATask
	}

	hasDepends := false
	for i, segment := range segments {
		key, value, found := strings.Cut(segment, ":")
		if !found || !strings.EqualFold(strings.TrimSpace(key), "depends") {
			continue
		}
		deps, err := parseDepends(value)
		if err != nil {
			return Task{}, false, fmt.Errorf("task %s (line %d): %w", task.ID, task.Line, err)
		}
		hasDepends = true
		task.Depends = deps
		if i+1 < len(segments) {
			task.Summary = strings.TrimSpace(segments[i+1])
		}
	}
	return task, hasDepends, nil
}

// parseDepends reads the value of a "Depends:" field. "none" means no
// dependency at all.
func parseDepends(value string) ([]string, error) {
	value = strings.TrimSpace(value)
	if value == "" {
		return nil, errors.New("the Depends field is empty")
	}
	if strings.EqualFold(value, "none") {
		return nil, nil
	}
	var deps []string
	for _, part := range strings.Split(value, ",") {
		dep := strings.TrimSpace(part)
		if dep == "" {
			return nil, fmt.Errorf("the Depends field %q has an empty entry", value)
		}
		deps = append(deps, dep)
	}
	return deps, nil
}

// taskTitle builds the bead title of a task.
func taskTitle(task Task) string {
	summary := strings.TrimSpace(task.Summary)
	if summary == "" {
		return task.ID
	}
	const maxSummary = 90
	if len(summary) > maxSummary {
		summary = strings.TrimSpace(summary[:maxSummary]) + "…"
	}
	return task.ID + ": " + summary
}
