package main

import (
	"reflect"
	"strings"
	"testing"

	"github.com/glats/nixos-scripts/internal/nixbuild"
)

func TestUsageTextHasNoCachePush(t *testing.T) {
	for _, gone := range []string{"NIX_CACHE_PUSH", "thinkcentre", "relay"} {
		if strings.Contains(usageText, gone) {
			t.Errorf("usage must not mention %q: nixos-build no longer pushes to thinkcentre", gone)
		}
	}
}

func TestLinuxCheckStepsUnchanged(t *testing.T) {
	env := nixbuild.Env{Darwin: false, Raw: true, FlakePath: "/etc/nixos"}
	got := nixbuild.Steps(env, "check")
	want := []nixbuild.Step{
		{Kind: nixbuild.KindEcho, Echo: "> Validating flake..."},
		{Kind: nixbuild.KindExec, Args: []string{"nix", "flake", "check"}},
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("linux check steps = %+v, want %+v", got, want)
	}
}
