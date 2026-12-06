package gastownwatch

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const gastownFixture = `{ lib, buildGoModule }:
buildGoModule {
  pname = "gastown";
  version = "1.2.1";
}
`

func writePackageFixture(t *testing.T) string {
	t.Helper()
	root := t.TempDir()
	path := filepath.Join(root, packagePath)
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(gastownFixture), 0o644); err != nil {
		t.Fatal(err)
	}
	return root
}

func releaseServer(t *testing.T, status int, payload any) *httptest.Server {
	t.Helper()
	return httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/repos/gastownhall/gastown/releases" {
			http.NotFound(w, r)
			return
		}
		w.WriteHeader(status)
		if payload != nil {
			_ = json.NewEncoder(w).Encode(payload)
		}
	}))
}

func TestSameVersionIsSilent(t *testing.T) {
	root := writePackageFixture(t)
	srv := releaseServer(t, http.StatusOK, []release{
		{TagName: "v1.2.1"},
	})
	defer srv.Close()

	var out bytes.Buffer
	if err := Check(root, srv.URL, srv.Client(), &out); err != nil {
		t.Fatal(err)
	}
	if out.Len() != 0 {
		t.Fatalf("unexpected output: %q", out.String())
	}
	got, err := os.ReadFile(filepath.Join(root, packagePath))
	if err != nil {
		t.Fatal(err)
	}
	if string(got) != gastownFixture {
		t.Fatalf("package file was modified:\n%s", got)
	}
}

func TestNewerStablePrintsNoticeWithoutModifyingFile(t *testing.T) {
	root := writePackageFixture(t)
	srv := releaseServer(t, http.StatusOK, []release{
		{TagName: "v1.2.1"},
		{TagName: "v1.3.0"},
	})
	defer srv.Close()

	var out bytes.Buffer
	if err := Check(root, srv.URL, srv.Client(), &out); err != nil {
		t.Fatal(err)
	}
	msg := out.String()
	for _, want := range []string{"1.3.0", "1.2.1", "466aa41c"} {
		if !strings.Contains(msg, want) {
			t.Fatalf("notice %q missing %q", msg, want)
		}
	}
	got, err := os.ReadFile(filepath.Join(root, packagePath))
	if err != nil {
		t.Fatal(err)
	}
	if string(got) != gastownFixture {
		t.Fatalf("package file was modified:\n%s", got)
	}
}

func TestPrereleaseAndDraftAreIgnored(t *testing.T) {
	root := writePackageFixture(t)
	srv := releaseServer(t, http.StatusOK, []release{
		{TagName: "v1.3.0-rc.1", Prerelease: true},
		{TagName: "v1.4.0", Draft: true},
		{TagName: "v1.2.1"},
	})
	defer srv.Close()

	var out bytes.Buffer
	if err := Check(root, srv.URL, srv.Client(), &out); err != nil {
		t.Fatal(err)
	}
	if out.Len() != 0 {
		t.Fatalf("unexpected output for prerelease/draft: %q", out.String())
	}
}

func TestAPIErrorReturnsErrorCleanly(t *testing.T) {
	root := writePackageFixture(t)
	srv := releaseServer(t, http.StatusForbidden, map[string]string{"message": "rate limit"})
	defer srv.Close()

	var out bytes.Buffer
	err := Check(root, srv.URL, srv.Client(), &out)
	if err == nil {
		t.Fatal("expected error for 403 response")
	}
	if out.Len() != 0 {
		t.Fatalf("unexpected stdout on error: %q", out.String())
	}
}
