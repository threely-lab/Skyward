package core

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/metacubex/mihomo/config"
	"go.yaml.in/yaml/v3"
)

func TestStripHostServiceKeys(t *testing.T) {
	raw := config.DefaultRawConfig()
	raw.Listeners = []map[string]any{{"name": "in", "type": "socks", "port": 1080}}
	raw.ShadowSocksConfig = "ss://cipher:password@:1234"
	raw.TuicServer.Enable = true
	raw.IPTables.Enable = true
	raw.DNS.Listen = "0.0.0.0:53"
	raw.NTP.WriteToSystem = true
	raw.ExternalControllerUnix = "/tmp/core.sock"
	raw.ExternalDohServer = "/dns-query"
	raw.ExternalController = "127.0.0.1:9090"
	raw.Secret = "user-secret"

	stripHostServiceKeys(raw)

	if raw.Listeners != nil || raw.ShadowSocksConfig != "" || raw.TuicServer.Enable ||
		raw.IPTables.Enable || raw.DNS.Listen != "" || raw.NTP.WriteToSystem ||
		raw.ExternalControllerUnix != "" || raw.ExternalDohServer != "" {
		t.Errorf("host service keys survived: %+v", raw)
	}
	if raw.ExternalController != "127.0.0.1:9090" || raw.Secret != "user-secret" {
		t.Error("the host-written controller address and secret must stay")
	}
}

func TestReadLimitedFileRefusesOversize(t *testing.T) {
	path := filepath.Join(t.TempDir(), "big.yaml")
	if err := os.WriteFile(path, []byte(strings.Repeat("x", 64)), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := readLimitedFile(path, 32); err == nil {
		t.Fatal("readLimitedFile accepted a file past the limit")
	}
	if buf, err := readLimitedFile(path, 64); err != nil || len(buf) != 64 {
		t.Fatalf("readLimitedFile at the limit = %d bytes, %v", len(buf), err)
	}
}

func TestValidateRuleSetURLRefusesPrivateAndPlainHTTP(t *testing.T) {
	for _, rawURL := range []string{
		"http://example.com/rules.yaml",
		"https://127.0.0.1/rules.yaml",
		"https://192.168.1.1/rules.yaml",
		"https://169.254.169.254/latest/meta-data",
		"https://[::1]/rules.yaml",
		"file:///etc/passwd",
	} {
		if err := validateRuleSetURL(rawURL); err == nil {
			t.Errorf("validateRuleSetURL(%q) accepted", rawURL)
		}
	}
	if err := validateRuleSetURL("https://8.8.8.8/rules.yaml"); err != nil {
		t.Errorf("validateRuleSetURL(public) = %v", err)
	}
}

func TestCheckGroupFiltersChecksWeaklyTypedNames(t *testing.T) {
	raw := config.DefaultRawConfig()
	raw.ProxyGroup = []map[string]any{
		{"name": 123, "type": "select", "filter": "[invalid"},
	}
	if err := checkGroupFilters(raw); err == nil {
		t.Fatal("checkGroupFilters skipped a numeric group name with an invalid filter")
	}
}

func TestWriteDocumentFileIsOwnerOnly(t *testing.T) {
	var document yaml.Node
	if err := yaml.Unmarshal([]byte("secret: hunter2\n"), &document); err != nil {
		t.Fatal(err)
	}
	path, err := writeDocumentFile(t.TempDir(), "*.yaml", &document)
	if err != nil {
		t.Fatal(err)
	}
	info, err := os.Stat(path)
	if err != nil {
		t.Fatal(err)
	}
	if info.Mode().Perm() != 0o600 {
		t.Errorf("mode = %o, want 600 for a config carrying credentials", info.Mode().Perm())
	}
}
