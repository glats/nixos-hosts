package gastown

import (
	"fmt"
	"os"
	"path/filepath"
)

func (c Config) managedUnit(project string) string {
	if c.ConfigHome == "" || !namePattern.MatchString(project) {
		return ""
	}
	return filepath.Join(c.ConfigHome, "systemd", "user", "gastown-campaign-"+project+".service")
}

func (c Config) RefuseUnmanaged(project, command string) error {
	unit := c.managedUnit(project)
	if c.ManagedService || unit == "" {
		return nil
	}
	if _, err := os.Stat(unit); err != nil {
		return nil
	}
	stop := filepath.Join(c.State, "swarm", project, "STOP")
	return fmt.Errorf("%s is declared in Nix (home.gastown.campaigns.%s), so %q runs only inside its service.\n"+
		"Its agent chains come from the active OpenCode profile (home.opencode.activeProviderName) and the service supplies the provider tokens.\n"+
		"Start it with: rm -f %s && systemctl --user start gastown-campaign-%s\n"+
		"To change models, change the profile and rebuild; do not edit swarm.json", project, project, command, stop, project)
}
