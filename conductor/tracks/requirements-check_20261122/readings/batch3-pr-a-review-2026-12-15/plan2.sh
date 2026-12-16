T=$1
c() { bash -c "source ./cases.sh \"\$0\" true; reset; $1" "$T"; }
c 'vexdoc CVE-2022-28346 vex-env.json; scan "V TRIVY_VEX=vex-env.json, vex dir empty" TRIVY_VEX=vex-env.json --'
c 'vexdoc CVE-2022-28346 vex-env.json; vexdoc CVE-2021-31542 vexp/a.json; scan "V2 TRIVY_VEX=vex-env.json, vex dir has a doc for OTHER" TRIVY_VEX=vex-env.json --'
c 'scan "S TRIVY_IGNORE_STATUS=fixed" TRIVY_IGNORE_STATUS=fixed --'
c 'scan "S2 TRIVY_IGNORE_UNFIXED=true" TRIVY_IGNORE_UNFIXED=true --'
c 'scan "SC TRIVY_SCANNERS=secret" TRIVY_SCANNERS=secret --'
c 'scan "SF TRIVY_SKIP_FILES=<pkg path>" TRIVY_SKIP_FILES=/usr/lib/python3/site-packages/Django-3.2.0.dist-info/METADATA --'
c 'scan "SD TRIVY_SKIP_DIRS=/usr/lib/python3" TRIVY_SKIP_DIRS=/usr/lib/python3 --'
c 'scan "SEV TRIVY_SEVERITY=LOW (control: flag passed)" TRIVY_SEVERITY=LOW --'
c 'exc CVE-2022-28346; scan "XS exceptions file + TRIVY_SHOW_SUPPRESSED=false (control)" TRIVY_SHOW_SUPPRESSED=false --'
