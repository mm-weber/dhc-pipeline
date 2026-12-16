package install

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// contains reports whether args includes x.
func contains(args []string, x string) bool {
	for _, a := range args {
		if a == x {
			return true
		}
	}
	return false
}

// containsPair reports whether a appears immediately followed by b in args
// (e.g. a flag and its value: "--version" then "10.5.15").
func containsPair(args []string, a, b string) bool {
	for i := 0; i+1 < len(args); i++ {
		if args[i] == a && args[i+1] == b {
			return true
		}
	}
	return false
}

// TestParsePin exercises the adapted chart.yaml upstream pin parser (Req 4.1):
// a complete upstream block yields the pin, an absent/empty one is an error.
func TestParsePin(t *testing.T) {
	t.Run("valid upstream block", func(t *testing.T) {
		data := []byte("upstream:\n  name: grafana\n  repository: https://grafana.github.io/helm-charts\n  version: 10.5.15\n  sha256: " + grafanaSHA + "\n")
		got, err := ParsePin(data)
		if err != nil {
			t.Fatalf("ParsePin returned error: %v", err)
		}
		want := Pin{Name: "grafana", Repository: "https://grafana.github.io/helm-charts", Version: "10.5.15", Sha256: grafanaSHA}
		if got != want {
			t.Errorf("ParsePin = %+v, want %+v", got, want)
		}
	})

	t.Run("missing upstream block is an error", func(t *testing.T) {
		if _, err := ParsePin([]byte("other: x\n")); err == nil {
			t.Error("ParsePin(no upstream) returned nil error, want error")
		}
	})
}

// TestParseDeclaration reads the deploys list and the probe name a chart.yaml
// declares (tasks 14.2, 14.3): both present, a probe absent (empty, not an
// error), a deploys list absent (an error, every chart names its definitions),
// and an upstream pin beside them changing nothing.
func TestParseDeclaration(t *testing.T) {
	t.Run("deploys and probe", func(t *testing.T) {
		data := []byte("upstream:\n  name: valkey\n  repository: https://x\n  version: 0.12.0\ndeploys:\n  - valkey-compat\n  - valkey\nprobe: set-get\n")
		got, err := ParseDeclaration(data)
		if err != nil {
			t.Fatalf("ParseDeclaration returned error: %v", err)
		}
		if got.Probe != "set-get" || len(got.Deploys) != 2 || got.Deploys[0] != "valkey-compat" || got.Deploys[1] != "valkey" {
			t.Errorf("ParseDeclaration = %+v, want deploys [valkey-compat valkey] and probe set-get", got)
		}
	})

	t.Run("no probe is the empty string, not an error", func(t *testing.T) {
		got, err := ParseDeclaration([]byte("deploys: [app]\n"))
		if err != nil {
			t.Fatalf("ParseDeclaration returned error: %v", err)
		}
		if got.Probe != "" || len(got.Deploys) != 1 {
			t.Errorf("ParseDeclaration = %+v, want deploys [app] and no probe", got)
		}
	})

	t.Run("no deploys list is an error", func(t *testing.T) {
		if _, err := ParseDeclaration([]byte("probe: http-200\n")); err == nil {
			t.Error("ParseDeclaration(no deploys) returned nil error, want error")
		}
	})
}

// TestArgs exercises the helm argv builder (Req 5.6): owned charts install from
// a local directory, adapted charts from --repo/--version with a hardened values
// overlay, upgrades take a version override, only install creates the namespace,
// and extra flags are appended.
func TestArgs(t *testing.T) {
	t.Run("owned install uses the chart directory", func(t *testing.T) {
		args := Args(Spec{
			Verb:       "install",
			Release:    "hardened-app",
			Namespace:  "hardened-app",
			Kubeconfig: "/kc",
			Owned:      true,
			ChartPath:  "/repo/chart/hardened-app",
		})
		if len(args) < 3 || args[0] != "install" || args[1] != "hardened-app" || args[2] != "/repo/chart/hardened-app" {
			t.Fatalf("prefix = %v, want [install hardened-app /repo/chart/hardened-app ...]", args)
		}
		if !containsPair(args, "--namespace", "hardened-app") {
			t.Errorf("missing pair --namespace hardened-app in %v", args)
		}
		if !containsPair(args, "--kubeconfig", "/kc") {
			t.Errorf("missing pair --kubeconfig /kc in %v", args)
		}
		if !contains(args, "--create-namespace") {
			t.Errorf("missing --create-namespace in %v", args)
		}
		if contains(args, "--repo") {
			t.Errorf("owned install must not contain --repo: %v", args)
		}
		if contains(args, "--version") {
			t.Errorf("owned install must not contain --version: %v", args)
		}
	})

	t.Run("adapted install uses upstream repo/version and values overlay", func(t *testing.T) {
		args := Args(Spec{
			Verb:       "install",
			Release:    "grafana",
			Namespace:  "grafana",
			Kubeconfig: "/kc",
			Owned:      false,
			Pin:        Pin{Name: "grafana", Repository: "https://grafana.github.io/helm-charts", Version: "10.5.15"},
			ValuesFile: "/repo/chart/grafana/config/values-hardened.yaml",
		})
		if len(args) < 3 || args[0] != "install" || args[1] != "grafana" || args[2] != "grafana" {
			t.Fatalf("prefix = %v, want [install grafana grafana ...] (verb, release, upstream chart name)", args)
		}
		if !containsPair(args, "--repo", "https://grafana.github.io/helm-charts") {
			t.Errorf("missing pair --repo https://grafana.github.io/helm-charts in %v", args)
		}
		if !containsPair(args, "--version", "10.5.15") {
			t.Errorf("missing pair --version 10.5.15 in %v", args)
		}
		if !containsPair(args, "-f", "/repo/chart/grafana/config/values-hardened.yaml") {
			t.Errorf("missing pair -f <values overlay> in %v", args)
		}
		if !contains(args, "--create-namespace") {
			t.Errorf("missing --create-namespace in %v", args)
		}
	})

	t.Run("adapted upgrade honors the version override", func(t *testing.T) {
		args := Args(Spec{
			Verb:       "upgrade",
			Release:    "grafana",
			Namespace:  "grafana",
			Kubeconfig: "/kc",
			Owned:      false,
			Pin:        Pin{Name: "grafana", Repository: "https://grafana.github.io/helm-charts", Version: "10.5.15"},
			ValuesFile: "/repo/chart/grafana/config/values-hardened.yaml",
			Version:    "10.4.0",
		})
		if len(args) < 2 || args[0] != "upgrade" || args[1] != "grafana" {
			t.Fatalf("prefix = %v, want [upgrade grafana ...]", args)
		}
		if !containsPair(args, "--version", "10.4.0") {
			t.Errorf("missing pair --version 10.4.0 (override) in %v", args)
		}
		if contains(args, "10.5.15") {
			t.Errorf("override must win: pinned version 10.5.15 must not appear in %v", args)
		}
		if contains(args, "--create-namespace") {
			t.Errorf("upgrade must not create the namespace: %v", args)
		}
	})

	t.Run("owned install with a values override passes -f", func(t *testing.T) {
		// The image-bump upgrade path (Req 5.6) installs the base state by
		// overlaying the base branch's values snapshot on the owned chart's
		// baked-in values.
		args := Args(Spec{
			Verb:       "install",
			Release:    "hardened-app",
			Namespace:  "hardened-app",
			Kubeconfig: "/kc",
			Owned:      true,
			ChartPath:  "/repo/chart/hardened-app",
			ValuesFile: "/tmp/values-from.yaml",
		})
		if !containsPair(args, "-f", "/tmp/values-from.yaml") {
			t.Errorf("missing pair -f /tmp/values-from.yaml in %v", args)
		}
	})

	t.Run("owned install without a values override passes no -f", func(t *testing.T) {
		args := Args(Spec{
			Verb:       "install",
			Release:    "hardened-app",
			Namespace:  "hardened-app",
			Kubeconfig: "/kc",
			Owned:      true,
			ChartPath:  "/repo/chart/hardened-app",
		})
		if contains(args, "-f") {
			t.Errorf("owned install with no override must not contain -f: %v", args)
		}
	})

	t.Run("extra flags are appended", func(t *testing.T) {
		args := Args(Spec{
			Verb:       "install",
			Release:    "cert-manager",
			Namespace:  "cert-manager",
			Kubeconfig: "/kc",
			Owned:      false,
			Pin:        Pin{Name: "cert-manager", Repository: "https://charts.jetstack.io", Version: "1.16.2"},
			ValuesFile: "/repo/chart/cert-manager/config/values-hardened.yaml",
			Extra:      []string{"--set", "crds.enabled=true"},
		})
		if !containsPair(args, "--set", "crds.enabled=true") {
			t.Errorf("missing appended pair --set crds.enabled=true in %v", args)
		}
	})
}

// grafanaArchive stands in for the bytes of grafana-10.5.15.tgz as published
// when the pin was recorded; grafanaSHA is its sha256, the value chart.yaml's
// upstream.sha256 carries (F15, Req 4.1; cluster 3.10).
var grafanaArchive = []byte("grafana-10.5.15 chart archive, as pinned")
var grafanaSHA = sha256Hex(grafanaArchive)

func sha256Hex(b []byte) string {
	s := sha256.Sum256(b)
	return hex.EncodeToString(s[:])
}

// fakeHelm records every helm call Deploy makes and answers `helm pull` by
// writing archive into the --destination directory under helm's own file
// name (<chart>-<version>.tgz), or failing with pullErr. A non-nil names
// writes archive under each of those names instead (none for an empty list),
// the way a chart whose archive name differs from <chart>-<version> pulls.
// No network, no helm.
type fakeHelm struct {
	calls   [][]string
	archive []byte
	pullErr error
	names   []string
}

func (f *fakeHelm) run(_ context.Context, name string, args ...string) ([]byte, error) {
	f.calls = append(f.calls, append([]string{name}, args...))
	if name != "helm" || len(args) == 0 || args[0] != "pull" {
		return nil, nil
	}
	if f.pullErr != nil {
		return []byte("Error: failed to fetch chart"), f.pullErr
	}
	var dest, version string
	for i := 0; i+1 < len(args); i++ {
		switch args[i] {
		case "--destination":
			dest = args[i+1]
		case "--version":
			version = args[i+1]
		}
	}
	if dest == "" {
		return nil, errors.New("fake helm: pull without --destination")
	}
	if f.names != nil {
		for _, n := range f.names {
			if err := os.WriteFile(filepath.Join(dest, n), f.archive, 0o644); err != nil {
				return nil, err
			}
		}
		return nil, nil
	}
	return nil, os.WriteFile(filepath.Join(dest, args[1]+"-"+version+".tgz"), f.archive, 0o644)
}

// call returns the first recorded helm call whose verb is verb, or nil.
func (f *fakeHelm) call(verb string) []string {
	for _, c := range f.calls {
		if len(c) > 1 && c[0] == "helm" && c[1] == verb {
			return c
		}
	}
	return nil
}

func grafanaSpec() Spec {
	return Spec{
		Verb:       "install",
		Release:    "grafana",
		Namespace:  "grafana",
		Kubeconfig: "/kc",
		Pin: Pin{
			Name:       "grafana",
			Repository: "https://grafana.github.io/helm-charts",
			Version:    "10.5.15",
			Sha256:     grafanaSHA,
		},
		ValuesFile: "/repo/chart/grafana/config/values-hardened.yaml",
	}
}

// TestDeployAdaptedChecksArchive exercises the adapted-chart deploy (F15,
// Req 4.1; cluster 3.10): the archive is pulled at the exact pinned version,
// its sha256 is checked against upstream.sha256, and helm installs the checked
// local .tgz, never --repo/--version. A digest mismatch, a missing sha256 or a
// failed pull fails naming the chart before helm install runs.
func TestDeployAdaptedChecksArchive(t *testing.T) {
	t.Run("pulls the pinned version and installs the checked local archive", func(t *testing.T) {
		f := &fakeHelm{archive: grafanaArchive}
		if err := Deploy(context.Background(), grafanaSpec(), t.TempDir(), f.run); err != nil {
			t.Fatalf("Deploy returned error: %v", err)
		}
		pull := f.call("pull")
		if pull == nil {
			t.Fatalf("no helm pull among calls %v", f.calls)
		}
		if pull[2] != "grafana" || !containsPair(pull, "--repo", "https://grafana.github.io/helm-charts") || !containsPair(pull, "--version", "10.5.15") {
			t.Errorf("pull = %v, want helm pull grafana --repo https://grafana.github.io/helm-charts --version 10.5.15 ...", pull)
		}
		inst := f.call("install")
		if inst == nil {
			t.Fatalf("no helm install among calls %v", f.calls)
		}
		if len(inst) < 4 || inst[2] != "grafana" || !strings.HasSuffix(inst[3], "grafana-10.5.15.tgz") || !filepath.IsAbs(inst[3]) {
			t.Errorf("install = %v, want helm install grafana <abs path>/grafana-10.5.15.tgz ...", inst)
		}
		if contains(inst, "--repo") || contains(inst, "--version") {
			t.Errorf("install must use the checked local archive, not the repository: %v", inst)
		}
		if !containsPair(inst, "-f", "/repo/chart/grafana/config/values-hardened.yaml") || !containsPair(inst, "--namespace", "grafana") || !containsPair(inst, "--kubeconfig", "/kc") {
			t.Errorf("install lost the values overlay, namespace or kubeconfig: %v", inst)
		}
	})

	t.Run("a republished archive fails naming both digests", func(t *testing.T) {
		other := []byte("grafana-10.5.15 chart archive, republished with other bytes")
		f := &fakeHelm{archive: other}
		err := Deploy(context.Background(), grafanaSpec(), t.TempDir(), f.run)
		if err == nil {
			t.Fatal("Deploy returned nil error for a sha256 mismatch")
		}
		for _, want := range []string{"grafana", "10.5.15", grafanaSHA, sha256Hex(other)} {
			if !strings.Contains(err.Error(), want) {
				t.Errorf("error %q does not name %q", err, want)
			}
		}
		if f.call("install") != nil {
			t.Errorf("helm install ran after a mismatch: %v", f.calls)
		}
	})

	t.Run("a missing sha256 fails before anything runs", func(t *testing.T) {
		spec := grafanaSpec()
		spec.Pin.Sha256 = ""
		f := &fakeHelm{archive: grafanaArchive}
		err := Deploy(context.Background(), spec, t.TempDir(), f.run)
		if err == nil {
			t.Fatal("Deploy returned nil error for a pin without sha256")
		}
		if !strings.Contains(err.Error(), "grafana") || !strings.Contains(err.Error(), "sha256") {
			t.Errorf("error %q does not name the chart and sha256", err)
		}
		if len(f.calls) != 0 {
			t.Errorf("helm ran without a sha256: %v", f.calls)
		}
	})

	t.Run("a failed pull fails before helm install", func(t *testing.T) {
		f := &fakeHelm{archive: grafanaArchive, pullErr: errors.New("exit status 1")}
		err := Deploy(context.Background(), grafanaSpec(), t.TempDir(), f.run)
		if err == nil {
			t.Fatal("Deploy returned nil error for a failed pull")
		}
		if !strings.Contains(err.Error(), "grafana") || !strings.Contains(err.Error(), "pull") {
			t.Errorf("error %q does not name the chart and the pull", err)
		}
		if f.call("install") != nil {
			t.Errorf("helm install ran after a failed pull: %v", f.calls)
		}
	})
}

// TestDeployAdaptedUpgradeAndArchiveName exercises the rest of the adapted
// deploy (F15, Req 4.1, Req 5.6; cluster 3.10): an upgrade to the pinned
// version is checked like an install; the upgrade base (a Version other than
// the pin) has no digest in this pin and installs from --repo/--version,
// unchecked; and the archive is the single .tgz helm pull wrote into the fresh
// destination, whatever its name, so zero or two of them fail naming the chart
// before helm installs anything.
func TestDeployAdaptedUpgradeAndArchiveName(t *testing.T) {
	t.Run("an upgrade pulls, checks and upgrades from the local archive", func(t *testing.T) {
		spec := grafanaSpec()
		spec.Verb = "upgrade"
		f := &fakeHelm{archive: grafanaArchive}
		if err := Deploy(context.Background(), spec, t.TempDir(), f.run); err != nil {
			t.Fatalf("Deploy returned error: %v", err)
		}
		pull := f.call("pull")
		if pull == nil || !containsPair(pull, "--version", "10.5.15") {
			t.Fatalf("no helm pull of grafana 10.5.15 among calls %v", f.calls)
		}
		up := f.call("upgrade")
		if up == nil {
			t.Fatalf("no helm upgrade among calls %v", f.calls)
		}
		if len(up) < 4 || up[2] != "grafana" || !strings.HasSuffix(up[3], "grafana-10.5.15.tgz") || !filepath.IsAbs(up[3]) {
			t.Errorf("upgrade = %v, want helm upgrade grafana <abs path>/grafana-10.5.15.tgz ...", up)
		}
		if contains(up, "--repo") || contains(up, "--version") {
			t.Errorf("upgrade must use the checked local archive, not the repository: %v", up)
		}
		if contains(up, "--create-namespace") {
			t.Errorf("upgrade must not create the namespace: %v", up)
		}
		if f.call("install") != nil {
			t.Errorf("an upgrade ran helm install: %v", f.calls)
		}
	})

	t.Run("a version override installs the upgrade base from the repository, unchecked", func(t *testing.T) {
		spec := grafanaSpec()
		spec.Version = "10.5.14"
		f := &fakeHelm{archive: grafanaArchive}
		if err := Deploy(context.Background(), spec, t.TempDir(), f.run); err != nil {
			t.Fatalf("Deploy returned error: %v", err)
		}
		if f.call("pull") != nil {
			t.Errorf("the upgrade base has no digest to check, yet helm pull ran: %v", f.calls)
		}
		inst := f.call("install")
		if inst == nil {
			t.Fatalf("no helm install among calls %v", f.calls)
		}
		if len(inst) < 3 || inst[2] != "grafana" || !containsPair(inst, "--repo", "https://grafana.github.io/helm-charts") || !containsPair(inst, "--version", "10.5.14") {
			t.Errorf("install = %v, want helm install grafana grafana --repo https://grafana.github.io/helm-charts --version 10.5.14 ...", inst)
		}
		if contains(inst, "10.5.15") {
			t.Errorf("the override must win: pinned version 10.5.15 must not appear in %v", inst)
		}
	})

	t.Run("a pull that writes chart.tgz installs that archive", func(t *testing.T) {
		f := &fakeHelm{archive: grafanaArchive, names: []string{"chart.tgz"}}
		if err := Deploy(context.Background(), grafanaSpec(), t.TempDir(), f.run); err != nil {
			t.Fatalf("Deploy returned error: %v", err)
		}
		inst := f.call("install")
		if inst == nil {
			t.Fatalf("no helm install among calls %v", f.calls)
		}
		if len(inst) < 4 || filepath.Base(inst[3]) != "chart.tgz" || !filepath.IsAbs(inst[3]) {
			t.Errorf("install = %v, want helm install grafana <abs path>/chart.tgz ...", inst)
		}
		if contains(inst, "--repo") || contains(inst, "--version") {
			t.Errorf("install must use the checked local archive, not the repository: %v", inst)
		}
	})

	t.Run("a pull that writes no .tgz fails naming the chart before install", func(t *testing.T) {
		f := &fakeHelm{archive: grafanaArchive, names: []string{}}
		err := Deploy(context.Background(), grafanaSpec(), t.TempDir(), f.run)
		if err == nil {
			t.Fatal("Deploy returned nil error for a pull that wrote no archive")
		}
		if !strings.Contains(err.Error(), "grafana") || !strings.Contains(err.Error(), ".tgz") {
			t.Errorf("error %q does not name the chart and the missing .tgz", err)
		}
		if f.call("install") != nil {
			t.Errorf("helm install ran without an archive: %v", f.calls)
		}
	})

	t.Run("a pull that writes two .tgz fails naming the chart and both files before install", func(t *testing.T) {
		f := &fakeHelm{archive: grafanaArchive, names: []string{"grafana-10.5.15.tgz", "chart.tgz"}}
		err := Deploy(context.Background(), grafanaSpec(), t.TempDir(), f.run)
		if err == nil {
			t.Fatal("Deploy returned nil error for a pull that wrote two archives")
		}
		for _, want := range []string{"grafana", "grafana-10.5.15.tgz", "chart.tgz"} {
			if !strings.Contains(err.Error(), want) {
				t.Errorf("error %q does not name %q", err, want)
			}
		}
		if f.call("install") != nil {
			t.Errorf("helm install ran with two archives: %v", f.calls)
		}
	})
}
