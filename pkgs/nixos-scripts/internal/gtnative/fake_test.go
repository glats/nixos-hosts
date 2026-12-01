package gtnative

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
)

// fakeRunner records every command it is asked to run and answers from a
// handler. It keeps the package hermetic: no real git, bd, gt, systemctl,
// tmux or journalctl process is ever started by a test.
type fakeRunner struct {
	mu       sync.Mutex
	calls    []Command
	handler  func(Command) (Result, error)
	lookPath func(string) (string, error)
}

func (f *fakeRunner) Run(ctx context.Context, cmd Command) (Result, error) {
	f.mu.Lock()
	f.calls = append(f.calls, cmd)
	f.mu.Unlock()
	if f.handler == nil {
		return Result{ExitCode: 127}, fmt.Errorf("unexpected command: %s", cmd)
	}
	return f.handler(cmd)
}

// LookPath resolves an executable the way the real runner does.
func (f *fakeRunner) LookPath(file string) (string, error) {
	f.mu.Lock()
	handler := f.lookPath
	f.mu.Unlock()
	if handler != nil {
		return handler(file)
	}
	return filepath.Join("/usr/bin", file), nil
}

// ran returns every recorded command as a single string.
func (f *fakeRunner) ran() []string {
	f.mu.Lock()
	defer f.mu.Unlock()
	out := make([]string, 0, len(f.calls))
	for _, c := range f.calls {
		out = append(out, c.String())
	}
	return out
}

// ranCommands returns every recorded command.
func (f *fakeRunner) ranCommands() []Command {
	f.mu.Lock()
	defer f.mu.Unlock()
	return append([]Command(nil), f.calls...)
}

// ranContaining returns the recorded commands whose rendering contains needle.
func (f *fakeRunner) ranContaining(needle string) []string {
	var out []string
	for _, c := range f.ran() {
		if strings.Contains(c, needle) {
			out = append(out, c)
		}
	}
	return out
}

func writeFile(t *testing.T, path, content string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatalf("mkdir %s: %v", filepath.Dir(path), err)
	}
	if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
		t.Fatalf("write %s: %v", path, err)
	}
}
