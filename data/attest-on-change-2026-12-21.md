# FR-1 measurement: how often a scan report changes, 2026-12-05 to 2026-12-20

Track `attest-on-change_20261218`, FR-1. Measured on 2026-12-21, read only; nothing attested.
The readings are beside this note in `data/attest-on-change-2026-12-21/`.

## Source and method

Every rescan writes the whole status to issue #479, and GitHub keeps each version in the issue's
edit history (GraphQL `userContentEdits`, field `diff`): 23 statuses, 16 of them of scheduled
rescans. `measure.py` compares each scheduled status with the one before, per repository. A
finding is present on a day when its clock does not say fixed; the state compared is the set of
finding id, package and severity. A repository whose supported digest changed between the two is
counted apart: its new digest had its report signed at release.

## Result

| Comparison, repository against the scheduled rescan before | Count |
| --- | --- |
| Same supported digest, same findings | 52 of 61 (85%) |
| Same supported digest, findings changed | 9 of 61 (15%) |
| Same findings, decision changed | 0 |
| Supported digest changed | 29, not in the 61 |

The nine changes fall on three rescans: 2026-12-12 (3), 2026-12-16 (5) and 2026-12-17 (1), each a new
vulnerability reaching the images. No finding left an unchanged digest.

**Time.** Over the 16 scheduled rescans the attest step took 10.6 minutes on average of a
29.2 minute job, 36% (`step-times.tsv`). It also reads and re-attests OpenVEX, so not all
of it is scan reports. Reading one attested report back through verification took 2.6 s on
average over 12 live manifests from the devcontainer (`verify.txt`); comparing needs one such read
per manifest. The records of Grafana's two manifests in the drill of 2026-12-18 were made 5 s
apart, one conversion and signing. So the change saves some minutes, and mainly
saves writes to the transparency log, the calls that failed on 2026-12-11.

## What this does not measure

- **Older tag-referenced digests.** The status holds supported digests only. Older digests are
  re-attested daily too; their content is as fixed, but their rate is not measured here.
- **Per platform manifest.** The status joins a digest's platforms, so a repository counted as
  changed may have changed on one platform only.
- **A new database version alone.** The scans of different days use different databases, so a rule
  counting that as a change would sign nearly every report every day, as today.
- **Fewer than daily pairs.** No scheduled status exists for 2026-12-14.
