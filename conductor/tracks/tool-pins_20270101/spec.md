# Track specification: The tools that decide a verdict, pinned

## Overview

**Track ID:** tool-pins_20270101
**Type:** chore
**Priority:** medium (no clock; no wrong result is known)
**Created:** 2027-01-01
**Author:** the owner, drafted by the agent
**Spec source:** the owner's request of 2027-01-01 to look at every tool that is neither pinned nor updated, Python and the operating system's image among them; the owner's yes of the same day to the steps recommended; `.specs/dhc-catalogue-mvp/tasks.md` task group 37

### Description

**The question.** Should Python be pinned with a checksum and updated by Renovate, what else is not pinned, and should the jobs run on an Alpine image of our own?

**The answer.** Pin what decides a verdict: the Python packages first, then `jq` and `yq`, then Python. Name the Ubuntu version. Build no image of our own.

**Today, read on main 2d06e03c.**

| What | Where it comes from | What it decides |
| --- | --- | --- |
| PyYAML in the release job | GitHub's machine; `build.yml` has no `pip install` | Reads the release switches, and the statements that become the signed OpenVEX document |
| PyYAML in the rescan | GitHub's machine until the step "accepted-risk expiries", then the pinned one | The reports signed again, the authenticity checks |
| `jq` | GitHub's machine | The count of uncovered findings at the gate; which platform manifests are signed |
| `yq` | GitHub's machine | The image's name, its platforms and its tags |
| Python | GitHub's machine: 3.14.4 on Ubuntu 26.04, 3.12.3 on 24.04 | Runs the scripts above |
| Ubuntu | `ubuntu-latest` in 17 of 21 jobs | All of the above |

**One example.** A pull request that changes `catalogue-policy.yaml` is checked with PyYAML 6.0.4, held to its checksum. The release that follows reads the same file with the copy on GitHub's machine, and no record says which version that was.

**What is already in order.** Eleven command-line tools, four Python packages, every Action, BuildKit, the emulator image and the Renovate bot are pinned, and Renovate proposes their updates.

### The design, as drafted

1. **One script, `scripts/setup-tools.sh`, installs the tools,** called in the first step after the checkout of every job that runs this repository's scripts on an Intel machine: 14 jobs today. A check in validation fails a job that lacks it (Req 7.43, 7.44).
2. **Ready-made packages only.** `pip` gets `--only-binary :all:`. Today, where no listed package fits the Python version, it builds PyYAML from source and fetches the build tools without a checksum.
3. **`jq` and `yq`** join `scripts/install-tool.sh` with version and sha256, as the other tools there.
4. **Python through `uv`,** a small installer that is one program. It is pinned with version and sha256 as the others, and it holds the checksum of each Python it fetches. `actions/setup-python` is not used: it checks no checksum and takes none.
5. **`ubuntu-26.04` in place of `ubuntu-latest`,** so the next Ubuntu arrives as a pull request (Req 7.46). The end-to-end job stays on `ubuntu-24.04` for its own reason.
6. **Each release and each rescan says which machine image it ran on** (Req 7.45). GitHub publishes the list of programs for each image version, so this one value names every program that stays unpinned.
7. **Two images in the tests:** `registry:2` has a digest and nothing updates it; the Kubernetes node image of `kind` is not named at all. Both get a digest and a Renovate rule.

**Who updates what.** Renovate raises a version; a person records the checksum of `uv`, `jq` and `yq` (Req 7.35, unchanged).

### What was considered and is not done

| Choice | Why not |
| --- | --- |
| An Alpine image for the jobs | The eleven pinned tools run there (tried on Alpine 3.25). But GitHub's JavaScript Actions do not run in Alpine on ARM, where one job runs; Alpine drops old builds, so an exact version stops installing; and the image would have to be built, scanned, signed and updated |
| Any image of our own for the jobs | The Docker service, the kernel and GitHub's own runner program stay as they are. The one real outage, five days of red end-to-end runs from 2026-10-28, came from Docker |
| Pinning GitHub's machine image itself | GitHub does not offer it on its standard machines; a label fixes the Ubuntu version alone |
| Pinning Docker, git, curl, `gh`, Node, `sha256sum` and the rest | GitHub patches them about weekly, and a stale pin is worse. Some of them fetch and check the pins themselves. They are named by design point 6 and get one row in the trust table |

## Requirements

Req 7.43 to 7.46 are new and Req 7.5 is amended, in `.specs/dhc-catalogue-mvp/requirements.md`.

**Acceptance criteria:**

- [ ] The release and the rescan read YAML with the pinned PyYAML from their first script on
- [ ] `jq`, `yq` and Python run at a version this repository names, in all 14 jobs
- [ ] A job without the install step fails validation by name
- [ ] No workflow says `ubuntu-latest`
- [ ] A release and a rescan name their machine image
- [ ] For the same input, the OpenVEX document, the release switches and the tag list are the same before and after

## Scope

### In scope

- The four pull requests of the plan

### Out of scope

- **A runner or an image of our own:** a track of its own, the owner's word of 2026-12-31
- **The ARM job** (`function-read-arm64`): the install scripts carry Intel checksums only. It publishes nothing
- **The job `page`:** it uses `jq` once and has no checkout. It reads back what was published and decides no verdict
- **The Go that compiles govulncheck in the build job:** already a row of the trust table
- **The checksum command for the four Python packages:** task 34.6

## Dependencies

- None that block. Task 35.3 (the seed command) also edits `validate.yml`; whichever merges second is brought up to date

## Risks

| Risk | What holds it |
| --- | --- |
| Another Python or PyYAML writes a different signed document | Before each of the phases 1 to 3 merges, old and new outputs are compared byte by byte on this tree |
| More pull requests that stay red until a person records a checksum; 18 of Renovate's were open on 2027-01-01 | Three tools, no more. `uv` is released often: if it asks for more than two updates a month, its rule gets a monthly schedule |
| The download of a tool fails and a release stops | The retries the install scripts have today; a release that stops publishes nothing |
| Each of the 14 jobs takes longer | Not measured yet; phase 1 measures it and its pull request says it |

## Open questions (the owner's call)

A merge without a comment accepts all three drafts.

### 1. Who holds Python's checksum

- **Today:** nobody. The release job runs the Python of that week's machine, 3.14.4 on 2027-01-01.
- **Drafted:** `uv` holds it. This repository records the checksum of `uv`, and `uv` refuses a Python that differs from the checksum it carries. Renovate raises both versions.
- **What it costs:** Python's checksum does not stand in this repository, so Req 7.5 gets one more exception beside Go's. A new Python waits for a `uv` that knows it.
- **The other choice:** download Python from python-build-standalone and record its checksum here. Req 7.5 stays as it is. Its releases are named by date and hold many Python versions, so Renovate needs a rule of its own and each update more work by hand. Not recommended.

### 2. Where the machine image is recorded

- **Today:** nowhere for a release or a rescan. The end-to-end job alone prints it.
- **Drafted:** in the run's summary for both, and for the rescan in the status data too, which is kept. Example: `ubuntu26/20261220.41.1`.
- **What it costs:** it is not signed, and a release's summary goes when GitHub deletes the run.
- **The other choice:** inside the signed scan report. Signed and kept, and it changes the format of what consumers read. Not recommended until somebody asks for it.

### 3. Which jobs get the pinned tools

- **Today:** the jobs with a `pip install` get the four packages, no job the rest.
- **Drafted:** every job that runs this repository's scripts on an Intel machine, 14 today. One rule without a list of exceptions, which a check can hold.
- **What it costs:** some jobs, such as `pr-body`, install tools they barely use.
- **The other choice:** the release and the rescan alone. Fewer installs, but the pull request's checks would then run other versions than the release, which is today's fault the other way round. Not recommended.
