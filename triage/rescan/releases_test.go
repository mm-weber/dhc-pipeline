package rescan

import (
	"fmt"
	"reflect"
	"slices"
	"sort"
	"strings"
	"testing"
)

// The row "Affected images" names each affected repository once per full
// release tag, `<repository>:<tag>`, not the bare repository (Req 6.75; track
// notice-and-release-names_20261226 FR-3, FR-4). The reporter gets the tags
// from the rescan's enumeration.tsv: ParseReleases reads it, Inputs.Releases
// carries them.

const (
	releaseTag = "13.1.11-alpine3.23" // 18 characters
)

// sha is a digest made of one hex character, for fixtures whose digits must
// not stray into a line number.
func sha(c string) string { return "sha256:" + strings.Repeat(c, 64) }

// tagRows is what enumeration.tsv holds for one tag of one digest: a row per
// platform manifest, the manifests on linux/amd64 and linux/arm64 in turn.
func tagRows(repo, tag, digest, status string, manifests ...string) string {
	var b strings.Builder
	for i, m := range manifests {
		platform := []string{"linux/amd64", "linux/arm64"}[i%2]
		b.WriteString(strings.Join([]string{repo, tag, digest, platform, m, status}, "\t") + "\n")
	}
	return b.String()
}

func releasesOf(t *testing.T, tsv string) map[string][]string {
	t.Helper()
	got, err := ParseReleases([]byte(tsv))
	if err != nil {
		t.Fatalf("ParseReleases: %v\n---enumeration---\n%s", err, tsv)
	}
	return got
}

// wantReleases compares the whole map; a nil and an empty list of tags are the
// same list.
func wantReleases(t *testing.T, got, want map[string][]string) {
	t.Helper()
	for ref, tags := range want {
		g, ok := got[ref]
		if !ok {
			t.Errorf("%s: absent, want %q", ref, tags)
		} else if !slices.Equal(g, tags) {
			t.Errorf("%s: tags %q, want %q", ref, g, tags)
		}
	}
	for ref, tags := range got {
		if _, ok := want[ref]; !ok {
			t.Errorf("%s: present with %q, want it absent", ref, tags)
		}
	}
}

// releaseIssue is the one issue of a finding under images, with releases.
func releaseIssue(t *testing.T, releases map[string][]string, images ...string) Issue {
	t.Helper()
	reports := make([]TrivyReport, 0, len(images))
	for _, image := range images {
		reports = append(reports, rep(image, vuln("CVE-2026-97047", "stdlib", "v1.26.3", "1.26.4", "HIGH", "t", "https://x/97047")))
	}
	got := BuildIssues(Inputs{Aperture: defaultAperture, Reports: reports, Releases: releases})
	if len(got) != 1 {
		t.Fatalf("want 1 issue, got %d: %v", len(got), issueCVEs(got))
	}
	return got[0]
}

func wantImageRow(t *testing.T, iss Issue, entries ...string) {
	t.Helper()
	want := "| Affected images | " + strings.Join(entries, ", ") + " |"
	if row := bodyLine(t, iss.Body, "| Affected images | "); row != want {
		t.Errorf("row\n got: %s\nwant: %s", row, want)
	}
	if strings.Contains(iss.Body, "Images left out") {
		t.Errorf("body has an Images left out row, want none")
	}
}

// -----------------------------------------------------------------------------
// from the enumeration to the row
// -----------------------------------------------------------------------------

func TestBuildIssues_AGrafanaDigestIsNamedOnceByItsFullReleaseTag(t *testing.T) {
	digest, amd, arm := sha("1"), sha("a"), sha("b")
	tsv := tagRows(grafanaRepo, "13-alpine3.23", digest, "supported", amd, arm) +
		tagRows(grafanaRepo, "13.1-alpine3.23", digest, "supported", amd, arm) +
		tagRows(grafanaRepo, releaseTag, digest, "supported", amd, arm)

	releases := releasesOf(t, tsv)
	wantReleases(t, releases, map[string][]string{
		grafanaRepo + "@" + amd: {releaseTag},
		grafanaRepo + "@" + arm: {releaseTag},
	})

	iss := releaseIssue(t, releases, grafanaRepo+"@"+amd, grafanaRepo+"@"+arm)
	wantImageRow(t, iss, "ghcr.io/mm-weber/dhc/grafana:13.1.11-alpine3.23")
}

// valkey and valkey-compat are two definitions of one repository (Req 2.22):
// two digests, two entries, and one repository in the title.
func TestBuildIssues_ValkeyAndItsCompatVariantAreTwoEntries(t *testing.T) {
	plain, amd, arm := sha("1"), sha("a"), sha("b")
	compat, amdC, armC := sha("2"), sha("c"), sha("d")
	tsv := ""
	for _, v := range []string{"9", "9.2", "9.2.2"} {
		tsv += tagRows(valkeyRepo, v+"-alpine3.23", plain, "supported", amd, arm)
		tsv += tagRows(valkeyRepo, v+"-alpine3.23-compat", compat, "supported", amdC, armC)
	}

	releases := releasesOf(t, tsv)
	wantReleases(t, releases, map[string][]string{
		valkeyRepo + "@" + amd:  {"9.2.2-alpine3.23"},
		valkeyRepo + "@" + arm:  {"9.2.2-alpine3.23"},
		valkeyRepo + "@" + amdC: {"9.2.2-alpine3.23-compat"},
		valkeyRepo + "@" + armC: {"9.2.2-alpine3.23-compat"},
	})

	iss := releaseIssue(t, releases, valkeyRepo+"@"+amdC, valkeyRepo+"@"+amd, valkeyRepo+"@"+armC, valkeyRepo+"@"+arm)
	wantImageRow(t, iss, valkeyRepo+":9.2.2-alpine3.23", valkeyRepo+":9.2.2-alpine3.23-compat")
	if want := "CVE-2026-97047: HIGH in valkey"; iss.Title != want {
		t.Errorf("title = %q, want %q", iss.Title, want)
	}
}

// A definition moved on from 13.1.11 but still lists 13.1: the digest is
// supported, and its full tag is named although that tag's own rows say
// superseded.
func TestBuildIssues_AFullTagNoLongerListedStillNamesASupportedDigest(t *testing.T) {
	digest, amd, arm := sha("1"), sha("a"), sha("b")
	tsv := tagRows(grafanaRepo, "13.1-alpine3.23", digest, "supported", amd, arm) +
		tagRows(grafanaRepo, releaseTag, digest, "superseded", amd, arm)

	releases := releasesOf(t, tsv)
	wantReleases(t, releases, map[string][]string{
		grafanaRepo + "@" + amd: {releaseTag},
		grafanaRepo + "@" + arm: {releaseTag},
	})

	iss := releaseIssue(t, releases, grafanaRepo+"@"+amd, grafanaRepo+"@"+arm)
	wantImageRow(t, iss, grafanaRepo+":"+releaseTag)
}

// 13.1 on one digest is continued by 13.1.13 on another, so the first digest
// has floating tags alone: the bare repository, before the tagged entry.
func TestBuildIssues_ADigestWithFloatingTagsAloneIsTheBareRepository(t *testing.T) {
	floating, amd := sha("1"), sha("a")
	full, amdF := sha("2"), sha("b")
	tsv := tagRows(grafanaRepo, "13.1-alpine3.23", floating, "supported", amd) +
		tagRows(grafanaRepo, "13.1.13-alpine3.23", full, "supported", amdF)

	releases := releasesOf(t, tsv)
	wantReleases(t, releases, map[string][]string{
		grafanaRepo + "@" + amd:  {},
		grafanaRepo + "@" + amdF: {"13.1.13-alpine3.23"},
	})

	iss := releaseIssue(t, releases, grafanaRepo+"@"+amdF, grafanaRepo+"@"+amd)
	wantImageRow(t, iss, grafanaRepo, grafanaRepo+":13.1.13-alpine3.23")
}

// -----------------------------------------------------------------------------
// which tags are full release tags
// -----------------------------------------------------------------------------

// A tag is continued by a tag of the same repository with the same text after
// the version and more version components, the first ones its own (extends()
// in scripts/lint-vex-append.sh). Components are compared whole.
func TestParseReleases_ATagIsContinuedByWholeVersionComponents(t *testing.T) {
	one, two := sha("1"), sha("2")
	a, b := sha("a"), sha("b")
	const repo = "ghcr.io/mm-weber/dhc/grafana"
	const other = "ghcr.io/mm-weber/dhc/valkey"

	for _, tc := range []struct {
		name       string
		repoB      string
		tagA, tagB string
		wantA      []string
	}{
		{"13.1 and 13.10.2", repo, "13.1-alpine3.23", "13.10.2-alpine3.23", []string{"13.1-alpine3.23"}},
		{"9.1.1 and 9.1.10", repo, "9.1.1-alpine3.23", "9.1.10-alpine3.23", []string{"9.1.1-alpine3.23"}},
		{"another text after the version", repo, "13.1-alpine3.23", "13.1.11-alpine3.22", []string{"13.1-alpine3.23"}},
		{"a variant's text after the version", repo, "9.2-alpine3.23", "9.2.2-alpine3.23-compat", []string{"9.2-alpine3.23"}},
		{"another repository", other, "13.1-alpine3.23", "13.1.11-alpine3.23", []string{"13.1-alpine3.23"}},
		{"continued, two components more", repo, "13-alpine3.23", "13.1.11-alpine3.23", []string{}},
		{"continued, one component more", repo, "9.1-alpine3.23", "9.1.10-alpine3.23", []string{}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got := releasesOf(t, tagRows(repo, tc.tagA, one, "supported", a)+
				tagRows(tc.repoB, tc.tagB, two, "supported", b))
			wantReleases(t, got, map[string][]string{
				repo + "@" + a:     tc.wantA,
				tc.repoB + "@" + b: {tc.tagB},
			})
		})
	}
}

// Two supported digests may hold one platform manifest: it takes the tags of
// both, sorted as strings. The tags of a superseded digest that holds it too
// are not among them.
func TestParseReleases_AManifestOfTwoSupportedDigestsHasBothTags(t *testing.T) {
	shared, own := sha("a"), sha("b")
	tsv := tagRows(grafanaRepo, "13.1.9-alpine3.23", sha("1"), "supported", shared) +
		tagRows(grafanaRepo, "13.1.11-alpine3.23", sha("2"), "supported", shared, own) +
		tagRows(grafanaRepo, "13.1.8-alpine3.23", sha("3"), "superseded", shared)

	wantReleases(t, releasesOf(t, tsv), map[string][]string{
		grafanaRepo + "@" + shared: {"13.1.11-alpine3.23", "13.1.9-alpine3.23"},
		grafanaRepo + "@" + own:    {"13.1.11-alpine3.23"},
	})
}

// A supported digest is a repository and a digest with a supported row. A
// manifest of superseded digests alone is absent, also where another
// repository supports the same digest. A single image manifest has the
// platform "-" and is its own digest. A trailing newline is not needed.
func TestParseReleases_HoldsTheManifestsOfSupportedDigestsAlone(t *testing.T) {
	supported, amd := sha("1"), sha("a")
	old, oldAmd := sha("2"), sha("b")
	single := sha("c")
	tsv := tagRows(grafanaRepo, releaseTag, supported, "supported", amd) +
		tagRows(grafanaRepo, "13.1.10-alpine3.23", old, "superseded", oldAmd) +
		tagRows(valkeyRepo, releaseTag, supported, "superseded", amd) +
		strings.Join([]string{valkeyRepo, "9.2.2-alpine3.23", single, "-", single, "supported"}, "\t") + "\n"
	want := map[string][]string{
		grafanaRepo + "@" + amd:   {releaseTag},
		valkeyRepo + "@" + single: {"9.2.2-alpine3.23"},
	}

	t.Run("with a trailing newline", func(t *testing.T) {
		wantReleases(t, releasesOf(t, tsv), want)
	})
	t.Run("without one", func(t *testing.T) {
		wantReleases(t, releasesOf(t, strings.TrimSuffix(tsv, "\n")), want)
	})
}

// The bad line is the seventh, and no fixture holds a 7, so an error that
// holds one names the line.
func TestParseReleases_RefusesAFileItCannotReadNamingTheLine(t *testing.T) {
	const good = "ghcr.io/mm-weber/dhc/grafana\t13.1.11-alpine3.23\t"
	row := func(cols ...string) string { return strings.Join(cols, "\t") }
	whole := []string{grafanaRepo, releaseTag, sha("1"), "linux/amd64", sha("a"), "supported"}
	with := func(column int, value string) string {
		cols := slices.Clone(whole)
		cols[column] = value
		return row(cols...)
	}
	six := strings.Repeat(row(whole...)+"\n", 6)

	for _, tc := range []struct{ name, line string }{
		{"five columns", row(whole[:5]...)},
		{"seven columns", row(append(slices.Clone(whole), "extra")...)},
		{"a trailing tab", row(whole...) + "\t"},
		{"a blank line between rows", ""},
		{"spaces for tabs", strings.ReplaceAll(row(whole...), "\t", " ")},
		{"no status", good + sha("1")},
		{"an empty repository", with(0, "")},
		{"an empty tag", with(1, "")},
		{"an empty digest", with(2, "")},
		{"an empty manifest", with(4, "")},
		{"an empty status", with(5, "")},
		{"another status", with(5, "retired")},
		{"a status in another case", with(5, "Supported")},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got, err := ParseReleases([]byte(six + tc.line + "\n" + row(whole...) + "\n"))
			if err == nil {
				t.Fatalf("ParseReleases = %v, nil; want an error", got)
			}
			if !strings.Contains(err.Error(), "7") {
				t.Errorf("the error does not name line 7: %v", err)
			}
		})
	}

	for _, tc := range []struct{ name, data string }{
		{"an empty file", ""},
		{"a newline alone", "\n"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got, err := ParseReleases([]byte(tc.data))
			if err == nil {
				t.Fatalf("ParseReleases(%q) = %v, nil; want an error", tc.data, got)
			}
			if err.Error() == "not built" {
				t.Errorf("ParseReleases is not built")
			}
		})
	}
}

// -----------------------------------------------------------------------------
// the row from Inputs.Releases
// -----------------------------------------------------------------------------

// One entry per tag and repository, deduplicated over platform manifests and
// sorted as strings (13.1.11 before 13.1.9). Two releases of one repository
// under one finding are two entries.
func TestBuildIssues_TheRowNamesEachReleaseOfARepository(t *testing.T) {
	a, b, c, d := grafanaRepo+"@"+sha("a"), grafanaRepo+"@"+sha("b"), grafanaRepo+"@"+sha("c"), grafanaRepo+"@"+sha("d")

	t.Run("two releases, two platform manifests each", func(t *testing.T) {
		iss := releaseIssue(t, map[string][]string{
			a: {"13.1.11-alpine3.23"}, b: {"13.1.11-alpine3.23"},
			c: {"12.4.9-alpine3.23"}, d: {"12.4.9-alpine3.23"},
		}, a, b, c, d)
		wantImageRow(t, iss, grafanaRepo+":12.4.9-alpine3.23", grafanaRepo+":13.1.11-alpine3.23")
	})

	t.Run("a manifest with two tags, one shared with another manifest", func(t *testing.T) {
		iss := releaseIssue(t, map[string][]string{
			a: {"13.1.11-alpine3.23", "13.1.9-alpine3.23"},
			b: {"13.1.9-alpine3.23"},
		}, b, a)
		wantImageRow(t, iss, grafanaRepo+":13.1.11-alpine3.23", grafanaRepo+":13.1.9-alpine3.23")
	})

	t.Run("an empty list and a nil one are the bare repository, once", func(t *testing.T) {
		iss := releaseIssue(t, map[string][]string{a: {}, b: nil}, a, b)
		wantImageRow(t, iss, grafanaRepo)
	})
}

// The title, the issue's Images and its labels are what they are without
// releases. app:1.0.0 sorts after app-b:1.0.0 as a string, and the title still
// names app first; "+N more" counts repositories, not entries.
func TestBuildIssues_ReleasesChangeTheRowAndNothingElse(t *testing.T) {
	ref := func(name, c string) string { return "ghcr.io/mm-weber/dhc/" + name + "@" + sha(c) }
	entry := func(name, tag string) string { return "ghcr.io/mm-weber/dhc/" + name + ":" + tag }

	for _, tc := range []struct {
		name     string
		releases map[string][]string
		title    string
		row      []string
	}{
		{
			name:     "a repository name that is the start of another",
			releases: map[string][]string{ref("app", "a"): {"1.0.0"}, ref("app-b", "b"): {"1.0.0"}},
			title:    "CVE-2026-97047: HIGH in app, app-b",
			row:      []string{entry("app-b", "1.0.0"), entry("app", "1.0.0")},
		},
		{
			name: "more than three repositories with several releases",
			releases: map[string][]string{
				ref("alpha", "1"): {"1.0.0"}, ref("alpha", "2"): {"2.0.0"}, ref("alpha", "3"): {"3.0.0"},
				ref("bravo", "4"): {"1.0.0"}, ref("charlie", "5"): {"1.0.0"}, ref("delta", "6"): {"1.0.0"},
			},
			title: "CVE-2026-97047: HIGH in alpha, bravo, charlie, +1 more",
			row: []string{entry("alpha", "1.0.0"), entry("alpha", "2.0.0"), entry("alpha", "3.0.0"),
				entry("bravo", "1.0.0"), entry("charlie", "1.0.0"), entry("delta", "1.0.0")},
		},
	} {
		t.Run(tc.name, func(t *testing.T) {
			images := make([]string, 0, len(tc.releases))
			for image := range tc.releases {
				images = append(images, image)
			}
			sort.Strings(images)

			without := releaseIssue(t, nil, images...)
			with := releaseIssue(t, tc.releases, images...)

			wantImageRow(t, with, tc.row...)
			if with.Title != tc.title || without.Title != tc.title {
				t.Errorf("title = %q with releases, %q without, want %q", with.Title, without.Title, tc.title)
			}
			if !reflect.DeepEqual(with.Images, images) || !reflect.DeepEqual(without.Images, images) {
				t.Errorf("Images = %v with releases, %v without, want %v", with.Images, without.Images, images)
			}
			if !reflect.DeepEqual(with.Labels, without.Labels) {
				t.Errorf("labels = %v with releases, %v without", with.Labels, without.Labels)
			}
		})
	}
}

// -----------------------------------------------------------------------------
// the budget counts entries
// -----------------------------------------------------------------------------

// Past the budget the row holds the first entries that fit, tags and all, and
// the second row counts the entries left out. The limits are found by trying,
// for repositories of 43 and 44 characters with a tag of 18.
func TestBuildIssues_TaggedEntriesAreHeldToTheBudget(t *testing.T) {
	const start, end, leftStart = "| Affected images | ", " |", "| Images left out | "

	for _, length := range []int{43, 44} {
		t.Run(fmt.Sprintf("a repository of %d characters", length), func(t *testing.T) {
			repoName := func(i int) string {
				prefix := "ghcr.io/fixtures/dhc/"
				suffix := fmt.Sprintf("-%04d", i)
				return prefix + strings.Repeat("n", length-len(prefix)-len(suffix)) + suffix
			}
			if len(repoName(0)) != length || len(releaseTag) != 18 {
				t.Fatalf("fixture: repository of %d characters, tag of %d", len(repoName(0)), len(releaseTag))
			}
			entry := func(i int) string { return repoName(i) + ":" + releaseTag }

			// issue is everyImage under these names, with a release on every
			// platform manifest.
			issue := func(n int) string {
				reports := everyImage(n)
				releases := map[string][]string{}
				for i := range reports {
					image := fmt.Sprintf("%s@sha256:%064x", repoName(i/2), i)
					reports[i].ArtifactName = image
					releases[image] = []string{releaseTag}
				}
				got := BuildIssues(Inputs{Aperture: defaultAperture, Reports: reports, Releases: releases})
				if len(got) != 1 {
					t.Fatalf("%d images: want 1 issue, got %d", n, len(got))
				}
				return got[0].Body
			}
			entries := func(body string) []string {
				row := bodyLine(t, body, start)
				return strings.Split(strings.TrimSuffix(strings.TrimPrefix(row, start), end), ", ")
			}

			if got := entries(issue(2)); !slices.Equal(got, []string{entry(0), entry(1)}) {
				t.Fatalf("2 images: entries %q, want %q", got, []string{entry(0), entry(1)})
			}

			// the largest count whose row leaves nothing out
			whole := sort.Search(3000, func(i int) bool { return strings.Contains(issue(i+1), leftStart) })
			if whole == 3000 {
				t.Fatalf("3000 entries fit, want a limit")
			}

			body := issue(whole)
			if len(body) > IssueBodyBudget {
				t.Errorf("%d entries: body is %d bytes, want at most %d", whole, len(body), IssueBodyBudget)
			}
			if got := entries(body); len(got) != whole {
				t.Errorf("%d images: row has %d entries", whole, len(got))
			}
			t.Logf("repository of %d, tag of 18: %d entries whole, %d bytes", length, whole, len(body))

			for _, n := range []int{whole + 1, 1000, 1500} {
				if n <= whole {
					continue
				}
				body := issue(n)
				if len(body) > IssueBodyBudget {
					t.Errorf("%d images: body is %d bytes, want at most %d", n, len(body), IssueBodyBudget)
				}
				named := entries(body)
				for i, got := range named {
					if got != entry(i) {
						t.Fatalf("%d images: entry %d = %q, want %q", n, i, got, entry(i))
					}
				}
				second := bodyLine(t, body, leftStart)
				var left, of int
				if _, err := fmt.Sscanf(second, leftStart+"%d of %d |", &left, &of); err != nil {
					t.Fatalf("%d images: second row %q: %v", n, second, err)
				}
				if of != n || len(named)+left != n {
					t.Errorf("%d images: %d named and %q do not add up", n, len(named), second)
				}

				// one more entry would not fit
				grown := len(body) + len(", ") + len(entry(len(named)))
				if left == 1 {
					grown -= len(second + "\n")
				} else {
					grown += len(fmt.Sprintf("%s%d of %d |", leftStart, left-1, n)) - len(second)
				}
				if grown <= IssueBodyBudget {
					t.Errorf("%d images: %d entries named, one more would give %d bytes and fit", n, len(named), grown)
				}

				is, ok := ParseCVEIssue(1, "OPEN", nil, body)
				if !ok {
					t.Fatalf("%d images: the issue is ours", n)
				}
				if is.LeftOut != left || is.Affected != n || !slices.Equal(is.Images, named) {
					t.Errorf("%d images: read back %d images, %d of %d left out, want %d, %d of %d", n, len(is.Images), is.LeftOut, is.Affected, len(named), left, n)
				}
				t.Logf("repository of %d, tag of 18: %d images: %d named, %q, %d bytes", length, n, len(named), second, len(body))
			}
		})
	}
}

// -----------------------------------------------------------------------------
// read back by the lifecycle
// -----------------------------------------------------------------------------

// What the reporter writes, the lifecycle reads: the tagged entry comes back
// as written and the close is graded on the repository's SBOMs.
func TestBuildIssues_ATaggedRowIsReadBackByTheLifecycle(t *testing.T) {
	image := grafanaRepo + "@" + grafanaAmd
	iss := releaseIssue(t, map[string][]string{image: {"13.1.5-alpine3.23"}}, image)

	is, ok := ParseCVEIssue(1, "OPEN", nil, iss.Body)
	if !ok {
		t.Fatalf("the issue is ours")
	}
	if want := []string{grafanaRepo + ":13.1.5-alpine3.23"}; !slices.Equal(is.Images, want) {
		t.Errorf("Images = %v, want %v", is.Images, want)
	}
	in := baseLifecycle()
	in.Issues = []CVEIssue{is}
	if c := closeFor(t, decide(in), 1); c.Label != "resolved:fixed" {
		t.Errorf("label = %s, want resolved:fixed:\n%s", c.Label, c.Comment)
	}
}

// An issue filed with digests (before #602), with bare names (since #602) and
// with release tags is graded the same on the same SBOMs, and two tags of one
// repository are one repository. Each case has a grade that reading the wrong
// SBOMs, or none, would change.
func TestLifecycle_ADigestABareNameAndATagAreGradedAlike(t *testing.T) {
	for _, tc := range []struct {
		name, want, pkg string
		spellings       map[string][]string
	}{
		{
			name: "a bump in grafana", want: "resolved:fixed",
			pkg: "`stdlib` v1.26.3 → fixed in 1.26.4",
			spellings: map[string][]string{
				"digest":              {grafanaRepo + "@" + grafanaAmd},
				"bare name":           {grafanaRepo},
				"tag":                 {grafanaRepo + ":13.1.5-alpine3.23"},
				"two tags":            {grafanaRepo + ":12.4.9-alpine3.23", grafanaRepo + ":13.1.5-alpine3.23"},
				"bare name and a tag": {grafanaRepo, grafanaRepo + ":13.1.5-alpine3.23"},
			},
		},
		{
			// grafana's SBOM still lists grpc, cert-manager's does not
			name: "a package gone from cert-manager", want: "resolved:removed",
			pkg: "`google.golang.org/grpc` v1.82.1 → fixed in 1.83.0",
			spellings: map[string][]string{
				"digest":    {cmRepo + "@" + cmAmd},
				"bare name": {cmRepo},
				"tag":       {cmRepo + ":1.21.1-alpine3.23"},
				"two tags":  {cmRepo + ":1.20.0-alpine3.23", cmRepo + ":1.21.1-alpine3.23"},
			},
		},
	} {
		t.Run(tc.name, func(t *testing.T) {
			graded := func(images []string) CloseAction {
				is, ok := ParseCVEIssue(22, "OPEN", nil, issueBody("CVE-2026-27145", images, tc.pkg))
				if !ok || !slices.Equal(is.Images, images) {
					t.Fatalf("%v: read back as %v", images, is.Images)
				}
				in := baseLifecycle()
				in.Issues = []CVEIssue{is}
				return closeFor(t, decide(in), 22)
			}
			byDigest := graded(tc.spellings["digest"])
			for spelling, images := range tc.spellings {
				c := graded(images)
				if c.Label != tc.want {
					t.Errorf("%s: label = %s, want %s:\n%s", spelling, c.Label, tc.want, c.Comment)
				}
				if !reflect.DeepEqual(c.Evidence.SBOM, byDigest.Evidence.SBOM) {
					t.Errorf("%s: SBOM evidence differs from that of the digest\n got: %+v\nwant: %+v", spelling, c.Evidence.SBOM, byDigest.Evidence.SBOM)
				}
			}
		})
	}
}
