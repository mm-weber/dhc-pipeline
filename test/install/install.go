// Package install builds the helm invocations the kind e2e suite runs to deploy
// a component's chart — an owned chart from its local directory, or an adapted
// chart from its pinned upstream — and the upgrade to a proposed version
// (Req 5.6). Deploy pulls an adapted chart's archive, checks its sha256
// against the pin and installs the checked local file (F15, Req 4.1). No
// cluster and no exec of its own: helm runs through an injected Runner, so the
// package is unit-tested in isolation.
package install

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"os"
	"path/filepath"

	"sigs.k8s.io/yaml"
)

// Pin is an adapted chart's pinned upstream (the chart.yaml `upstream:` block, Req 4.1).
type Pin struct {
	Name       string `json:"name"`
	Repository string `json:"repository"`
	Version    string `json:"version"`
	Sha256     string `json:"sha256"` // sha256 of the chart archive, the single .tgz helm pull writes (F15)
}

// Spec describes one `helm install|upgrade` invocation.
type Spec struct {
	Verb       string // "install" or "upgrade"
	Release    string
	Namespace  string
	Kubeconfig string
	Owned      bool
	ChartPath  string   // owned: local chart directory
	Pin        Pin      // adapted: upstream coordinates
	ValuesFile string   // adapted: hardened values overlay; owned: optional -f overlay (the upgrade-from values snapshot, Req 5.6)
	Version    string   // adapted: overrides Pin.Version when non-empty (the upgrade-from version)
	Extra      []string // extra flags, e.g. []string{"--set", "crds.enabled=true"}
}

// ParsePin extracts the upstream pin from an adapted chart's chart.yaml bytes.
func ParsePin(data []byte) (Pin, error) {
	var doc struct {
		Upstream Pin `json:"upstream"`
	}
	if err := yaml.Unmarshal(data, &doc); err != nil {
		return Pin{}, err
	}
	p := doc.Upstream
	if p.Name == "" || p.Repository == "" || p.Version == "" {
		return Pin{}, fmt.Errorf("incomplete upstream pin: %+v", p)
	}
	return p, nil
}

// Declaration is the part of chart/<c>/chart.yaml the e2e suite reads besides
// the upstream pin (tasks 14.2, 14.3): the definition directories the chart
// deploys (Req 1.14, 5.2) and the functional probe registration the suite
// runs once the chart's pods are Ready (Req 5.5, 5.8). Both charts shapes
// carry it; the owned chart's chart.yaml holds nothing else.
type Declaration struct {
	Deploys []string `json:"deploys"`
	Probe   string   `json:"probe"`
}

// ParseDeclaration reads a chart.yaml's deploys list and probe name. A chart
// deploying nothing is an error (every chart directory names its definitions,
// scripts/lint-active-set.sh); an absent probe is not, it is the empty string,
// because whether a definition may go without one is the active set's
// question (scripts/lint-probes.sh), not this reader's.
func ParseDeclaration(data []byte) (Declaration, error) {
	var d Declaration
	if err := yaml.Unmarshal(data, &d); err != nil {
		return Declaration{}, err
	}
	if len(d.Deploys) == 0 {
		return Declaration{}, fmt.Errorf("chart declares no deploys list")
	}
	return d, nil
}

// Args builds the argv for `helm <Verb> ...`.
func Args(spec Spec) []string {
	args := []string{spec.Verb, spec.Release}
	if spec.Owned {
		args = append(args, spec.ChartPath)
		// Set only on the image-bump upgrade path (Req 5.6): the base branch's
		// values snapshot overlays the chart's baked-in values.
		if spec.ValuesFile != "" {
			args = append(args, "-f", spec.ValuesFile)
		}
	} else {
		version := spec.Version
		if version == "" {
			version = spec.Pin.Version
		}
		args = append(args,
			spec.Pin.Name,
			"--repo", spec.Pin.Repository,
			"--version", version,
			"-f", spec.ValuesFile,
		)
	}
	args = append(args, "--namespace", spec.Namespace, "--kubeconfig", spec.Kubeconfig)
	if spec.Verb == "install" {
		args = append(args, "--create-namespace")
	}
	args = append(args, spec.Extra...)
	return args
}

// Runner runs one command and returns its combined output; Deploy calls it
// with "helm" (exec.CommandContext(...).CombinedOutput() in the e2e suite, a
// fake in the unit tests).
type Runner func(ctx context.Context, name string, args ...string) ([]byte, error)

// Deploy runs the helm invocation spec describes. An owned chart runs Args as
// is. An adapted chart needs upstream.sha256: Deploy pulls the pinned version
// into dir, a fresh directory, takes the single .tgz the pull wrote there
// whatever its name, checks its sha256 and installs or upgrades from that
// checked local archive, never from --repo/--version (F15, Req 4.1). A missing
// sha256, a failed pull, zero or several .tgz files or a digest mismatch fails
// naming the chart before helm install or upgrade runs.
//
// A Version override other than the pinned one (the base state of a chart-bump
// upgrade, Req 5.6) has no digest in this pin: the base branch's chart.yaml
// holds it. That one invocation runs Args as before, from --repo/--version;
// the proposed state, the one the PR ships, is always the checked archive.
func Deploy(ctx context.Context, spec Spec, dir string, run Runner) error {
	if spec.Owned || (spec.Version != "" && spec.Version != spec.Pin.Version) {
		return runHelm(ctx, run, spec.Pin.Name, Args(spec)...)
	}
	p := spec.Pin
	if p.Sha256 == "" {
		return fmt.Errorf("%s %s: chart.yaml has no upstream.sha256", p.Name, p.Version)
	}
	dir, err := filepath.Abs(dir)
	if err != nil {
		return err
	}
	if out, err := run(ctx, "helm", "pull", p.Name, "--repo", p.Repository, "--version", p.Version, "--destination", dir); err != nil {
		return fmt.Errorf("%s %s: helm pull failed: %w\n%s", p.Name, p.Version, err, out)
	}
	tgzs, err := filepath.Glob(filepath.Join(dir, "*.tgz"))
	if err != nil {
		return err
	}
	if len(tgzs) != 1 {
		return fmt.Errorf("%s %s: helm pull wrote %d .tgz files into %s, want exactly one: %v", p.Name, p.Version, len(tgzs), dir, tgzs)
	}
	tgz := tgzs[0]
	b, err := os.ReadFile(tgz)
	if err != nil {
		return fmt.Errorf("%s %s: reading the pulled archive: %w", p.Name, p.Version, err)
	}
	sum := sha256.Sum256(b)
	if got := hex.EncodeToString(sum[:]); got != p.Sha256 {
		return fmt.Errorf("%s %s: sha256 mismatch, expected %s, got %s", p.Name, p.Version, p.Sha256, got)
	}
	// The checked archive installs as a local chart, the way an owned chart's
	// directory does; ValuesFile is the hardened overlay.
	local := spec
	local.Owned = true
	local.ChartPath = tgz
	return runHelm(ctx, run, p.Name, Args(local)...)
}

// runHelm runs helm with args and wraps a failure with helm's output, so a
// failed deploy is diagnosable from the CI log.
func runHelm(ctx context.Context, run Runner, chart string, args ...string) error {
	if out, err := run(ctx, "helm", args...); err != nil {
		return fmt.Errorf("helm %s %s: %w\n%s", args[0], chart, err, out)
	}
	return nil
}
