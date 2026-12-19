// Package e2e holds the Ginkgo v2 + Gomega integration suite that installs the
// hardened charts on a kind cluster and asserts the hardening claims on live
// workloads rather than rendered YAML alone (Req 5). In CI, the workflow step
// "create kind cluster" in .github/workflows/e2e.yml creates the cluster and sets
// E2E_KUBECONFIG to its kubeconfig file; the suite attaches to that cluster.
// When E2E_KUBECONFIG is not set, as in a local run, sigs.k8s.io/e2e-framework
// creates an ephemeral kind cluster and deletes it after the run. The pure,
// unit-tested provisioning helpers it builds on live in the sibling ../harness
// package.
package e2e
