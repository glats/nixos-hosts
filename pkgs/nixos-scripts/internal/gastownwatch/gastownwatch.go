package gastownwatch

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"

	"github.com/glats/nixos-scripts/internal/githubclient"
)

const (
	defaultAPIBase = "https://api.github.com"
	packagePath    = "pkgs/gastown/default.nix"
	pinnedCommit   = "466aa41c"
)

var (
	versionAttrRe = regexp.MustCompile(`(?m)^[ \t]*version = "([^"]+)";`)
	stableTagRe   = regexp.MustCompile(`^v?(\d+)\.(\d+)\.(\d+)$`)
)

type release struct {
	TagName    string `json:"tag_name"`
	Draft      bool   `json:"draft"`
	Prerelease bool   `json:"prerelease"`
}

type semver [3]int

func parseSemver(tag string) (semver, bool) {
	m := stableTagRe.FindStringSubmatch(strings.TrimSpace(tag))
	if m == nil {
		return semver{}, false
	}
	var s semver
	for i := range s {
		s[i], _ = strconv.Atoi(m[i+1])
	}
	return s, true
}

func (a semver) less(b semver) bool {
	for i := range a {
		if a[i] != b[i] {
			return a[i] < b[i]
		}
	}
	return false
}

func apiBase() string {
	if v := strings.TrimSpace(os.Getenv("GITHUB_API_URL")); v != "" {
		return strings.TrimRight(v, "/")
	}
	return defaultAPIBase
}

func Run(root string) error {
	base := apiBase()
	if err := Check(root, base, githubclient.New(base), os.Stdout); err != nil {
		fmt.Fprintf(os.Stderr, "warning: gastown release check: %v\n", err)
	}
	return nil
}

func Check(root, apiBase string, client *http.Client, out io.Writer) error {
	data, err := os.ReadFile(filepath.Join(root, packagePath))
	if err != nil {
		return err
	}
	m := versionAttrRe.FindStringSubmatch(string(data))
	if m == nil {
		return fmt.Errorf("%s: version literal not found", packagePath)
	}
	currentText := m[1]
	current, ok := parseSemver(currentText)
	if !ok {
		return fmt.Errorf("%s: unsupported version %q", packagePath, currentText)
	}

	url := strings.TrimRight(apiBase, "/") + "/repos/gastownhall/gastown/releases?per_page=20"
	resp, err := client.Get(url)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return githubclient.StatusError("gastownhall/gastown", resp)
	}

	var rels []release
	if err := json.NewDecoder(resp.Body).Decode(&rels); err != nil {
		return err
	}

	newest := current
	newestText := currentText
	for _, r := range rels {
		if r.Draft || r.Prerelease {
			continue
		}
		v, ok := parseSemver(r.TagName)
		if !ok {
			continue
		}
		if newest.less(v) {
			newest = v
			newestText = strings.TrimPrefix(strings.TrimSpace(r.TagName), "v")
		}
	}

	if current.less(newest) {
		fmt.Fprintf(out, "gastown %s is available (pinned %s with local patches); check whether it contains %s before running T8 in odd/tasks/gastown-native-architecture.md\n",
			newestText, currentText, pinnedCommit)
	}
	return nil
}
