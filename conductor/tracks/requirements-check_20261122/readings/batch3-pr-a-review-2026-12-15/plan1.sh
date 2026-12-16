C=./cases.sh
T=$1
r() { ./cases.sh "$T" "$@"; }
# each case: reset, set up, scan (one process per case so reset is clean)
bash -c 'source ./cases.sh "$0" true; reset; scan "A baseline, no exceptions file" --' "$T"
bash -c 'source ./cases.sh "$0" true; reset; exc CVE-2022-28346; scan "X exceptions file covers CVE (regression check)" --' "$T"
bash -c 'source ./cases.sh "$0" true; reset; exc CVE-2022-28346; scan "X2 same, --remote --platform linux/amd64" -- --remote --platform linux/amd64' "$T"
bash -c 'source ./cases.sh "$0" true; reset; printf "%s\n" CVE-2022-28346 > hack/ign; printf "ignorefile: hack/ign\n" > trivy.yaml; scan "B trivy.yaml ignorefile:, no exceptions" --' "$T"
bash -c 'source ./cases.sh "$0" true; reset; exc CVE-2021-31542; printf "%s\n" CVE-2022-28346 > hack/ign; printf "ignorefile: hack/ign\n" > trivy.yaml; scan "B2 trivy.yaml ignorefile:, exceptions for OTHER" --' "$T"
bash -c 'source ./cases.sh "$0" true; reset; printf "%s\n" CVE-2022-28346 > .trivyignore; scan "F .trivyignore, no exceptions" --' "$T"
bash -c 'source ./cases.sh "$0" true; reset; exc CVE-2021-31542; printf "%s\n" CVE-2022-28346 > .trivyignore; scan "F2 .trivyignore, exceptions for OTHER" --' "$T"
bash -c 'source ./cases.sh "$0" true; reset; printf "vulnerabilities:\n  - id: CVE-2022-28346\n" > .trivyignore.yaml; scan "F3 .trivyignore.yaml, no exceptions" --' "$T"
bash -c 'source ./cases.sh "$0" true; reset; printf "%s\n" CVE-2022-28346 > hack/ign; printf "ignorefile: hack/ign\n" > other.yaml; scan "D TRIVY_CONFIG=other.yaml" TRIVY_CONFIG=other.yaml --' "$T"
bash -c 'source ./cases.sh "$0" true; reset; printf "%s\n" CVE-2022-28346 > hack/ign; scan "E TRIVY_IGNOREFILE=hack/ign, no exceptions" TRIVY_IGNOREFILE=hack/ign --' "$T"
bash -c 'source ./cases.sh "$0" true; reset; exc CVE-2021-31542; printf "%s\n" CVE-2022-28346 > hack/ign; scan "E2 TRIVY_IGNOREFILE=hack/ign, exceptions for OTHER" TRIVY_IGNOREFILE=hack/ign --' "$T"
bash -c 'source ./cases.sh "$0" true; reset; printf "package trivy\n\nimport rego.v1\n\ndefault ignore := false\n\nignore if {\n\tinput.VulnerabilityID == \"CVE-2022-28346\"\n}\n" > policy.rego; scan "G TRIVY_IGNORE_POLICY=policy.rego, no exceptions" TRIVY_IGNORE_POLICY=policy.rego --' "$T"
bash -c 'source ./cases.sh "$0" true; reset; exc CVE-2021-31542; printf "package trivy\n\nimport rego.v1\n\ndefault ignore := false\n\nignore if {\n\tinput.VulnerabilityID == \"CVE-2022-28346\"\n}\n" > policy.rego; scan "G2 TRIVY_IGNORE_POLICY=policy.rego, exceptions for OTHER" TRIVY_IGNORE_POLICY=policy.rego --' "$T"
