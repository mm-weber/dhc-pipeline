// Package e2e holds the Ginkgo v2 + Gomega integration suite that installs the
// hardened charts on a kind cluster and asserts the hardening claims on live
// workloads rather than rendered YAML alone (Req 5). TestMain creates or attaches
// to a cluster only when DHC_E2E=1. In CI, the workflow step "create kind cluster"
// in .github/workflows/e2e.yml creates the cluster and sets E2E_KUBECONFIG to its
// kubeconfig file, and the step "run e2e suite" sets DHC_E2E=1; the suite attaches
// to that cluster. With DHC_E2E=1 and E2E_KUBECONFIG not set, as in a local run,
// sigs.k8s.io/e2e-framework creates an ephemeral kind cluster and deletes it after
// the run. Without DHC_E2E=1, as in a plain go test ./..., no cluster is created
// and the specs that need one skip. The pure, unit-tested provisioning helpers it
// builds on live in the sibling ../harness package.
package e2e
