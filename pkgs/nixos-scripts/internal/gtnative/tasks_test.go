package gtnative

import (
	"strings"
	"testing"
)

func TestParseTasksRejectsUncheckedTaskWithoutDepends(t *testing.T) {
	doc := strings.Join([]string{
		"## Tasks",
		"",
		"- [x] T0 | S1 | Depends: none | Finished task.",
		"- [ ] T1 | S1 | Depends: none | First pending task.",
		"- [ ] T2 | S1 | Second pending task without a Depends field.",
		"",
	}, "\n")

	_, err := ParseTasks(doc)
	if err == nil {
		t.Fatal("ParseTasks accepted an unchecked task without a Depends: field")
	}
	if !strings.Contains(err.Error(), "T2") {
		t.Fatalf("error %q does not name the offending task", err)
	}
	if !strings.Contains(err.Error(), "Depends") {
		t.Fatalf("error %q does not mention the Depends field", err)
	}
}

func TestParseTasksAcceptsCheckedTaskWithoutDepends(t *testing.T) {
	doc := "- [x] T0 | S1 | Finished task without a Depends field.\n"

	tasks, err := ParseTasks(doc)
	if err != nil {
		t.Fatalf("ParseTasks rejected a checked task without Depends: %v", err)
	}
	if len(tasks) != 1 {
		t.Fatalf("parsed %d tasks, want 1", len(tasks))
	}
	if !tasks[0].Done || tasks[0].ID != "T0" {
		t.Fatalf("task = %+v, want a done task with ID T0", tasks[0])
	}
}

func TestParseTasksToleratesFreeFormStatusProse(t *testing.T) {
	doc := strings.Join([]string{
		"- [ ] T5 | S2, S3, S5 | Depends: T0 | Minimal Go bridge gt-bridge plus skills. | Surface: repo | Verify: go test | Route: inline | Status: pending (after T1-T4) | Commit: -",
		"",
	}, "\n")

	tasks, err := ParseTasks(doc)
	if err != nil {
		t.Fatalf("ParseTasks choked on free-form Status prose: %v", err)
	}
	if len(tasks) != 1 {
		t.Fatalf("parsed %d tasks, want 1", len(tasks))
	}
	task := tasks[0]
	if task.ID != "T5" {
		t.Fatalf("ID = %q, want T5", task.ID)
	}
	if len(task.Depends) != 1 || task.Depends[0] != "T0" {
		t.Fatalf("Depends = %v, want [T0]", task.Depends)
	}
	if task.Summary != "Minimal Go bridge gt-bridge plus skills." {
		t.Fatalf("Summary = %q", task.Summary)
	}
	if task.Done {
		t.Fatal("task parsed as done")
	}
}

func TestParseTasksReadsOnlyTheDependsField(t *testing.T) {
	doc := strings.Join([]string{
		"- [ ] T1 | S1 | Depends: none | Ready task.",
		"- [ ] T2 | S1 | Depends: T1, T3 | Blocked task.",
		"",
	}, "\n")

	tasks, err := ParseTasks(doc)
	if err != nil {
		t.Fatalf("ParseTasks: %v", err)
	}
	if len(tasks) != 2 {
		t.Fatalf("parsed %d tasks, want 2", len(tasks))
	}
	if len(tasks[0].Depends) != 0 {
		t.Fatalf("T1 depends = %v, want none", tasks[0].Depends)
	}
	if len(tasks[1].Depends) != 2 || tasks[1].Depends[0] != "T1" || tasks[1].Depends[1] != "T3" {
		t.Fatalf("T2 depends = %v, want [T1 T3]", tasks[1].Depends)
	}
}
