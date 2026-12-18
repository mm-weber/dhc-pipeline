set -euo pipefail
cat "$1" \
  | jq -r '.payload | @base64d' \
  | jq -es 'any(.[]; .predicate.runDetails.builder.id == "https://github.com/mm-weber/dhc-pipeline/.github/workflows/build.yml@refs/heads/main" and .predicate.buildDefinition.buildType == "https://actions.github.io/buildtypes/workflow/v1" and .predicate.buildDefinition.externalParameters.workflow.repository == "https://github.com/mm-weber/dhc-pipeline" and .predicate.buildDefinition.externalParameters.workflow.path == ".github/workflows/build.yml" and .predicate.buildDefinition.externalParameters.workflow.ref == "refs/heads/main\u0085")'   # SLSA provenance: signed by the release workflow, and built from this repository, workflow file and ref
