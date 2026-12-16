package e2e

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"

	"github.com/mm-weber/dhc-pipeline/test/harness"
	"github.com/mm-weber/dhc-pipeline/test/install"
)

// repoRoot resolves the catalogue root from this test file's location
// (test/e2e/ -> ../..), so chart paths work regardless of the test's cwd.
func repoRoot() string {
	_, file, _, _ := runtime.Caller(0)
	return filepath.Join(filepath.Dir(file), "..", "..")
}

// deploySpec turns a componentSpec into an install.Spec for the given helm verb.
// version and valuesFile (non-empty only on the upgrade path) override the
// adapted chart's pinned version and the deployed values, so the suite can
// install the base state then upgrade to the proposed one (Req 5.6): a chart
// bump moves the version, an image bump moves the values snapshot, and one PR
// may move both. Owned and adapted charts deploy the same two ways
// render-chart.sh renders them.
func deploySpec(verb string, s componentSpec, version, valuesFile string) (install.Spec, error) {
	c := s.Component
	spec := install.Spec{
		Verb:       verb,
		Release:    c.Release,
		Namespace:  c.Namespace,
		Kubeconfig: cfg.KubeconfigFile(),
		Owned:      c.Owned,
		Version:    version,
		ValuesFile: valuesFile,
		Extra:      s.ExtraArgs,
	}
	if c.Owned {
		spec.ChartPath = filepath.Join(repoRoot(), c.ChartDir)
		return spec, nil
	}
	b, err := os.ReadFile(filepath.Join(repoRoot(), c.ChartDir, "chart.yaml"))
	if err != nil {
		return install.Spec{}, err
	}
	p, err := install.ParsePin(b)
	if err != nil {
		return install.Spec{}, fmt.Errorf("%s/chart.yaml: %w", c.ChartDir, err)
	}
	spec.Pin = p
	if spec.ValuesFile == "" {
		spec.ValuesFile = filepath.Join(repoRoot(), c.ChartDir, "config", "values-hardened.yaml")
	}
	return spec, nil
}

// helmDeploy runs `helm <verb>` for a component through the unit-tested
// install.Deploy: an adapted chart's archive is pulled into a temporary
// directory and checked against upstream.sha256 before helm installs it (F15).
// Errors carry helm's combined output so a failed deploy is diagnosable from
// the CI log.
func helmDeploy(ctx context.Context, verb string, s componentSpec, version, valuesFile string) error {
	spec, err := deploySpec(verb, s, version, valuesFile)
	if err != nil {
		return err
	}
	dir, err := os.MkdirTemp("", "dhc-chart-")
	if err != nil {
		return err
	}
	defer os.RemoveAll(dir)
	if err := install.Deploy(ctx, spec, dir, run); err != nil {
		return fmt.Errorf("%s: %w", s.Name, err)
	}
	return nil
}

// run is the install.Runner the suite deploys with: the real command, its
// combined output.
func run(ctx context.Context, name string, args ...string) ([]byte, error) {
	return exec.CommandContext(ctx, name, args...).CombinedOutput()
}

// helmInstall installs a component's chart at its pinned version and values.
func helmInstall(ctx context.Context, s componentSpec) error {
	return helmDeploy(ctx, "install", s, "", "")
}

// component looks a registry entry up or dies at suite build — the registry is
// static, so an unknown name is a programming error, not a runtime condition.
func component(name string) harness.Component {
	c, err := harness.Lookup(name)
	if err != nil {
		panic(err)
	}
	return c
}
