package main

import (
	"os"

	"github.com/glats/nixos-scripts/internal/gtnative"
)

func main() {
	os.Exit(gtnative.ClaudePrepareMain(os.Args[1:], os.Stdout, os.Stderr))
}
