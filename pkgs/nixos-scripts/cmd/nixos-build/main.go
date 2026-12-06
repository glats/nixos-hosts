package main

import (
	"fmt"
	"os"

	"github.com/glats/nixos-scripts/internal/nixbuild"
	"github.com/glats/nixos-scripts/internal/reporoot"
)

const usageText = `Usage: nixos-build [command] [--raw] [--no-nom]

Commands:
  switch     Build and activate (default)
  boot       Build and activate on next boot (NixOS only)
  test       Build and activate in test environment (NixOS only)
  upgrade    Update all managed software sources (no build or activation)
  dry        Dry-activate (show changes only)
  check      Validate flake
  build      Dry-build only
  safe       Sequential: check -> build -> dry -> switch

Options:
  --raw      Use nixos-rebuild instead of nh (Linux only)
  --no-nom   Disable nix-output-monitor

Flake: NIXOS_REPO, or the current git worktree when it belongs to the
same repository (for example a herdr worktree).

upgrade updates OpenCode (executable and npm closure), BrowserMCP, the quota
plugin (within its major), GitHub release binaries, Gentle AI, Engram,
Ponytail, other source packages and all flake inputs (including llm-agents for
antigravity-cli, herdr and claude-code) to their latest releases, and checks
whether a newer stable Gas Town release has been published. It never builds
or activates; run check to validate and switch to build and activate. A new
quota major, tinkertool and the nixpkgs overrides in overlays/ are updated by
hand (see docs/software-updates.md).
upgrade uses GITHUB_TOKEN, GH_TOKEN or a logged-in gh to avoid GitHub's
unauthenticated rate limit; the token is passed only to the child processes.
`

func main() {
	command, raw, noNom := nixbuild.ParseArgs(os.Args[1:])

	root, err := reporoot.Resolve()
	if err != nil {
		fmt.Fprintln(os.Stderr, "ERROR:", err)
		os.Exit(1)
	}

	if nixbuild.IsHelp(command) {
		fmt.Print(usageText)
		os.Exit(0)
	}

	darwin := nixbuild.IsDarwin()
	nhPath, nomPath := nixbuild.DetectTools(darwin)
	hostname := nixbuild.ResolveHost(darwin, os.Getenv, os.Hostname)

	env := nixbuild.Env{
		Darwin:    darwin,
		Raw:       raw,
		NoNom:     noNom,
		HasNH:     nhPath != "",
		HasNom:    nomPath != "",
		NomPath:   nomPath,
		Hostname:  hostname,
		FlakePath: reporoot.FlakePath(root),
	}

	if !nixbuild.IsKnown(command) {

		fmt.Println("Unknown command: " + command)
		fmt.Println("Run 'nixos-build help' for usage")
		os.Exit(1)
	}

	if command == "upgrade" {
		nixbuild.ApplyGitHubAuth()
	}

	os.Exit(nixbuild.Run(nixbuild.Steps(env, command), env.NomPath))
}
