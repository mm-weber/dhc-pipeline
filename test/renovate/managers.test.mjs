// Fixture test for the custom Renovate managers in renovate.json5 (Req 3.2).
//
// renovate-config-validator proves the config is *valid*; it does not prove the
// regex managers actually extract the right dependency from a definition. This
// runs each manager's matchStrings against the real definitions plus a
// synthetic fixture and asserts the captured datasource / depName / version /
// digest — so a regex that silently stops matching fails CI.
//
// A case about a rule brings its own example and runs in every tree. A case
// about a shipped example runs where that example is, and prints one skip line
// where a catalogue has removed it (Req 7.24).
//
// Emulates Renovate's regex extraction: each matchString is a global regex with
// named groups; datasource comes from the manager's datasourceTemplate.

import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import { createRequire } from "node:module";

// json5 ships with the renovate install; resolve it via CommonJS require so
// NODE_PATH (set by CI / local run) is honored, which ESM import ignores.
const require = createRequire(import.meta.url);
const JSON5 = require("json5");

const root = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const config = JSON5.parse(readFileSync(join(root, "renovate.json5"), "utf8"));

// Extract deps the way Renovate would for one manager against one file.
function extract(manager, content) {
  const deps = [];
  for (const pattern of manager.matchStrings) {
    const re = new RegExp(pattern, "g");
    let m;
    while ((m = re.exec(content)) !== null) {
      const g = m.groups ?? {};
      deps.push({
        // Custom capture groups first (the chart tag@digest manager composes
        // depName from registry+repository by template, so the parts must be
        // visible to assertions), then the fields Renovate itself derives.
        ...g,
        // A manager either captures the datasource from the file (the scanner
        // manager, whose `# renovate:` comment states it the way Renovate's own
        // inline convention does) or fixes it as a template.
        datasource: g.datasource ?? manager.datasourceTemplate,
        // A manager either captures depName from the file (the git-source and
        // docker managers) or states it as a template — constant (grafana
        // tarball) or composed from capture groups (chart tag@digest). This
        // emulation does not render templates; assertions check the template
        // string and the captured parts separately.
        depName: g.depName ?? manager.depNameTemplate,
        currentValue: g.currentValue,
        currentDigest: g.currentDigest,
      });
    }
  }
  return deps;
}

const read = (rel) => readFileSync(join(root, rel), "utf8");
const [sourceMgr, dockerMgr, grafanaMgr, scannerMgr, workflowMgr, probeMgr, chartDigestMgr, chartTagMgr, pipMgr, goBumpMgr, helmMgr] =
  config.customManagers;

// managerFilePatterns is the half extract() cannot exercise: a pattern that
// stops matching a file means Renovate silently reads nothing from it, with
// every matchString still green here. Renovate's /…/-delimited strings are
// regexes over repo-relative paths.
function filePatternMatches(manager, path) {
  return manager.managerFilePatterns.some((p) => {
    const re = /^\/(.*)\/$/.exec(p);
    return re ? new RegExp(re[1]).test(path) : p === path;
  });
}

let failures = 0;
function check(name, cond, detail) {
  if (cond) {
    console.log(`ok   ${name}`);
  } else {
    console.log(`FAIL ${name}${detail ? `: ${detail}` : ""}`);
    failures++;
  }
}

// The shipped examples, by directory. shipped() says whether one is in this tree
// and prints the skip line when it is not. Only a missing directory counts as
// absent: a name not listed here throws, and so does a directory that cannot be
// read; a file missing inside a present one fails at its read.
const EXAMPLES = [
  ...["hardened-app", "cert-manager-controller", "cert-manager-webhook", "cert-manager-cainjector", "grafana", "valkey", "valkey-compat"].map((n) => `image/${n}`),
  ...["hardened-app", "cert-manager", "grafana", "valkey"].map((n) => `chart/${n}`),
];
function shipped(dir, name) {
  if (!EXAMPLES.includes(dir)) throw new Error(`${dir} is not a shipped example`);
  if (statSync(join(root, dir), { throwIfNoEntry: false }) !== undefined) return true;
  console.log(`skip ${name}: ${dir} is not in this tree`);
  return false;
}
const definitions = readdirSync(join(root, "image")).filter((n) => existsSync(join(root, "image", n, "image.yaml")));
check("examples: the tree holds at least one definition", definitions.length > 0);

const has = (deps, want) =>
  deps.some((d) =>
    Object.entries(want).every(([k, v]) => d[k] === v),
  );

// --- source manager: the upstream version knob ---
// Version-agnostic on purpose: a Renovate bump must NOT break this test, so it
// asserts the manager extracts the right depName + a well-formed tag/digest,
// never the exact pinned version (which changes on every bump).
const dep = (deps, want) => deps.find((d) => Object.entries(want).every(([k, v]) => d[k] === v));
// v-optional: some upstreams tag with a leading v (cert-manager), some without (valkey).
const isTag = (v) => /^v?\d+\.\d+\.\d+/.test(v ?? "");
const is64 = (h) => /^sha256:[a-f0-9]{64}$/.test(h ?? "");

if (shipped("image/hardened-app", "source: hardened-app")) {
  const sHardened = extract(sourceMgr, read("image/hardened-app/image.yaml"));
  const d = dep(sHardened, { datasource: "github-tags", depName: "mm-weber/hardened-app" });
  check("source: hardened-app → github-tags mm-weber/hardened-app", !!d && isTag(d.currentValue), JSON.stringify(sHardened));
  check("source: hardened-app yields exactly one dep", sHardened.length === 1, `${sHardened.length}`);
}

for (const role of ["controller", "webhook", "cainjector"]) {
  if (!shipped(`image/cert-manager-${role}`, `source: cert-manager-${role}`)) continue;
  const deps = extract(sourceMgr, read(`image/cert-manager-${role}/image.yaml`));
  const d = dep(deps, { datasource: "github-tags", depName: "cert-manager/cert-manager" });
  check(`source: cert-manager-${role} → cert-manager/cert-manager`, !!d && isTag(d.currentValue), JSON.stringify(deps));
}

// valkey tags have no leading 'v' (#9.0.5) — proves the v-optional regex tracks it.
// Both definitions, because the compat variant carries a byte-equal source pin and
// a bump has to move the pair: tracked separately they diverge, and the runtime
// and compat images stop being the same valkey.
for (const def of ["valkey", "valkey-compat"]) {
  if (!shipped(`image/${def}`, `source: ${def}`)) continue;
  const deps = extract(sourceMgr, read(`image/${def}/image.yaml`));
  const d = dep(deps, { datasource: "github-tags", depName: "valkey-io/valkey" });
  check(`source: ${def} → github-tags valkey-io/valkey (no-v tag)`, !!d && isTag(d.currentValue), JSON.stringify(deps));
}

// generic owner/repo + a two-digit-minor tag, via a frozen fixture (safe to pin exactly)
const sOther = extract(sourceMgr, read("test/renovate/fixtures/other-owner.yaml"));
check(
  "source: fixture → grafana/grafana v11.2.0",
  has(sOther, { depName: "grafana/grafana", currentValue: "v11.2.0" }),
  JSON.stringify(sOther),
);
// the source manager must NOT capture the dhi.io lines
check(
  "source: ignores dhi.io build-layer lines",
  sOther.every((d) => d.depName && d.depName.includes("/") && !d.depName.startsWith("dhi.io")),
  JSON.stringify(sOther),
);

// --- docker manager: the dhc build layer (version-agnostic) ---
if (shipped("image/hardened-app", "docker: the hardened-app build layer")) {
  const dHardened = extract(dockerMgr, read("image/hardened-app/image.yaml"));
  const b = dep(dHardened, { datasource: "docker", depName: "dhi.io/build" });
  check(
    "docker: captures dhi.io/build with tag + digest",
    !!b && /^\d+-alpine3\.23$/.test(b.currentValue ?? "") && is64(b.currentDigest),
    JSON.stringify(dHardened),
  );
  const g = dep(dHardened, { datasource: "docker", depName: "dhi.io/golang" });
  check(
    "docker: captures dhi.io/golang builder with digest",
    !!g && /-alpine3\.23-dev$/.test(g.currentValue ?? "") && is64(g.currentDigest),
    JSON.stringify(dHardened),
  );
  // every docker capture carries a digest (pinDigests invariant) and is a dhi.io image
  check(
    "docker: every capture is a digest-pinned dhi.io image",
    dHardened.length > 0 && dHardened.every((d) => d.depName?.startsWith("dhi.io/") && is64(d.currentDigest)),
    JSON.stringify(dHardened),
  );
  // the docker manager must NOT capture upstream git sources or bare actions
  check(
    "docker: ignores upstream git source + go/build actions",
    dHardened.every((d) => !d.depName?.includes("github.com") && !d.depName?.startsWith("go/")),
    JSON.stringify(dHardened),
  );
}

// --- grafana manager: the tarball-repackage archetype (ADR 0002) ---
// Grafana ships a prebuilt tarball from dl.grafana.com, so there is no
// `git+https://…#vX.Y.Z` ref for the source manager to latch onto and Renovate
// tracked nothing. This manager reads the version out of the download url and
// looks it up against grafana/grafana releases — download host and version
// datasource are deliberately separate concerns.
if (shipped("image/grafana", "grafana: the shipped tarball url")) {
  const gGrafana = extract(grafanaMgr, read("image/grafana/image.yaml"));
  const d = dep(gGrafana, { datasource: "github-releases", depName: "grafana/grafana" });
  check(
    "grafana: tarball url → github-releases grafana/grafana",
    !!d && isTag(d.currentValue),
    JSON.stringify(gGrafana),
  );
  check("grafana: yields exactly one dep", gGrafana.length === 1, `${gGrafana.length}`);
}
{
  // the pinned url has no leading 'v'; upstream tags do — extractVersionTemplate
  // bridges that, so assert it is present and actually strips the prefix.
  const ev = grafanaMgr.extractVersionTemplate;
  const extractV = (tag) => (ev ? new RegExp(ev).exec(tag)?.groups?.version : undefined);
  check(
    "grafana: extractVersionTemplate strips upstream 'v' prefix",
    extractV("v13.1.1") === "13.1.1",
    `extractVersionTemplate=${ev}`,
  );
  // Grafana ships out-of-band fixes as semver build metadata
  // (v13.0.1+security-01, v12.4.3+security-02). Anchoring extractVersion at
  // the patch digit silently drops every one of them, so a security release
  // would never reach us.
  check(
    "grafana: extractVersionTemplate keeps the +security build suffix",
    extractV("v13.0.1+security-01") === "13.0.1+security-01",
    `extractVersionTemplate=${ev}`,
  );
  // …without letting junk tags through: grafana/grafana carries a stray
  // `vtest-new-release-pipeline` tag that the releases feed does not list.
  check(
    "grafana: extractVersionTemplate rejects non-version tags",
    extractV("vtest-new-release-pipeline") === undefined,
    `extractVersionTemplate=${ev}`,
  );
}

// A definition pinned to an out-of-band security build must stay tracked — the
// same one url shape carries it, so the manager keeps matching and the next
// release stays visible.
{
  const deps = extract(grafanaMgr, read("test/renovate/fixtures/grafana-security-pin.yaml"));
  const d = dep(deps, { datasource: "github-releases", depName: "grafana/grafana" });
  check(
    "grafana: security-pinned definition stays tracked",
    d?.currentValue === "13.0.1+security-01",
    JSON.stringify(deps),
  );
  check("grafana: security pin yields exactly one dep", deps.length === 1, `${deps.length}`);
}

// no cross-talk in either direction: the git-source manager must ignore the
// tarball url, and the grafana manager must ignore git-source definitions.
if (shipped("image/grafana", "grafana: source manager ignores the dl.grafana.com tarball")) {
  check(
    "grafana: source manager ignores the dl.grafana.com tarball",
    extract(sourceMgr, read("image/grafana/image.yaml")).length === 0,
    JSON.stringify(extract(sourceMgr, read("image/grafana/image.yaml"))),
  );
}
for (const other of ["cert-manager-controller", "hardened-app", "valkey", "valkey-compat"]) {
  if (!shipped(`image/${other}`, `grafana: manager ignores ${other}`)) continue;
  const deps = extract(grafanaMgr, read(`image/${other}/image.yaml`));
  check(`grafana: manager ignores ${other}`, deps.length === 0, JSON.stringify(deps));
}
// the build layer is still tracked in the grafana definition (it has a
// `# syntax=` pin like every other image) — the new manager must not shadow it.
if (shipped("image/grafana", "grafana: docker manager still captures its dhi.io build layer")) {
  check(
    "grafana: docker manager still captures its dhi.io build layer",
    extract(dockerMgr, read("image/grafana/image.yaml")).some(
      (d) => d.depName === "dhi.io/build" && is64(d.currentDigest),
    ),
    JSON.stringify(extract(dockerMgr, read("image/grafana/image.yaml"))),
  );
}

// --- grafana versioning: out-of-band security builds must sort as upgrades ---
// Under plain semver, build metadata is IGNORED for precedence: 13.0.1 and
// 13.0.1+security-01 rank equal, so Renovate would report us up to date right
// through a security release — the exact failure this catalogue exists to
// prevent. Asserted against renovate's own versioning implementation rather
// than a reading of the docs, because the docs are easy to misread: the
// `revision` capture group is only honoured when `build` is also present.
{
  let getVersioning;
  try {
    ({ get: getVersioning } = require("renovate/dist/modules/versioning/index.js"));
  } catch (e) {
    check("grafana versioning: renovate versioning module loadable", false, `${e.message} — path moved on a renovate major?`);
  }
  const scheme = grafanaMgr.versioningTemplate;
  check("grafana: manager declares a versioningTemplate", !!scheme, `versioningTemplate=${scheme}`);
  if (getVersioning && scheme) {
    const api = getVersioning(scheme);
    const gt = (b, a, want) =>
      check(`grafana versioning: ${b} > ${a} === ${want}`, api.isGreaterThan(b, a) === want);

    // the bug this scheme exists to fix
    gt("13.0.1+security-01", "13.0.1", true);
    // successive security builds on the same base
    gt("13.0.1+security-02", "13.0.1+security-01", true);
    gt("13.0.1+security-10", "13.0.1+security-09", true);
    // a later regular patch supersedes a security build (grafana's real pattern:
    // v13.0.1+security-01 was followed by v13.0.2)
    gt("13.0.2", "13.0.1+security-01", true);
    // and ordinary ordering is untouched
    gt("13.1.1", "13.0.4", true);
    gt("13.0.4", "13.1.1", false);
    gt("13.0.1", "13.0.1+security-01", false);

    for (const [v, want] of [
      ["13.0.4", true],
      ["13.0.1+security-01", true],
      ["v13.0.1", false], // extractVersion has already stripped the prefix
      ["vtest-new-release-pipeline", false],
    ]) {
      check(`grafana versioning: isValid(${v}) === ${want}`, api.isValid(v) === want);
    }
  }
}

// --- quarantine and automerge truth (Req 3.5, 3.7; task 11.1) ---------------
// The age rule is the whole quarantine: one datasource-scoped packageRule.
// Its shape is asserted here because a rule that silently loses a datasource
// or gains matchUpdateTypes stops aging exactly the bumps it should. Whether a
// datasource can be aged at all is a property of the pinned renovate/dist
// (releaseTimestampSupport); the offline harness cannot observe network
// timestamps, so that flag is the strongest local evidence (review 1.7).
{
  const ageRules = config.packageRules.filter((r) => r.minimumReleaseAge !== undefined);
  // One datasource-wide age rule; the named pins of review F29 and F30 in an
  // exempt datasource (docker) may carry the same age in rules of their own.
  const wide = ageRules.filter((r) => r.matchDatasources !== undefined && r.matchPackageNames === undefined && r.matchDepNames === undefined);
  check("quarantine: exactly one datasource-wide packageRule carries minimumReleaseAge", wide.length === 1, `${wide.length}`);
  check("quarantine: every packageRule with an age says 3 days, timestamp required", ageRules.every((r) => r.minimumReleaseAge === "3 days" && r.minimumReleaseAgeBehaviour === "timestamp-required"), JSON.stringify(ageRules.map((r) => [r.minimumReleaseAge, r.minimumReleaseAgeBehaviour])));
  const age = wide[0] ?? {};
  check('quarantine: minimumReleaseAge is "3 days"', age.minimumReleaseAge === "3 days", `${age.minimumReleaseAge}`);
  check('quarantine: a release without a timestamp waits (timestamp-required)', age.minimumReleaseAgeBehaviour === "timestamp-required", `${age.minimumReleaseAgeBehaviour}`);
  const aged = ["github-tags", "github-releases", "npm", "pypi", "helm", "go", "golang-version"];
  check("quarantine: every third-party version datasource is aged", JSON.stringify([...(age.matchDatasources ?? [])].sort()) === JSON.stringify([...aged].sort()), `${age.matchDatasources}`);
  check("quarantine: docker is exempt (catalogue digests and the build layer flow same-day)", !(age.matchDatasources ?? []).includes("docker"));
  check("quarantine: no matchUpdateTypes, so minors and majors age too", age.matchUpdateTypes === undefined, `${age.matchUpdateTypes}`);
  check("quarantine: the age rule is not the automerge rule", age.automerge === undefined);

  let getDatasources;
  try {
    ({ getDatasources } = require("renovate/dist/modules/datasource/index.js"));
  } catch (e) {
    check("quarantine: renovate datasource module loadable", false, `${e.message}: path moved on a renovate major?`);
  }
  if (getDatasources) {
    const ds = getDatasources();
    for (const name of aged) {
      const d = ds.get(name);
      check(`quarantine: datasource ${name} exists in the pinned renovate`, !!d);
      check(`quarantine: datasource ${name} reports release timestamps (releaseTimestampSupport)`, d?.releaseTimestampSupport === true, `${d?.releaseTimestampSupport}`);
    }
  }

  // Req 3.5 and 3.12, the decided scope: automerge is digest-only
  // bumps of the catalogue's own image pins under chart/. Patches of the
  // github-tags datasource join it once the maintainer has merged two that the
  // approval job approved (Req 3.5); until then their rule says so in words.
  // Nothing else in the config says automerge: true.
  const automerging = config.packageRules.filter((r) => r.automerge === true);
  check("automerge: exactly one rule enables it", automerging.length === 1, `${automerging.length}`);
  const held = config.packageRules.find((r) => JSON.stringify(r.matchDatasources) === JSON.stringify(["github-tags"]) && JSON.stringify(r.matchUpdateTypes) === JSON.stringify(["patch"]));
  check("automerge: a patch of a compile-from-source upstream waits for the maintainer's merge, stated (Req 3.5)", held?.automerge === false, JSON.stringify(held));
  const chartDigests = automerging.find((r) => JSON.stringify(r.matchDatasources) === JSON.stringify(["docker"])) ?? {};
  check("automerge: it is docker digest-only", JSON.stringify(chartDigests.matchUpdateTypes) === JSON.stringify(["digest"]), `${chartDigests.matchUpdateTypes}`);
  check("automerge: scoped to the catalogue's own images", JSON.stringify(chartDigests.matchPackageNames) === JSON.stringify(["ghcr.io/mm-weber/dhc/**"]), `${chartDigests.matchPackageNames}`);
  const buildLayer = config.packageRules.findIndex((r) => r.groupName === "dhi.io build layer");
  check("automerge: the build-layer rule (automerge: false) is ordered after the digest rule, so it wins", buildLayer > config.packageRules.indexOf(chartDigests) && config.packageRules[buildLayer].automerge === false, `${buildLayer}`);
  check("automerge: the config's top level does not enable it", config.automerge !== true);
  const repackage = config.packageRules.find((r) => JSON.stringify(r.matchDepNames) === JSON.stringify(["grafana/grafana"]) && r.automerge === false);
  check("automerge: the repackage rule says automerge: false explicitly", !!repackage);
  const helmRule = config.packageRules.find((r) => JSON.stringify(r.matchDatasources) === JSON.stringify(["helm"]) && r.automerge === false);
  check("automerge: a chart release is never automerged, stated (Req 3.11)", !!helmRule);
}

// --- which datasources wait three days, and which do not (Req 3.7, 3.14; review F13) ---
// Two closed lists. The aged list is the age rule's matchDatasources; the
// exempt list is every other datasource some manager here can produce, each
// with its reason written beside the age rule in renovate.json5. A datasource
// added to or dropped from either list fails here until this fixture moves
// with it. Measured through the pinned renovate's own packageRules engine, so
// a second rule that ages or un-ages a datasource counts too.
//   golang-version: the `go` directive in test/go.mod and triage/rescan/go.mod
//     (gomod), third-party, dated by its datasource: it waits.
//   docker: the catalogue's own digests (same-day to the charts), the
//     hand-reviewed build layer, and the probe image PROBE_IMAGE (no release
//     timestamp; pinned by digest, reviewed at merge).
//   github-runners: versioned runners such as ubuntu-24.04 (no release
//     timestamp; pinned by version, reviewed at merge).
//   vulnerability alerts: Req 3.14, speed wins; renovate's forced default
//     minimumReleaseAge: null is left in place.
{
  const { applyPackageRules } = require("renovate/dist/util/package-rules/index.js");
  const AGED = ["github-tags", "github-releases", "npm", "pypi", "helm", "go", "golang-version"];
  const EXEMPT = ["docker", "github-runners"];
  const ageOf = async (datasource, depName, manager = "custom.regex", extra = []) =>
    (await applyPackageRules({ packageRules: [...config.packageRules, ...extra], depName, packageName: depName, manager, datasource, updateType: "minor" })).minimumReleaseAge;

  for (const [ds, depName, manager] of [
    ["github-tags", "valkey-io/valkey"],
    ["github-releases", "grafana/grafana"],
    ["npm", "renovate"],
    ["pypi", "yamllint"],
    ["helm", "cert-manager"],
    ["go", "sigs.k8s.io/e2e-framework", "gomod"],
    ["golang-version", "go", "gomod"],
  ]) {
    check(`release age: ${ds} (${depName}) waits 3 days`, (await ageOf(ds, depName, manager)) === "3 days", `${await ageOf(ds, depName, manager)}`);
  }
  for (const [what, ds, depName, manager] of [
    ["the catalogue's own image digest", "docker", "ghcr.io/mm-weber/dhc/valkey"],
    ["the build layer", "docker", "dhi.io/build"],
    ["the probe image PROBE_IMAGE", "docker", "ghcr.io/curl/curl-container/curl-multi"],
    ["a versioned runner", "github-runners", "ubuntu", "github-actions"],
  ]) {
    const a = await ageOf(ds, depName, manager);
    check(`release age: ${what} (${ds} ${depName}) is exempt`, a === undefined || a === null, `${a}`);
  }

  // Every datasource a manager here produces is on exactly one list: the
  // custom managers' templates, the `# renovate:` markers in the files they
  // read, and what the three enabled built-in managers extract from the
  // workflows, the go.mod files and test/renovate/package.json, the one file
  // npm may read (renovate's own extraction; their supportedDatasources is
  // wider, gitea-tags among it, than what this repository makes them produce).
  const { GlobalConfig } = require("renovate/dist/config/global.js");
  const used = new Set();
  for (const mgr of config.customManagers) if (mgr.datasourceTemplate) used.add(mgr.datasourceTemplate);
  const { execSync } = require("node:child_process");
  for (const f of execSync("git ls-files -z", { cwd: root }).toString().split("\0").filter(Boolean)) {
    if (!config.customManagers.some((mgr) => filePatternMatches(mgr, f))) continue;
    let text = "";
    try { text = read(f); } catch {}
    for (const m of text.matchAll(/#\s*renovate:\s*datasource=(\S+)/g)) used.add(m[1]);
  }
  for (const [m, filter] of [
    ["github-actions", (f) => /^\.github\/workflows\/[^/]+\.ya?ml$/.test(f)],
    ["gomod", (f) => /(^|\/)go\.mod$/.test(f)],
  ]) {
    check(`release age: ${m} is an enabled manager`, config.enabledManagers.includes(m));
    let mod;
    try {
      mod = require(`renovate/dist/modules/manager/${m}/index.js`);
    } catch (e) {
      check(`release age: renovate manager ${m} module loadable`, false, `${e.message}: path moved on a renovate major?`);
      continue;
    }
    // Since Renovate 45 github-actions looks for its lockfile under localDir.
    GlobalConfig.set({ localDir: root });
    try {
      for (const f of execSync("git ls-files -z", { cwd: root }).toString().split("\0").filter(Boolean).filter(filter)) {
        const res = await mod.extractPackageFile(read(f), f, {});
        for (const d of res?.deps ?? []) if (d.datasource && !d.skipReason) used.add(d.datasource);
      }
    } finally {
      GlobalConfig.reset();
    }
  }
  check("release age: npm is an enabled manager", config.enabledManagers.includes("npm"));
  {
    const { getConfig } = require("renovate/dist/config/defaults.js");
    const { mergeChildConfig, getManagerConfig } = require("renovate/dist/config/index.js");
    GlobalConfig.set({ localDir: root });
    try {
      const npmMgr = require("renovate/dist/modules/manager/npm/index.js");
      const files = await npmMgr.extractAllPackageFiles(getManagerConfig(mergeChildConfig(getConfig(), config), "npm"), ["test/renovate/package.json"]);
      for (const pf of files ?? []) for (const d of pf.deps ?? []) if (d.datasource && !d.skipReason) used.add(d.datasource);
    } catch (e) {
      check("release age: renovate npm extraction runs", false, e.message);
    } finally {
      GlobalConfig.reset();
    }
  }
  check("release age: golang-version is a datasource the config produces (gomod's go directive)", used.has("golang-version"), JSON.stringify([...used]));
  check("release age: github-runners is a datasource the config produces (github-actions runs-on)", used.has("github-runners"), JSON.stringify([...used]));
  const unlisted = [...used].filter((d) => !AGED.includes(d) && !EXEMPT.includes(d));
  check("release age: every datasource the config produces is aged or listed exempt", unlisted.length === 0, JSON.stringify(unlisted));
  const stale = [...AGED, ...EXEMPT].filter((d) => !used.has(d));
  check("release age: no listed datasource is one the config no longer produces", stale.length === 0, JSON.stringify(stale));
  for (const ds of EXEMPT) {
    const a = await ageOf(ds, "x");
    check(`release age: exempt datasource ${ds} carries no minimumReleaseAge`, a === undefined || a === null, `${a}`);
  }

  // Vulnerability alerts: renovate appends one rule per alert with
  // force: {...vulnerabilityAlerts} (init/vulnerability.js), whose default
  // carries minimumReleaseAge: null. Emulated here for a go module that the
  // age rule otherwise holds, so a config that ages alerts fails.
  const { getConfig } = require("renovate/dist/config/defaults.js");
  const { mergeChildConfig } = require("renovate/dist/config/utils.js");
  const alerts = mergeChildConfig(getConfig().vulnerabilityAlerts, config.vulnerabilityAlerts);
  check("release age: the config does not set an age for alert updates", !("minimumReleaseAge" in (config.vulnerabilityAlerts ?? {})), JSON.stringify(config.vulnerabilityAlerts));
  const alertRule = { matchDatasources: ["go"], matchPackageNames: ["go.opentelemetry.io/otel"], isVulnerabilityAlert: true, force: { ...alerts } };
  check("release age: without an alert, the go module waits 3 days", (await ageOf("go", "go.opentelemetry.io/otel", "gomod")) === "3 days");
  const alertAge = await ageOf("go", "go.opentelemetry.io/otel", "gomod", [alertRule]);
  check("release age: a vulnerability-alert update is exempt (Req 3.14)", alertAge === null || alertAge === undefined, `${alertAge}`);

  // The reasons are written where the rule is: the comment above the age
  // rule names each exemption and why.
  const src = read("renovate.json5");
  const at = src.indexOf('minimumReleaseAge: "3 days"');
  const ruleStart = src.lastIndexOf("{", at);
  const comment = src.slice(ruleStart, at).split("\n").filter((l) => /^\s*\/\//.test(l)).join(" ");
  for (const [what, re] of [
    ["golang-version joins the rule", /golang-version/],
    ["vulnerability alerts, Req 3.14", /vulnerability.alert[\s\S]*3\.14|3\.14[\s\S]*vulnerability.alert/i],
    ["the probe image", /probe image|PROBE_IMAGE/],
    ["github-runners", /github-runners/],
    ["no release timestamp, the reason for the probe image and runners", /release timestamp/i],
    ["the catalogue's own digests", /catalogue's own/],
    ["the build layer", /build layer/],
  ]) {
    check(`release age: the age rule's comment names ${what}`, re.test(comment));
  }
}

// --- upstream chart versions (Req 3.11; task 11.4) ---------------------------
// The three upstream charts are pinned in chart/<name>/chart.yaml. The manager
// must capture the chart name, the pinned version and, as the registryUrl, the
// chart repository: the helm datasource's default registry is a frozen decoy
// (independent review 1.8), so a lost registryUrl reports every chart up to
// date forever. hardened-app's own Chart.yaml is not an upstream pin.
//
// The pinned version is read out of the file rather than written here: the
// bump PR this manager opens changes that line, and a fixture carrying the
// old literal turned every chart bump red (#167, #168, 2026-09-08). What the
// fixture proves is that the manager captures exactly what the file pins and
// that the value has a version's shape, not which version it is today.
{
  check("charts: a tenth custom manager tracks the upstream chart versions", !!helmMgr && helmMgr.datasourceTemplate === "helm", JSON.stringify(helmMgr));
  const pinnedVersion = (text) => (text.match(/^\s*version:\s*"?([^\s"'#]+)/m) ?? [])[1];
  const isChartVersion = (v) => /^v?[0-9]+\.[0-9]+\.[0-9]+$/.test(v ?? "");
  for (const [file, name, registry] of [
    ["chart/cert-manager/chart.yaml", "cert-manager", "https://charts.jetstack.io"],
    ["chart/grafana/chart.yaml", "grafana", "https://grafana-community.github.io/helm-charts"],
    ["chart/valkey/chart.yaml", "valkey", "https://valkey-io.github.io/valkey-helm"],
  ]) {
    check(`charts: manager file pattern matches ${file}`, !!helmMgr && filePatternMatches(helmMgr, file));
    if (!shipped(`chart/${name}`, `charts: the pin of ${file}`)) continue;
    const text = read(file);
    const version = pinnedVersion(text);
    check(`charts: ${file} pins a semver chart version`, isChartVersion(version), `${version}`);
    const deps = helmMgr ? extract(helmMgr, text) : [];
    check(`charts: ${name} yields exactly one dep`, deps.length === 1, `${deps.length}`);
    const d = deps[0] ?? {};
    check(`charts: ${name} tracked by chart name`, d.depName === name, `${d.depName}`);
    check(`charts: ${name} pinned version captured as the file pins it (${version})`, d.currentValue === version, `${d.currentValue}`);
    check(`charts: ${name} repository captured as the registryUrl`, d.registryUrl === registry, `${d.registryUrl}`);
  }
  check("charts: hardened-app's own Chart.yaml is not captured (case differs, it is ours)", !!helmMgr && !filePatternMatches(helmMgr, "chart/hardened-app/Chart.yaml"));
  check("charts: a values file is not a chart pin", !!helmMgr && !filePatternMatches(helmMgr, "chart/grafana/config/values-hardened.yaml"));
}

// --- upstream chart archive digests (Req 4.1; review F15, option 2) ---------
// chart.yaml records the sha256 of the upstream chart archive beside its
// version, and a bump has to move both or the checked download fails. The
// helm datasource of the pinned Renovate returns each release's repository
// index digest as newDigest, and auto-replace swaps currentDigest for it, so
// the manager captures the sha256 line as currentDigest (comment lines between
// version and sha256 allowed). Values are read out of each file, never written
// here, for the reason the block above gives (#167, #168).
{
  const pinnedVersion = (text) => (text.match(/^\s*version:\s*"?([^\s"'#]+)/m) ?? [])[1];
  const pinnedDigest = (text) => (text.match(/^\s*sha256:\s*"?([a-f0-9]{64})\b/m) ?? [])[1];
  // Every chart directory whose chart.yaml carries an upstream block, found
  // rather than listed, so a fourth upstream chart is covered when it lands.
  const upstreamCharts = readdirSync(join(root, "chart"), { withFileTypes: true })
    .filter((e) => e.isDirectory())
    .map((e) => `chart/${e.name}/chart.yaml`)
    .filter((f) => existsSync(join(root, f)) && /^upstream:/m.test(read(f)));
  // Exactly the shipped upstream charts that are in this tree, three in the full one.
  const wantCharts = ["cert-manager", "grafana", "valkey"]
    .filter((n) => shipped(`chart/${n}`, `chart digests: chart/${n}/chart.yaml`))
    .map((n) => `chart/${n}/chart.yaml`);
  check(`chart digests: the upstream charts of this tree are found (${wantCharts.length})`, JSON.stringify([...upstreamCharts].sort()) === JSON.stringify(wantCharts), JSON.stringify(upstreamCharts));
  for (const file of upstreamCharts) {
    const text = read(file);
    const version = pinnedVersion(text);
    const digest = pinnedDigest(text);
    check(`chart digests: ${file} records a sha256 of 64 hex digits`, !!digest, `${digest}`);
    const deps = helmMgr ? extract(helmMgr, text) : [];
    check(`chart digests: ${file} yields exactly one dep`, deps.length === 1, `${deps.length}`);
    const d = deps[0] ?? {};
    check(`chart digests: ${file} currentValue is the pinned version (${version})`, d.currentValue === version, `${d.currentValue}`);
    check(`chart digests: ${file} currentDigest is the recorded sha256`, !!digest && d.currentDigest === digest, `${d.currentDigest}`);
  }

  // The faults below go into an example of their own, in the shape of a
  // shipped chart.yaml, captured whole before anything is changed in it.
  const example = [
    "# Pinned upstream chart.",
    "upstream:",
    "  name: example",
    "  repository: https://charts.example.org",
    "  version: 1.2.3",
    "  # archive sha256, equal to the repository index digest",
    `  sha256: ${"0123456789abcdef".repeat(4)}`,
    "deploys:",
    "  - example",
    "",
  ].join("\n");
  const whole = helmMgr ? extract(helmMgr, example) : [];
  check(
    "chart digests: the unchanged fixture is captured with version and sha256",
    whole.length === 1 && whole[0].currentValue === "1.2.3" && whole[0].currentDigest === "0123456789abcdef".repeat(4),
    JSON.stringify(whole),
  );

  // The sha256 line directly under version (no comment between) is read too.
  const noComment = example.replace(/^[ \t]*#[^\n]*\n(?=[ \t]*sha256:)/m, "");
  check("chart digests: fixture drops the comment above sha256", noComment !== example);
  const nc = helmMgr ? extract(helmMgr, noComment) : [];
  check(
    "chart digests: sha256 right under version is captured",
    nc.length === 1 && nc[0].currentValue === pinnedVersion(example) && nc[0].currentDigest === pinnedDigest(example),
    JSON.stringify(nc),
  );

  // A chart.yaml without a sha256 line is not a pin this manager can keep
  // whole (version moved, checksum left behind), so it yields no match.
  const noDigest = example.replace(/^[ \t]*sha256:[^\n]*\n/m, "");
  check("chart digests: fixture drops the sha256 line", noDigest !== example);
  const nd = helmMgr ? extract(helmMgr, noDigest) : [];
  check("chart digests: a chart.yaml without a sha256 line yields no match", nd.length === 0, JSON.stringify(nd));

  // Only comment lines may stand between version and sha256: any other line
  // there means the sha256 is not this pin's, so the chart.yaml yields no match.
  const interloper = example.replace(/^([ \t]*sha256:)/m, "  note: between\n$1");
  check("chart digests: fixture puts a non-comment line above sha256", interloper !== example);
  const il = helmMgr ? extract(helmMgr, interloper) : [];
  check("chart digests: a non-comment line between version and sha256 yields no match", il.length === 0, JSON.stringify(il));

  // A sha256 one digit short is not a sha256: no currentDigest is captured.
  const short = example.replace(/^([ \t]*sha256:\s*"?)([a-f0-9]{64})/m, (_, p, h) => p + h.slice(0, 63));
  check("chart digests: fixture shortens the sha256 to 63 digits", short !== example);
  const sh = helmMgr ? extract(helmMgr, short) : [];
  check("chart digests: a 63-character sha256 yields no currentDigest match", sh.every((d) => !d.currentDigest), JSON.stringify(sh));
}

// --- scanner pins (Req 7.5, 7.6) --------------------------------------------
// The gate's own trivy and grype are pinned by version + sha256. If this manager
// silently stops matching, nothing bumps them, and a stale scanner reports fewer
// findings without ever reporting that it is stale — a green gate that means
// less than it did last month. That is the exact silent failure Req 7.6 exists
// to prevent, which is why the pin format is asserted here as well as in
// scripts/install-scanners_test.sh.
{
  const pins = extract(scannerMgr, read("scripts/install-scanners.sh"));
  check("scanner: yields exactly two deps", pins.length === 2, `${pins.length}`);

  for (const [tool, depName] of [
    ["trivy", "aquasecurity/trivy"],
    ["grype", "anchore/grype"],
  ]) {
    const dep = pins.find((d) => d.depName === depName);
    check(`scanner: ${tool} is tracked as ${depName}`, !!dep);
    check(
      `scanner: ${tool} resolves against github-releases`,
      dep?.datasource === "github-releases",
      dep?.datasource,
    );
    check(
      `scanner: ${tool} pin is bare semver (no v prefix)`,
      /^\d+\.\d+\.\d+$/.test(dep?.currentValue ?? ""),
      dep?.currentValue,
    );
  }

  // Upstream tags are v-prefixed and our pins are bare, so extractVersion has to
  // bridge them. Get this wrong and Renovate compares "v0.73.0" against "0.72.0"
  // as strings and either never bumps or bumps to a value the script cannot use.
  const ev = new RegExp(scannerMgr.extractVersionTemplate);
  check(
    "scanner: extractVersion strips the v prefix",
    ev.exec("v0.72.0")?.groups?.version === "0.72.0",
  );
  check("scanner: extractVersion rejects an unprefixed tag", ev.exec("0.72.0") === null);
}

// --- tool pins: kind + kyverno via the same manager (Req 7.5, 7.6) -----------
// install-tool.sh carries the same pin-block shape as install-scanners.sh and
// the same manager reads both files — kyverno is the Req 4.6 policy engine, so
// a pin nobody bumps silently stops gaining checks while every gate stays
// green (issue #55).
{
  for (const [file, tools] of [
    ["scripts/install-scanners.sh", ["trivy", "grype"]],
    ["scripts/install-tool.sh", ["kind", "kyverno"]],
  ]) {
    check(
      `tool pins: manager file pattern matches ${file}`,
      filePatternMatches(scannerMgr, file),
      JSON.stringify(scannerMgr.managerFilePatterns),
    );
  }

  const pins = extract(scannerMgr, read("scripts/install-tool.sh"));
  // Every pinned tool, counted: a pin the manager does not see is a pin nobody
  // bumps, and a stale tool fails silently (Req 7.6). syft joined with the
  // release arm's per-manifest SBOMs (task 9.1), crane with the rescan's
  // enumeration (9.3), vexctl with the rescan's re-attestation merge (10.3),
  // tag enumeration (task 9.3), cosign with review D4 (it arrived through an
  // installer action with a version and no checksum, and no manager matched
  // its line; register row P1), lychee with validate's link check (Req 9.20).
  check("tool pins: install-tool.sh yields exactly nine deps", pins.length === 9, `${pins.length}`);

  // kyverno/kyverno is pinned once, KYVERNO_VERSION (1.20.0 today). From
  // track kyverno-policy-kinds_20261209's phase 2 to its phase 6 a second pin,
  // KYVERNO_NEXT_VERSION, held 1.20.0 beside a 1.19 pin; phase 6 moved the pin
  // and took the second one out (task 22.7). The find() below sees only the
  // first kyverno dep, so a second pin back in the file would pass it unseen:
  // the manager's kyverno deps must be exactly the one assignment line's value.
  // Read from the file, not written here, so a bump does not break this check.
  {
    const src = read("scripts/install-tool.sh");
    const want = [new RegExp(`^KYVERNO_VERSION="([^"]+)"`, "m").exec(src)?.[1]];
    const got = pins.filter((d) => d.depName === "kyverno/kyverno").map((d) => d.currentValue);
    check(
      `tool pins: kyverno is pinned once, from its own line (KYVERNO_VERSION ${want[0]})`,
      want.every(Boolean) && JSON.stringify(got) === JSON.stringify(want),
      JSON.stringify({ want, got }),
    );
  }

  for (const [tool, depName] of [
    ["kind", "kubernetes-sigs/kind"],
    ["kyverno", "kyverno/kyverno"],
    ["helm", "helm/helm"],
    ["ct", "helm/chart-testing"],
    ["syft", "anchore/syft"],
    ["crane", "google/go-containerregistry"],
    ["vexctl", "openvex/vexctl"],
    ["cosign", "sigstore/cosign"],
    ["lychee", "lycheeverse/lychee"],
  ]) {
    const dep = pins.find((d) => d.depName === depName);
    check(`tool pins: ${tool} is tracked as ${depName}`, !!dep);
    check(
      `tool pins: ${tool} resolves against github-releases`,
      dep?.datasource === "github-releases",
      dep?.datasource,
    );
    // Bare, like trivy/grype, so the shared extractVersionTemplate bridges the
    // v-prefixed upstream tags — both projects tag vX.Y.Z.
    check(
      `tool pins: ${tool} pin is bare semver (no v prefix)`,
      /^\d+\.\d+\.\d+$/.test(dep?.currentValue ?? ""),
      dep?.currentValue,
    );
  }
}

// --- lychee's release tags: extractVersion per dependency (Req 7.6) ---------
// lycheeverse/lychee publishes three kinds of release: lychee-vX.Y.Z (the
// command-line tool, the one install-tool.sh pins), lychee-lib-vX.Y.Z (the
// library, same version numbers, different releases) and nightly (a
// prerelease). The pin-script manager's shared extractVersionTemplate wants
// vX.Y.Z, which no lychee tag is, so Renovate would see no versions at all and
// never offer a bump, without a word. The extractVersion that applies to a
// dependency is computed the way Renovate computes it: the manager's template,
// then every packageRule that matches the dependency (Renovate's own matcher)
// may override it. Asserted on real tag strings, for lychee and for every
// other tool of both pin scripts, which must keep today's behaviour.
{
  const { applyPackageRules } = require("renovate/dist/util/package-rules/index.js");
  const extractVersionFor = async (depName) =>
    (await applyPackageRules({
      extractVersion: scannerMgr.extractVersionTemplate,
      packageRules: config.packageRules,
      depName,
      packageName: depName,
      manager: "custom.regex",
      datasource: "github-releases",
    })).extractVersion;
  const versionOf = (ev, tag) => (ev ? new RegExp(ev).exec(tag)?.groups?.version ?? null : null);

  const lychee = "lycheeverse/lychee";
  const ev = await extractVersionFor(lychee);
  check("lychee tags: the command-line release lychee-v0.25.0 yields 0.25.0", versionOf(ev, "lychee-v0.25.0") === "0.25.0", `extractVersion=${ev}`);
  // The release kinds lychee publishes, then near misses of the one we want
  // (prefix without its dash or its v): only the exact lychee-v shape counts.
  for (const tag of ["lychee-lib-v0.25.0", "nightly", "v0.25.0", "0.25.0", "lychee-0.25.0", "lycheev0.25.0"]) {
    check(`lychee tags: ${tag} yields no version`, versionOf(ev, tag) === null, `extractVersion=${ev} gives ${versionOf(ev, tag)}`);
  }

  const others = ["scripts/install-scanners.sh", "scripts/install-tool.sh"]
    .flatMap((f) => extract(scannerMgr, read(f)))
    .map((d) => d.depName)
    .filter((n) => n !== lychee);
  check("lychee tags: the other pin-script tools are all seen (two scanners, eight tools)", others.length === 10, JSON.stringify(others));
  for (const depName of others) {
    const own = await extractVersionFor(depName);
    check(
      `lychee tags: ${depName} keeps its extractVersion (v0.72.0 gives 0.72.0, lychee-v0.72.0 gives nothing)`,
      versionOf(own, "v0.72.0") === "0.72.0" && versionOf(own, "lychee-v0.72.0") === null,
      `extractVersion=${own}`,
    );
  }
}

// --- workflow env pins: govulncheck + renovate/json5 (Req 7.5, 7.6) ----------
// The pins whose checksum control lives outside this repo (Go sumdb, npm
// registry integrity) sit as env vars in the workflows themselves, under the
// same `# renovate:` comment convention in YAML assignment form (issue #63
// recorded the pins; this manager is what keeps them from staling, issue #55).
{
  for (const wf of ["build.yml", "validate.yml"]) {
    check(
      `workflow pins: file pattern matches .github/workflows/${wf}`,
      filePatternMatches(workflowMgr, `.github/workflows/${wf}`),
      JSON.stringify(workflowMgr.managerFilePatterns),
    );
  }

  const build = extract(workflowMgr, read(".github/workflows/build.yml"));
  {
    const d = dep(build, { datasource: "go", depName: "golang.org/x/vuln" });
    // v-prefixed, matching the go datasource's native version format — this
    // manager deliberately has no extractVersionTemplate to bridge anything.
    check(
      "workflow pins: govulncheck → go golang.org/x/vuln, v-prefixed",
      !!d && /^v\d+\.\d+\.\d+$/.test(d.currentValue ?? ""),
      JSON.stringify(build),
    );
  }
  // Three steps of build.yml install govulncheck: the release job's step
  // "govulncheck reachability" and the read of a published manifest in the
  // jobs function-read-amd64 and function-read-arm64 (Req 6.73). GitHub reads
  // a step's env as written, so each carries the pin under its own marker.
  // One dependency name in one file: Renovate moves the three in one pull
  // request, and a hand edit that moves one of them alone fails here.
  check(
    "workflow pins: build.yml yields exactly three deps, each go golang.org/x/vuln",
    build.length === 3 && build.every((d) => d.datasource === "go" && d.depName === "golang.org/x/vuln"),
    JSON.stringify(build),
  );
  check(
    "workflow pins: the govulncheck pins of build.yml carry one and the same version",
    new Set(build.map((d) => d.currentValue)).size === 1,
    JSON.stringify(build.map((d) => d.currentValue)),
  );
  check("workflow pins: no cosign-release key remains for this manager to miss (D4)", !/^\s+cosign-release:/m.test(read(".github/workflows/build.yml")) && !/^\s+cosign-release:/m.test(read(".github/workflows/rescan.yml")));

  // renovate and json5 are pinned once, in test/renovate/package.json, which
  // the npm manager reads (review F29; the pin rules section below), so
  // validate.yml has no env pin of its own left.
  const validate = extract(workflowMgr, read(".github/workflows/validate.yml"));
  check(
    "workflow pins: validate.yml yields no env pin (renovate and json5 live in test/renovate/package.json)",
    validate.length === 0,
    JSON.stringify(validate),
  );

  // The other direction: env vars without a marker comment stay invisible.
  // e2e.yml is all unmarked env (CLUSTER, PROBE_IMAGE, …) now that the kind
  // pin lives in install-tool.sh.
  const e2e = extract(workflowMgr, read(".github/workflows/e2e.yml"));
  check("workflow pins: unmarked workflow env is ignored", e2e.length === 0, JSON.stringify(e2e));
}

// --- chart image pins: the values files the charts deploy with (Req 4.2, 7.6) --
// A definition bump publishes a new image, but until task 8.7 nothing read
// chart/, so the deployed pins silently fell behind what the catalogue
// publishes (issue #64: cert-manager a version behind, grafana two, valkey and
// hardened-app behind on digest alone). Two spellings, one manager each:
// repository/tag/digest on separate keys (cert-manager ×3, hardened-app) and
// tag@digest in one value under registry/repository (grafana, valkey — the
// grafana chart strips the @sha… suffix for its version label itself, which is
// why the awkward bare-hex `sha:` field could be retired).
{
  const isChartTag = (v) => /^\d+\.\d+\.\d+-alpine\d+\.\d+(-[a-z0-9]+)?$/.test(v ?? "");

  for (const [mgr, name, file] of [
    [chartDigestMgr, "digest-keyed", "chart/cert-manager/config/values-hardened.yaml"],
    [chartDigestMgr, "digest-keyed", "chart/hardened-app/values.yaml"],
    [chartTagMgr, "tag@digest", "chart/grafana/config/values-hardened.yaml"],
    [chartTagMgr, "tag@digest", "chart/valkey/config/values-hardened.yaml"],
  ]) {
    check(
      `chart pins: ${name} manager file pattern matches ${file}`,
      !!mgr && filePatternMatches(mgr, file),
      mgr && JSON.stringify(mgr.managerFilePatterns),
    );
  }

  // cert-manager: all three images, tracked with tag AND digest so both a
  // version bump and a same-tag rebuild (digest drift) reach the chart.
  if (shipped("chart/cert-manager", "chart pins: cert-manager")) {
    const cm = chartDigestMgr ? extract(chartDigestMgr, read("chart/cert-manager/config/values-hardened.yaml")) : [];
    check("chart pins: cert-manager yields exactly three deps", cm.length === 3, `${cm.length}`);
    for (const role of ["controller", "webhook", "cainjector"]) {
      const d = dep(cm, { datasource: "docker", depName: `ghcr.io/mm-weber/dhc/cert-manager-${role}` });
      check(
        `chart pins: cert-manager-${role} tracked with tag + digest`,
        !!d && isChartTag(d.currentValue) && is64(d.currentDigest),
        JSON.stringify(cm),
      );
    }
  }

  // hardened-app: the owned chart's baked-in values carry the same spelling.
  if (shipped("chart/hardened-app", "chart pins: hardened-app")) {
    const ha = chartDigestMgr ? extract(chartDigestMgr, read("chart/hardened-app/values.yaml")) : [];
    const d = dep(ha, { datasource: "docker", depName: "ghcr.io/mm-weber/dhc/hardened-app" });
    check(
      "chart pins: hardened-app tracked with tag + digest",
      !!d && isChartTag(d.currentValue) && is64(d.currentDigest),
      JSON.stringify(ha),
    );
    check("chart pins: hardened-app yields exactly one dep", ha.length === 1, `${ha.length}`);
  }

  // grafana + valkey: registry/repository on separate keys, digest riding on
  // the tag. depName is composed from both keys by template.
  for (const [name, file, compat] of [
    ["grafana", "chart/grafana/config/values-hardened.yaml", ""],
    ["valkey", "chart/valkey/config/values-hardened.yaml", "-compat"],
  ]) {
    if (!shipped(`chart/${name}`, `chart pins: ${name}`)) continue;
    const deps = chartTagMgr ? extract(chartTagMgr, read(file)) : [];
    const d = deps[0];
    check(
      `chart pins: ${name} tag@digest tracked with tag + digest`,
      !!d && d.datasource === "docker" && isChartTag(d.currentValue) && is64(d.currentDigest),
      JSON.stringify(deps),
    );
    check(
      `chart pins: ${name} depName composed as ghcr.io/mm-weber/dhc/${name}`,
      !!chartTagMgr &&
        chartTagMgr.depNameTemplate === "{{{registry}}}/{{{repository}}}" &&
        d?.registry === "ghcr.io" &&
        d?.repository === `mm-weber/dhc/${name}`,
      JSON.stringify({ template: chartTagMgr?.depNameTemplate, dep: d }),
    );
    check(
      `chart pins: ${name} pin keeps its compatibility suffix${compat && ` (${compat})`}`,
      !!d && (d.currentValue ?? "").endsWith(`-alpine3.23${compat}`),
      d?.currentValue,
    );
    check(`chart pins: ${name} yields exactly one dep`, deps.length === 1, `${deps.length}`);
  }

  // The other direction: neither chart manager may read image definitions
  // (the docker manager owns those), and the digest-keyed manager must not
  // double-capture the tag@digest files or vice versa.
  for (const mgr of [chartDigestMgr, chartTagMgr]) {
    check(
      "chart pins: managers do not read image definitions",
      !!mgr && !filePatternMatches(mgr, "image/grafana/image.yaml"),
      mgr && JSON.stringify(mgr.managerFilePatterns),
    );
  }
  if (shipped("chart/grafana", "chart pins: digest-keyed manager ignores tag@digest files")) {
    check(
      "chart pins: digest-keyed manager ignores tag@digest files",
      chartDigestMgr && extract(chartDigestMgr, read("chart/grafana/config/values-hardened.yaml")).length === 0,
      chartDigestMgr && JSON.stringify(extract(chartDigestMgr, read("chart/grafana/config/values-hardened.yaml"))),
    );
  }
  if (shipped("chart/cert-manager", "chart pins: tag@digest manager ignores digest-keyed files")) {
    check(
      "chart pins: tag@digest manager ignores digest-keyed files",
      chartTagMgr && extract(chartTagMgr, read("chart/cert-manager/config/values-hardened.yaml")).length === 0,
      chartTagMgr && JSON.stringify(extract(chartTagMgr, read("chart/cert-manager/config/values-hardened.yaml"))),
    );
  }
}

// --- CI python pins: the hash-verified requirements file (Req 7.5, 7.6) ------
// yamllint is the Req 7.2 gate, yamale serves ct lint, pyyaml/pathspec are
// their pinned transitive deps (issue #74). The manager bumps versions only;
// the --hash set stays behind for a human, so extraction losing a dep means
// that pin silently stales — the exact failure this file exists to catch.
{
  check(
    "pip pins: manager file pattern matches .github/requirements-ci.txt",
    !!pipMgr && filePatternMatches(pipMgr, ".github/requirements-ci.txt"),
    pipMgr && JSON.stringify(pipMgr.managerFilePatterns),
  );

  const pip = pipMgr ? extract(pipMgr, read(".github/requirements-ci.txt")) : [];
  check("pip pins: requirements-ci.txt yields exactly four deps", pip.length === 4, `${pip.length}`);
  for (const name of ["yamllint", "yamale", "pathspec", "pyyaml"]) {
    const d = dep(pip, { datasource: "pypi", depName: name });
    check(
      `pip pins: ${name} → pypi, bare PEP 440 pin`,
      !!d && /^\d+(\.\d+)+$/.test(d.currentValue ?? ""),
      JSON.stringify(pip),
    );
  }

  // The other direction: the --hash continuation lines must contribute no
  // deps of their own, and the manager reads nothing but the requirements
  // file (the pin scripts and workflows have their own managers above).
  check(
    "pip pins: hash lines add no phantom deps",
    pip.every((d) => d.depName && !d.depName.startsWith("--")),
    JSON.stringify(pip),
  );
  for (const other of ["scripts/install-tool.sh", ".github/workflows/validate.yml"]) {
    check(
      `pip pins: manager does not read ${other}`,
      !!pipMgr && !filePatternMatches(pipMgr, other),
      pipMgr && JSON.stringify(pipMgr.managerFilePatterns),
    );
  }
}

// --- Renovate writes no checksum of a pinned tool or package (Req 7.35) ------
// A person records the sha256 of a pinned tool and the hashes of a Python
// package (register row M1): a checksum the bot recomputes is whatever the
// publisher serves at that moment. Renovate rewrites only the text a manager
// matched, so a manager whose match holds no checksum cannot change one. That
// text is read through the pinned Renovate's own file match and regex manager,
// for every manager, one added later included. The other two ways to a new
// checksum are a built-in manager that rewrites hashes (pip_requirements) and
// a task on the update's branch, as when refresh-grafana.sh ran on kyverno's
// (2026-09-02). Each rule is also run on a wrong config, the fixture
// checksum-writers.json5, and has to name what is wrong there.
{
  const fm = require("renovate/dist/workers/repository/extract/file-match.js");
  const regexMgr = require("renovate/dist/modules/manager/custom/regex/index.js");
  const { applyPackageRules } = require("renovate/dist/util/package-rules/index.js");
  const wrong = JSON5.parse(read("test/renovate/fixtures/checksum-writers.json5"));
  const pinFiles = ["scripts/install-tool.sh", "scripts/install-scanners.sh", ".github/requirements-ci.txt"];

  // Every dependency a config's managers read from the three pin files, each
  // with replaceString, the text Renovate may rewrite.
  const pinsOf = async (cfg) => {
    const out = [];
    for (const [i, mgr] of cfg.customManagers.entries()) {
      for (const file of fm.getMatchingFiles({ managerFilePatterns: mgr.managerFilePatterns }, pinFiles)) {
        for (const d of (await regexMgr.extractPackageFile(read(file), file, mgr))?.deps ?? []) out.push({ ...d, file, manager: `customManagers[${i}]` });
      }
    }
    return out;
  };
  const holdsChecksum = (d) => /_SHA256=|--hash|[a-f0-9]{64}/.test(JSON.stringify(d));
  const checksumWriters = (pins) => pins.filter(holdsChecksum).map((d) => `${d.manager} reaches the checksum of ${d.depName} in ${d.file}`);

  const pins = await pinsOf(config);
  const pinned = pinFiles.flatMap((f) => read(f).match(/^\w+_SHA256="[a-f0-9]{64}"|^[A-Za-z0-9._-]+==/gm) ?? []);
  check("no checksum: every pin of the three files is read, once", pins.length > 0 && pins.length === pinned.length, `${pins.length} read, ${pinned.length} pinned`);
  check("no checksum: no manager's match holds a checksum of a pinned tool or package (Req 7.35)", checksumWriters(pins).length === 0, checksumWriters(pins).join("; "));
  const caught = checksumWriters(await pinsOf(wrong));
  for (const want of ["customManagers[0] reaches the checksum of helm/helm in scripts/install-tool.sh", "customManagers[1] reaches the checksum of pyyaml in .github/requirements-ci.txt"]) {
    check(`no checksum: control, the wrong config is caught: ${want}`, caught.includes(want), JSON.stringify(caught));
  }

  // A built-in manager beyond these four fails here until someone has looked
  // at what it writes. npm rewrites the validator's own lockfile and reads
  // none of the three pin files.
  const reviewed = ["custom.regex", "github-actions", "gomod", "npm"];
  const unreviewed = (cfg) => (cfg.enabledManagers ?? ["every manager"]).filter((m) => !reviewed.includes(m));
  check("no checksum: no manager is enabled beyond the four reviewed (Req 7.35)", unreviewed(config).length === 0, unreviewed(config).join(", "));
  check("no checksum: control, pip_requirements enabled is caught", JSON.stringify(unreviewed(wrong)) === JSON.stringify(["pip_requirements"]), JSON.stringify(unreviewed(wrong)));

  const tasksOn = async (cfg) => {
    const out = [];
    for (const { depName, datasource, file } of pins) {
      for (const updateType of ["major", "minor", "patch"]) {
        const { postUpgradeTasks } = await applyPackageRules({ postUpgradeTasks: cfg.postUpgradeTasks, packageRules: cfg.packageRules, manager: "custom.regex", datasource, depName, packageName: depName, packageFile: file, updateType });
        for (const c of postUpgradeTasks?.commands ?? []) out.push(`${depName} ${updateType}: ${c}`);
      }
    }
    return out;
  };
  const tasks = await tasksOn(config);
  check("no checksum: no task runs on the branch of a pinned tool or package (Req 7.35)", tasks.length === 0, tasks.join("; "));
  const wrongTasks = await tasksOn(wrong);
  check("no checksum: control, a task keyed on the datasource is caught on kyverno's branch", wrongTasks.includes("kyverno/kyverno patch: scripts/refresh-grafana.sh {{{packageFileDir}}}"), JSON.stringify(wrongTasks));
}

// --- go/bump security pins inside definitions (Req 7.6; LOG 2026-09-02) ----
// The between-releases CVE patch lane: a module bumped in the frontend fetch
// phase is a real pin, and a pin the manager does not see is a pin nobody
// retires when upstream catches up. The capture is proven on a fixture in the
// definition's own shape (the x/crypto and grpc instance, retired with 1.21.2,
// LOG 2026-09-18), and the live definitions are held to exactly what the LOG
// says they carry: since 2026-10-12 one marked pin each, golang.org/x/net
// v0.60.0 (CVE-2026-78669), since 2026-11-09 go-jose on the controller too,
// since 2026-12-14 a further one each, github.com/go-openapi/swag/yamlutils
// v0.27.1 (CVE-2026-85280, LOG 2026-12-14), and nothing else. A step that
// comes back has to come back with its marker, and a step that is dropped has
// to take it along.
{
  const fixture = [
    "      pipeline:",
    "        - name: bump x/crypto (CVE-0000-0000)",
    "          uses: go/bump@v2",
    "          with:",
    "            deps:",
    "              # renovate: datasource=go depName=golang.org/x/crypto",
    "              - golang.org/x/crypto@v0.57.0",
    "              # renovate: datasource=go depName=google.golang.org/grpc",
    "              - google.golang.org/grpc@v1.83.2",
    "            download: true",
    "",
  ].join("\n");
  const deps = extract(goBumpMgr, fixture);
  check(
    "go-bump pins: a marked module in a go/bump deps list is tracked via the go datasource",
    has(deps, { depName: "golang.org/x/crypto", datasource: "go" }),
    JSON.stringify(deps),
  );
  check(
    "go-bump pins: the captured value is the v-prefixed module version",
    dep(deps, { depName: "golang.org/x/crypto" })?.currentValue === "v0.57.0",
    JSON.stringify(deps),
  );
  check(
    "go-bump pins: every marked module in the list is captured",
    has(deps, { depName: "google.golang.org/grpc", datasource: "go" }),
    JSON.stringify(deps),
  );
  // A fix-lane floor is the lowest version a go/bump pin allows under minimal
  // version selection: the one that fixes the finding (M10, docs/CONVENTIONS.md).
  // Renovate keeps raising it, so the comparison is asserted, not an equality.
  const atLeast = (got, floor) => {
    // "v4.1.6" -> [4, 1, 6]; anything else is not a version we can compare.
    const parts = (v) => {
      const s = String(v ?? "");
      return /^v?\d+(\.\d+)*$/.test(s) ? s.replace(/^v/, "").split(".").map(Number) : null;
    };
    const [g, f] = [parts(got), parts(floor)];
    if (!g || !f) return false;
    for (let i = 0; i < Math.max(g.length, f.length); i++) {
      const d = (g[i] ?? 0) - (f[i] ?? 0);
      if (d !== 0) return d > 0;
    }
    return true;
  };
  check(
    "go-bump pins: a floor holds at or above its fixing version and refuses anything below it",
    atLeast("v4.1.9", "v4.1.6") &&
      atLeast("v4.1.6", "v4.1.6") &&
      !atLeast("v4.1.5", "v4.1.6") &&
      !atLeast("v4.0.9", "v4.1.6") &&
      atLeast("v0.62.0", "v0.60.0") &&
      !atLeast("v0.58.0", "v0.60.0") &&
      !atLeast(undefined, "v4.1.6"),
    JSON.stringify(["v4.1.9", "v4.1.6", "v4.1.5", "v4.0.9"].map((v) => atLeast(v, "v4.1.6"))),
  );
  for (const role of ["controller", "webhook", "cainjector"]) {
    if (!shipped(`image/cert-manager-${role}`, `go-bump pins: cert-manager-${role}`)) continue;
    const live = extract(goBumpMgr, read(`image/cert-manager-${role}/image.yaml`));
    check(
      `go-bump pins: cert-manager-${role} carries the x/net pin of 2026-10-12 (CVE-2026-78669, CVE-2026-78661) at or above its floor of v0.62.0, the version fixing CVE-2026-78661, tracked via the go datasource`,
      has(live, { depName: "golang.org/x/net", datasource: "go" }) &&
        atLeast(dep(live, { depName: "golang.org/x/net" })?.currentValue, "v0.62.0"),
      JSON.stringify(live),
    );
    check(
      `go-bump pins: cert-manager-${role} carries the yamlutils pin of 2026-12-14 (CVE-2026-85280) at or above its floor of v0.27.1, the version fixing that finding, tracked via the go datasource`,
      has(live, { depName: "github.com/go-openapi/swag/yamlutils", datasource: "go" }) &&
        atLeast(dep(live, { depName: "github.com/go-openapi/swag/yamlutils" })?.currentValue, "v0.27.1"),
      JSON.stringify(live),
    );
    // The controller gained a second pin on 2026-11-09, go-jose v4.1.6 for
    // CVE-2026-116587 (LOG 2026-11-09), and yamlutils is its third; the other
    // two roles carry the x/net and yamlutils pins (LOG 2026-12-14), x/crypto
    // and grpc having gone with 1.21.2 (LOG 2026-09-18).
    if (role === "controller") {
      check(
        `go-bump pins: cert-manager-${role} carries the go-jose pin of 2026-11-09 (CVE-2026-116587) at or above its floor of v4.1.6, the version fixing that finding, and beside it the x/net and yamlutils pins only (three in all, LOG 2026-12-14)`,
        live.length === 3 &&
          atLeast(dep(live, { depName: "github.com/go-jose/go-jose/v4" })?.currentValue, "v4.1.6") &&
          dep(live, { depName: "github.com/go-jose/go-jose/v4" })?.datasource === "go",
        JSON.stringify(live),
      );
    } else {
      check(
        `go-bump pins: cert-manager-${role} carries those two pins and no other (LOG 2026-12-14; x/crypto and grpc went with 1.21.2, LOG 2026-09-18)`,
        live.length === 2,
        JSON.stringify(live),
      );
    }
  }
  check(
    "go-bump pins: manager reads definition files",
    filePatternMatches(goBumpMgr, "image/cert-manager-controller/image.yaml"),
  );
  if (shipped("image/grafana", "go-bump pins: nothing hides in the repackage archetype (grafana)")) {
    check(
      "go-bump pins: nothing hides in the repackage archetype (grafana)",
      extract(goBumpMgr, read("image/grafana/image.yaml")).length === 0,
      JSON.stringify(extract(goBumpMgr, read("image/grafana/image.yaml"))),
    );
  }
}

// --- the tracking scope (task 14.2; Req 1.14, 3.2, 3.11) --------------------
// Renovate cannot read catalogue-policy.yaml, so scripts/render-tracking.sh
// renders the active set into the delimited ignorePaths block. Three things
// are worth proving here: the committed block matches the active set, a
// deactivation renders the paths one expects, and Renovate's OWN file filter
// (the function the extract phase runs before any manager reads a file)
// drops every package file under them.
{
  const { spawnSync } = require("node:child_process");
  const { mkdtempSync, mkdirSync, cpSync, writeFileSync, rmSync } = require("node:fs");
  const { tmpdir } = require("node:os");
  const YAML = require("yaml");
  check("tracking scope: the committed block is an ignorePaths array", Array.isArray(config.ignorePaths), JSON.stringify(config.ignorePaths));
  const chk = spawnSync(join(root, "scripts/render-tracking.sh"), ["--check", root], { encoding: "utf8" });
  check("tracking scope: the committed block matches the active set (render-tracking --check)", chk.status === 0, `${chk.stdout}${chk.stderr}`);
  // What the block must hold, worked out here from the policy file and the
  // charts' deploys lists: every switched-off definition and every chart that
  // deploys only such ones, so nothing while all are active, as in the
  // reference instance since 2026-11-10 (triage/LOG.md).
  const active = YAML.parse(read("catalogue-policy.yaml")).active_set ?? [];
  const charts = readdirSync(join(root, "chart")).filter((c) => existsSync(join(root, "chart", c, "chart.yaml")));
  const off = [
    ...definitions.filter((n) => !active.includes(n)).map((n) => `image/${n}/**`),
    ...charts.filter((c) => !(YAML.parse(read(`chart/${c}/chart.yaml`)).deploys ?? []).some((n) => active.includes(n))).map((c) => `chart/${c}/**`),
  ];
  check("tracking scope: the active set names definitions of this tree", active.length > 0 && active.every((n) => definitions.includes(n)), JSON.stringify(active));
  check(
    `tracking scope: the ignored paths are those of the switched-off definitions and no other (${off.length})`,
    JSON.stringify([...(config.ignorePaths ?? [])].sort()) === JSON.stringify([...off].sort()),
    JSON.stringify({ got: config.ignorePaths, want: off }),
  );

  // The rendering case brings its own switched-off definition and chart, and
  // an active set of every definition the tree holds.
  const sb = mkdtempSync(join(tmpdir(), "dhc-tracking-"));
  for (const d of ["image", "chart"]) cpSync(join(root, d), join(sb, d), { recursive: true });
  cpSync(join(root, "renovate.json5"), join(sb, "renovate.json5"));
  check("tracking scope: the fixture's switched-off definition is not one of the tree's", !definitions.includes("example-off") && !charts.includes("example-off"));
  for (const d of ["image", "chart"]) mkdirSync(join(sb, d, "example-off"));
  writeFileSync(join(sb, "image/example-off/image.yaml"), "name: example-off\n");
  writeFileSync(join(sb, "chart/example-off/chart.yaml"), "deploys:\n  - example-off\n");
  writeFileSync(join(sb, "catalogue-policy.yaml"), YAML.stringify({ active_set: definitions }));
  const r = spawnSync(join(root, "scripts/render-tracking.sh"), [sb], { encoding: "utf8" });
  check("tracking scope: rendering with example-off inactive exits 0", r.status === 0, `${r.stdout}${r.stderr}`);
  let rendered;
  try {
    rendered = JSON5.parse(readFileSync(join(sb, "renovate.json5"), "utf8"));
    check("tracking scope: the rendered block is JSON5 the config loader reads", true);
  } catch (e) {
    check("tracking scope: the rendered block is JSON5 the config loader reads", false, e.message);
  }
  const want = ["image/example-off/**", "chart/example-off/**"];
  check(
    "tracking scope: the inactive definition's directory and the chart deploying only it are ignored (example-off in the fixture)",
    !!rendered && JSON.stringify(rendered.ignorePaths) === JSON.stringify(want),
    JSON.stringify(rendered?.ignorePaths),
  );
  try {
    const fm = require("renovate/dist/workers/repository/extract/file-match.js");
    const files = [
      "image/example-off/image.yaml",
      "chart/example-off/chart.yaml",
      "chart/example-off/values.yaml",
      "image/valkey/image.yaml",
      "chart/valkey/config/values-hardened.yaml",
      "scripts/install-tool.sh",
    ];
    const kept = fm.getFilteredFileList({ ignorePaths: rendered?.ignorePaths ?? [] }, files);
    check(
      "tracking scope: renovate's own file filter drops every package file under an ignored path (measured 41.173.1)",
      JSON.stringify(kept) === JSON.stringify(["image/valkey/image.yaml", "chart/valkey/config/values-hardened.yaml", "scripts/install-tool.sh"]),
      JSON.stringify(kept),
    );
    const none = fm.getFilteredFileList({ ignorePaths: [] }, files);
    check("tracking scope: an empty block ignores nothing", none.length === files.length, JSON.stringify(none));
  } catch (e) {
    check("tracking scope: renovate file-match module loadable", false, `${e.message}: path moved on a renovate major?`);
  }
  rmSync(sb, { recursive: true, force: true });
}

// --- the probe image, the built-in managers, and marker completeness (D4) --
{
  // The e2e probe image is pinned by tag@digest in e2e.yml and tracked.
  const e2e = extract(probeMgr, read(".github/workflows/e2e.yml"));
  const d = dep(e2e, { datasource: "docker", depName: "ghcr.io/curl/curl-container/curl-multi" });
  check("probe image: e2e.yml's PROBE_IMAGE is captured as a docker dep with tag and digest", !!d && isTag(d.currentValue) && is64(d.currentDigest), JSON.stringify(e2e));
  check("probe image: exactly one dep", e2e.length === 1, `${e2e.length}`);
  check("probe image: the workflow env-pin manager does not capture it", extract(workflowMgr, read(".github/workflows/e2e.yml")).length === 0);
  check("probe image: the manager reads workflow files", filePatternMatches(probeMgr, ".github/workflows/e2e.yml") && !filePatternMatches(probeMgr, "image/grafana/image.yaml"));
  // The pin is what the workflow pulls: a tag alone would be the mutable
  // reference D4 removed.
  check("probe image: the workflow pins by digest", /PROBE_IMAGE: \S+@sha256:[a-f0-9]{64}/.test(read(".github/workflows/e2e.yml")));

  // Two built-in managers on (D4): the SHA-pinned actions and the Go modules.
  check("managers: github-actions is enabled", config.enabledManagers.includes("github-actions"), JSON.stringify(config.enabledManagers));
  check("managers: gomod is enabled with gomodTidy", config.enabledManagers.includes("gomod") && (config.postUpdateOptions ?? []).includes("gomodTidy"), JSON.stringify(config.postUpdateOptions));
  const actionsRule = config.packageRules.findIndex((r) => JSON.stringify(r.matchManagers) === JSON.stringify(["github-actions"]));
  const tagsAutomerge = config.packageRules.findIndex((r) => r.automerge === true && JSON.stringify(r.matchDatasources) === JSON.stringify(["github-tags"]));
  check("actions: a rule says automerge: false for the github-actions manager", actionsRule >= 0 && config.packageRules[actionsRule].automerge === false);
  check("actions: that rule is ordered after the github-tags automerge rule, so it wins", actionsRule > tagsAutomerge, `${actionsRule} vs ${tagsAutomerge}`);
  check("actions: every uses: is a full commit SHA with a version comment the manager reads", (() => {
    const { readdirSync } = require("node:fs");
    let ok = true;
    for (const f of readdirSync(join(root, ".github/workflows")).filter((n) => /\.ya?ml$/.test(n))) {
      for (const m of read(`.github/workflows/${f}`).matchAll(/^\s+(?:- )?uses:\s*(\S+)(.*)$/gm)) {
        if (!/^[^@]+@[a-f0-9]{40}$/.test(m[1]) || !/#\s*v\d/.test(m[2])) { ok = false; console.log(`     ${f}: ${m[1]}${m[2]}`); }
      }
    }
    return ok;
  })());

  // The harness's Kubernetes client libraries follow sigs.k8s.io/e2e-framework
  // (PR #200, 2026-09-10: k8s.io/api alone at 0.37 dropped packages that
  // client-go 0.35, held there by the framework, still imports; Renovate's
  // own artifact step failed and said so in a PR comment). So the gomod
  // manager offers no bump of k8s.io/** on its own: the framework's bump
  // carries them through `go get` in the artifact step, as extra deps.
  {
    const { applyPackageRules } = require("renovate/dist/util/package-rules/index.js");
    const rules = config.packageRules;
    const dep = async (depName, manager = "gomod", datasource = "go") => (await applyPackageRules({ packageRules: rules, depName, packageName: depName, manager, datasource, updateType: "minor" })).enabled;
    check("kubernetes: k8s.io/api is not offered on its own", (await dep("k8s.io/api")) === false);
    check("kubernetes: k8s.io/apimachinery is not offered on its own", (await dep("k8s.io/apimachinery")) === false);
    check("kubernetes: k8s.io/client-go is not offered on its own", (await dep("k8s.io/client-go")) === false);
    check("kubernetes: the framework itself is offered", (await dep("sigs.k8s.io/e2e-framework")) !== false);
    check("kubernetes: a k8s.io name in another manager is untouched", (await dep("k8s.io/api", "custom.regex", "github-tags")) !== false);
  }

  // The grafana definition rides Grafana's stable maintenance track (register
  // row M24, 2026-09-10): patches on the line flow as their own PRs through
  // the gate; a minor is a decision, staged behind dashboard approval, taken
  // when the next minor ships and the stream becomes the stable one; and
  // each minor stream is its own PR, so the 13.2.x stream is still offered
  // once 13.3 exists.
  {
    const { applyPackageRules } = require("renovate/dist/util/package-rules/index.js");
    const grafana = async (updateType) => applyPackageRules({ packageRules: config.packageRules, depName: "grafana/grafana", packageName: "grafana/grafana", manager: "custom.regex", datasource: "github-releases", updateType });
    const minor = await grafana("minor"), patch = await grafana("patch");
    check("grafana track: a minor waits for dashboard approval", minor.dependencyDashboardApproval === true);
    check("grafana track: every minor stream is its own PR", minor.separateMultipleMinor === true && minor.separateMinorPatch === true);
    check("grafana track: a patch on the line is not held back", patch.dependencyDashboardApproval !== true);
  }

  // Every `# renovate:` marker in a file some manager reads resolves to a
  // dependency of a manager reading that file: the miss class D4 closed
  // (cosign's marker sat in build.yml, a file the workflow manager reads,
  // beside a pin its regex could not match, and this suite counted "exactly
  // one dep" around it). Files no manager reads (review measurements, test
  // fixtures) are out of scope by construction.
  const { execSync } = require("node:child_process");
  const files = execSync("git ls-files -z", { cwd: root }).toString().split("\0").filter(Boolean)
    .filter((f) => config.customManagers.some((mgr) => filePatternMatches(mgr, f)));
  let markers = 0, unresolved = [];
  for (const f of files) {
    const text = (() => { try { return read(f); } catch { return ""; } })();
    for (const m of text.matchAll(/#\s*renovate:\s*datasource=(\S+)\s+depName=(\S+)/g)) {
      markers++;
      const [, ds, name] = m;
      const found = config.customManagers.some((mgr) => filePatternMatches(mgr, f) && extract(mgr, text).some((d) => d.depName === name && d.datasource === ds));
      if (!found) unresolved.push(`${f}: ${ds} ${name}`);
    }
  }
  check(`markers: every # renovate: marker resolves to a manager dep (${markers} markers)`, markers > 0 && unresolved.length === 0, unresolved.join("; "));
}

// --- the definition refresh task reaches definitions only (Req 3.2, 7.6; review F12) --
// refresh-definition.sh regenerates a definition's derived fields after a
// github-tags bump of its source ref. The built-in github-actions manager
// resolves every `uses:` through github-tags too, so a rule keyed on the
// datasource alone ran the script on Actions branches as well, where it exits 1
// ("refresh: no image.yaml in .github/workflows") and Renovate opens the pull
// request with a failed renovate/artifacts status (measured 2026-11-24, debug
// run at 12:58Z: #441 actions/checkout, #442 actions/upload-artifact). The
// effective config per update is computed the way Renovate computes it, every
// packageRule through its own matcher, on the package file the update is in.
{
  const { applyPackageRules } = require("renovate/dist/util/package-rules/index.js");
  const tasksFor = async (update) =>
    (await applyPackageRules({ packageRules: config.packageRules, packageName: update.depName, ...update })).postUpgradeTasks;
  const refreshes = (t) => (t?.commands ?? []).some((c) => c.startsWith("scripts/refresh-definition.sh "));

  // An Actions update (actions/checkout v6 to v7.0.1, pull request #441) in
  // every workflow file: no postUpgradeTask at all.
  const workflows = readdirSync(join(root, ".github/workflows")).filter((n) => /\.ya?ml$/.test(n));
  for (const f of workflows) {
    const t = await tasksFor({ depName: "actions/checkout", manager: "github-actions", datasource: "github-tags", packageFile: `.github/workflows/${f}`, currentValue: "v6", newValue: "v7.0.1", updateType: "major" });
    check(`refresh task: an Actions update in .github/workflows/${f} carries no postUpgradeTask`, t === undefined, JSON.stringify(t));
  }
  // A patch of an Action is the same: no task, whatever the update type.
  {
    const t = await tasksFor({ depName: "actions/upload-artifact", manager: "github-actions", datasource: "github-tags", packageFile: ".github/workflows/build.yml", updateType: "patch" });
    check("refresh task: an Actions patch carries no postUpgradeTask", t === undefined, JSON.stringify(t));
  }

  // A github-tags update of a definition's git+ source still carries the
  // refresh, for every definition the source manager tracks.
  for (const def of ["cert-manager-controller", "cert-manager-webhook", "cert-manager-cainjector", "hardened-app", "valkey", "valkey-compat"]) {
    if (!shipped(`image/${def}`, `refresh task: a source update of image/${def}/image.yaml`)) continue;
    const packageFile = `image/${def}/image.yaml`;
    const d = extract(sourceMgr, read(packageFile))[0] ?? {};
    const t = await tasksFor({ depName: d.depName, manager: "custom.regex", datasource: "github-tags", packageFile, updateType: "patch" });
    check(
      `refresh task: a source update of ${packageFile} (${d.depName}) runs refresh-definition.sh on its directory`,
      refreshes(t) && JSON.stringify(t?.fileFilters) === JSON.stringify(["image/**/image.yaml"]) && t?.executionMode === "update",
      JSON.stringify(t),
    );
  }
}

// --- a Go module update moves its workflow versions (Req 3.20; task 34.2) ---
// A gomod update can raise the go line of its go.mod, and lint-pins.sh holds
// each workflow go-version equal to that line. So the update's own branch runs
// scripts/sync-go-version.sh on the module's directory and commits the workflow
// files it changed. The mode has to be "update": in the pinned Renovate a
// "branch" task runs once, with the first upgrade's fields only
// (workers/repository/updates/generate.js spreads upgrades[0] into the branch,
// update/branch/execute-post-upgrade-commands.js fills the template from it).
// Example: a group that touches test/go.mod and triage/rescan/go.mod would sync
// one of the two. With "update" the command runs for every upgrade in the group.
{
  const { applyPackageRules } = require("renovate/dist/util/package-rules/index.js");
  const template = require("renovate/dist/util/template/index.js");
  const { regEx } = require("renovate/dist/util/regex.js");
  const { parseSingleYaml } = require("renovate/dist/util/yaml.js");
  const tasksFor = async (update) =>
    (await applyPackageRules({ packageRules: config.packageRules, packageName: update.depName, ...update })).postUpgradeTasks;

  const gomod = await tasksFor({ depName: "github.com/onsi/gomega", manager: "gomod", datasource: "go", depType: "require", packageFile: "test/go.mod", updateType: "minor" });
  const wanted = { commands: ["scripts/sync-go-version.sh {{{packageFileDir}}}"], fileFilters: [".github/workflows/*.yml"], executionMode: "update" };
  check(
    "go version sync: a gomod update of test/go.mod (github.com/onsi/gomega, minor) runs sync-go-version.sh on its directory (Req 3.20)",
    Object.entries(wanted).every(([k, v]) => JSON.stringify(gomod?.[k]) === JSON.stringify(v)),
    `expected ${JSON.stringify(wanted)}, got ${JSON.stringify(gomod)}`,
  );
  // A tool a task has the bot install at run time comes with no checksum
  // recorded here and no update proposed for its version (Req 7.5, 7.6).
  check(
    "post-upgrade tasks: none has the bot install a tool (Req 7.5)",
    !JSON.stringify(config).includes('"installTools"'),
    "renovate.json5 holds an installTools",
  );
  const source = await tasksFor({ depName: "mm-weber/hardened-app", manager: "custom.regex", datasource: "github-tags", packageFile: "image/hardened-app/image.yaml", updateType: "patch" });
  check(
    "go version sync: an update of image/hardened-app/image.yaml runs refresh-definition.sh and no sync (Req 3.20)",
    JSON.stringify(source?.commands) === JSON.stringify(["scripts/refresh-definition.sh {{{packageFileDir}}}"]),
    JSON.stringify(source),
  );

  // Renovate runs a task command only when the filled-in command matches a
  // pattern of RENOVATE_ALLOWED_POST_UPGRADE_COMMANDS. Every command anywhere
  // in renovate.json5 is held to that, so one added later without its pattern
  // fails here by name.
  const commandsIn = (node) =>
    node === null || typeof node !== "object"
      ? []
      : Object.entries(node).flatMap(([k, v]) => (k === "postUpgradeTasks" ? (v?.commands ?? []) : commandsIn(v)));
  const steps = parseSingleYaml(read(".github/workflows/renovate.yml")).jobs.renovate.steps;
  const allowed = JSON.parse(steps.find((s) => s.env?.RENOVATE_ALLOWED_POST_UPGRADE_COMMANDS)?.env.RENOVATE_ALLOWED_POST_UPGRADE_COMMANDS ?? "[]");
  const refused = (cfg) =>
    commandsIn(cfg)
      .map((c) => template.compile(c, { packageFileDir: "some/dir" }))
      .filter((c) => !allowed.some((p) => regEx(p).test(c)));
  check(
    "go version sync: every postUpgradeTasks command matches an allowed pattern in renovate.yml (Req 3.20)",
    commandsIn(config).length > 0 && refused(config).length === 0,
    `${commandsIn(config).length} commands, not allowed: ${refused(config).join("; ")}`,
  );
  // The check can fail: a changed copy with one command no pattern allows.
  const copy = { ...config, packageRules: [...config.packageRules, { postUpgradeTasks: { commands: ["scripts/not-allowed.sh {{{packageFileDir}}}"] } }] };
  check(
    "go version sync: a command without its pattern is named (Req 3.20)",
    refused(copy).includes("scripts/not-allowed.sh some/dir"),
    JSON.stringify(refused(copy)),
  );
}

// --- every pin has a Renovate rule (review F29, F30; owner 2026-11-28) -----
// The pins F29 and F30 added move only when Renovate moves them, so each one
// is read here the way the pinned Renovate reads it: its own regex manager
// (templates applied), its own npm and gomod extraction, its own file match
// and its own packageRules engine for the group, the versioning and the age.
//   npm: test/renovate/package.json (renovate, json5) and only that file;
//     the lockfile beside it is rewritten by Renovate in the same branch
//     (npm install --package-lock-only --ignore-scripts, the pinned
//     post-update), so validate.yml carries no second copy of the versions.
//   docker: build.yml's buildkit and binfmt images, tag and digest.
//   golang-version: every GOTOOLCHAIN env value, grouped with the gomod
//     toolchain lines, since lint-pins.sh requires them equal.
//   docker: renovate.yml's renovate-version, grouped with the npm renovate
//     update, since lint-pins.sh requires the bot image and the validator
//     lockfile to name one version. It is looked up as renovate/renovate on
//     Docker Hub, the only registry the pinned docker datasource dates
//     releases on ("Only supported on Docker Hub"), so the three-day age can
//     pass; renovate.yml keeps pulling ghcr.io/renovatebot/renovate by the
//     digest written back, which fails loudly if the two registries ever
//     disagree. Example: Renovate 41.180.0, released 2026-12-10, arrives on
//     2026-12-13 as one pull request that changes package.json,
//     package-lock.json and renovate-version 41.180.0@<Docker Hub digest>.
//   Every one of them waits three days, timestamp required.
{
  const { applyPackageRules } = require("renovate/dist/util/package-rules/index.js");
  const { GlobalConfig } = require("renovate/dist/config/global.js");
  const { getConfig } = require("renovate/dist/config/defaults.js");
  const { mergeChildConfig, getManagerConfig } = require("renovate/dist/config/index.js");
  const fm = require("renovate/dist/workers/repository/extract/file-match.js");
  const regexMgr = require("renovate/dist/modules/manager/custom/regex/index.js");
  const { get: getVersioning } = require("renovate/dist/modules/versioning/index.js");
  const full = mergeChildConfig(getConfig(), config);
  const effective = async (dep, manager, packageFile, updateType = "patch") =>
    applyPackageRules({ ...dep, packageRules: config.packageRules, packageName: dep.packageName ?? dep.depName, manager, packageFile, updateType });
  // What every custom manager whose file patterns Renovate matches to f
  // extracts from it, through Renovate's own regex manager.
  const customDeps = async (f) => {
    const out = [];
    for (const mgr of config.customManagers) {
      if (!fm.getMatchingFiles({ managerFilePatterns: mgr.managerFilePatterns }, [f]).includes(f)) continue;
      for (const d of (await regexMgr.extractPackageFile(read(f), f, mgr))?.deps ?? []) out.push(d);
    }
    return out;
  };
  const waits = (e) => e.minimumReleaseAge === "3 days" && e.minimumReleaseAgeBehaviour === "timestamp-required";
  const lock = JSON.parse(read("test/renovate/package-lock.json"));
  const locked = (name) => lock.packages?.[`node_modules/${name}`]?.version;

  // (a) npm: the validator's package.json, and no other package.json.
  // Every npm case carries the lockFiles the pinned npm extraction returns
  // for its package file, because Renovate's matchFileNames matcher
  // (util/package-rules/files.js) falls back to them: a rule that leaves
  // the package file out but whose pattern matches its lockfile still
  // applies (review blocker 2 of 3.14).
  check("pin rules npm: the npm manager is enabled", config.enabledManagers.includes("npm"), JSON.stringify(config.enabledManagers));
  const npmCfg = getManagerConfig(full, "npm");
  const npmMgr = require("renovate/dist/modules/manager/npm/index.js");
  const { mkdtempSync, mkdirSync, writeFileSync, rmSync } = require("node:fs");
  const { tmpdir } = require("node:os");
  // Renovate's npm extraction of files under dir, keyed by package file.
  const extractNpm = async (dir, files) => {
    GlobalConfig.set({ localDir: dir });
    try {
      return Object.fromEntries(((await npmMgr.extractAllPackageFiles(npmCfg, files)) ?? []).map((p) => [p.packageFile, p]));
    } catch (e) {
      check(`pin rules npm: renovate npm extraction runs (${files})`, false, e.message);
      return {};
    } finally {
      GlobalConfig.reset();
    }
  };
  const pf = (await extractNpm(root, ["test/renovate/package.json"]))["test/renovate/package.json"];
  check(
    "pin rules npm: the extraction carries test/renovate/package-lock.json as its lockfile",
    JSON.stringify(pf?.lockFiles) === JSON.stringify(["test/renovate/package-lock.json"]),
    JSON.stringify(pf?.lockFiles),
  );
  // The same package.json and lockfile placed elsewhere, in a sandbox, so
  // the extraction returns the lockFiles it would for that path.
  const elsewhere = ["package.json", "web/package.json", "docs/site/package.json", "scripts/tool/package.json", "test/renovate/fixtures/package.json"];
  const npmSb = mkdtempSync(join(tmpdir(), "dhc-npm-"));
  for (const f of elsewhere) {
    mkdirSync(join(npmSb, dirname(f)), { recursive: true });
    writeFileSync(join(npmSb, f), read("test/renovate/package.json"));
    writeFileSync(join(npmSb, dirname(f), "package-lock.json"), read("test/renovate/package-lock.json"));
  }
  const otherPfs = await extractNpm(npmSb, elsewhere);
  rmSync(npmSb, { recursive: true, force: true });
  const npmTracks = async (f, lockFiles) =>
    config.enabledManagers.includes("npm") &&
    fm.getMatchingFiles(npmCfg, fm.getFilteredFileList(full, [f])).includes(f) &&
    (await effective({ depName: "left-pad", datasource: "npm", depType: "dependencies", lockFiles }, "npm", f)).enabled !== false;
  check("pin rules npm: test/renovate/package.json is read", await npmTracks("test/renovate/package.json", pf?.lockFiles));
  for (const f of elsewhere) {
    const o = otherPfs[f];
    const lockFile = join(dirname(f), "package-lock.json");
    check(`pin rules npm: the extraction of ${f} carries ${lockFile} as its lockfile`, JSON.stringify(o?.lockFiles) === JSON.stringify([lockFile]), JSON.stringify(o?.lockFiles));
    check(`pin rules npm: a package.json elsewhere (${f}) is not read`, !(await npmTracks(f, o?.lockFiles)));
    for (const name of ["renovate", "json5"]) {
      const d = (o?.deps ?? []).find((x) => x.depName === name);
      const e = d ? await effective({ ...d, lockFiles: o.lockFiles }, "npm", f) : {};
      check(`pin rules npm: ${name} in ${f} is not offered`, !!d && e.enabled === false, JSON.stringify({ enabled: e.enabled }));
    }
  }
  const npmDeps = {};
  for (const name of ["renovate", "json5"]) {
    const x = (pf?.deps ?? []).find((y) => y.depName === name);
    const d = x && { ...x, lockFiles: pf.lockFiles };
    npmDeps[name] = d;
    check(
      `pin rules npm: ${name} is extracted from package.json at the version the lockfile holds`,
      !!d && d.datasource === "npm" && !!locked(name) && d.currentValue === locked(name) && d.lockedVersion === locked(name),
      JSON.stringify(d),
    );
    const e = d ? await effective(d, "npm", "test/renovate/package.json") : {};
    check(`pin rules npm: an update of ${name} in test/renovate/package.json is offered (with its lockFiles)`, !!d && e.enabled !== false, JSON.stringify({ enabled: e.enabled, lockFiles: d?.lockFiles }));
    check(`pin rules npm: an update of ${name} rewrites the lockfile in the same branch`, !!d && e.updateLockFiles !== false && full.updateLockFiles !== false, JSON.stringify({ updateLockFiles: e.updateLockFiles }));
    check(`pin rules npm: an update of ${name} waits 3 days, timestamp required`, !!d && waits(e), JSON.stringify({ a: e.minimumReleaseAge, b: e.minimumReleaseAgeBehaviour }));
  }
  {
    // How the lockfile moves: the pinned renovate's npm post-update runs
    // npm install --package-lock-only, with --ignore-scripts unless the bot
    // is allowed scripts, which neither renovate.yml nor this config does.
    let src = "";
    try { src = readFileSync(require.resolve("renovate/dist/modules/manager/npm/post-update/npm.js"), "utf8"); } catch {}
    check("pin rules npm: renovate rewrites the lockfile with --package-lock-only and --ignore-scripts", src.includes("--package-lock-only") && src.includes("--ignore-scripts") && src.includes("allowScripts"));
    check("pin rules npm: the bot is not allowed scripts", !/RENOVATE_ALLOW_SCRIPTS/.test(read(".github/workflows/renovate.yml")) && config.ignoreScripts !== false && config.allowScripts === undefined);
  }
  check(
    "pin rules npm: validate.yml carries no second copy of the versions (RENOVATE_VERSION, JSON5_VERSION gone)",
    !/RENOVATE_VERSION|JSON5_VERSION/.test(read(".github/workflows/validate.yml")),
  );

  // (b) docker: the buildkit and binfmt images build.yml pins. Each
  // versioning is anchored at both ends with literal dots (review 3.14): an
  // rc or suffixed tag (v0.36.0-rc1, v0.35.1-alpha, qemu-v10.2.3-68) or a
  // floating one (latest, master, buildx-stable-1) is never proposed as a pin.
  const buildDeps = await customDeps(".github/workflows/build.yml");
  const buildText = read(".github/workflows/build.yml");
  for (const [name, re, valid, invalid, newer] of [
    ["moby/buildkit", /image=moby\/buildkit:(\S+)@(sha256:[a-f0-9]{64})/, /^v\d+\.\d+\.\d+$/, ["v0.36.0-rc1", "v0.35.1-alpha", "buildx-stable-1", "latest", "master", "v0x35x1"], [["v0.35.2", "v0.35.1"], ["v0.36.0", "v0.35.1"]]],
    ["tonistiigi/binfmt", /image:\s*tonistiigi\/binfmt:(\S+)@(sha256:[a-f0-9]{64})/, /^qemu-v\d+\.\d+\.\d+$/, ["qemu-v10.2.3-68", "latest", "desktop-v8.1.5", "qemu-v10x2x3"], [["qemu-v10.2.4", "qemu-v10.2.3"], ["qemu-v11.0.0", "qemu-v10.2.3"]]],
  ]) {
    const pin = re.exec(buildText);
    check(`pin rules docker: build.yml pins ${name} by tag and digest`, !!pin && valid.test(pin[1]), pin?.[0]);
    const ds = buildDeps.filter((d) => d.depName === name);
    const d = ds[0];
    check(
      `pin rules docker: ${name} is extracted from build.yml as a docker dep with its tag and digest`,
      ds.length === 1 && d.datasource === "docker" && !!pin && d.currentValue === pin[1] && d.currentDigest === pin[2],
      JSON.stringify(ds),
    );
    const e = d ? await effective(d, "custom.regex", ".github/workflows/build.yml") : {};
    let api;
    try { api = getVersioning(e.versioning ?? "docker"); } catch {}
    check(`pin rules docker: ${name}'s versioning reads its pinned tag`, !!d && !!api && api.isValid(d.currentValue), `versioning=${e.versioning}`);
    for (const [a, b] of newer) {
      check(`pin rules docker: ${name}'s versioning orders ${a} above ${b}`, !!d && !!api && api.isValid(a) && api.isGreaterThan(a, b) && !api.isGreaterThan(b, a), `versioning=${e.versioning}`);
    }
    for (const t of invalid) {
      check(`pin rules docker: ${name}'s versioning ignores the tag ${t}`, !!d && !!api && !api.isValid(t), `versioning=${e.versioning}`);
    }
    check(`pin rules docker: an update of ${name} waits 3 days, timestamp required`, !!d && waits(e), JSON.stringify({ a: e.minimumReleaseAge, b: e.minimumReleaseAgeBehaviour }));
  }

  // (c) golang-version: GOTOOLCHAIN in the workflows moves with go.mod's toolchain.
  const gomod = require("renovate/dist/modules/manager/gomod/index.js");
  const toolchains = [];
  for (const mod of ["test/go.mod", "triage/rescan/go.mod"]) {
    const t = ((await gomod.extractPackageFile(read(mod), mod, {}))?.deps ?? []).find((d) => d.depType === "toolchain");
    const e = t ? await effective(t, "gomod", mod) : {};
    toolchains.push({ mod, value: t?.currentValue, group: e.groupName, e });
    check(`pin rules go: ${mod}'s toolchain update is in a group`, !!t && !!e.groupName, JSON.stringify({ groupName: e.groupName }));
  }
  const tcGroup = toolchains[0].group;
  check("pin rules go: both go.mod toolchain updates are in one group", !!tcGroup && toolchains.every((t) => t.group === tcGroup), JSON.stringify(toolchains.map((t) => t.group)));
  // build.yml too since Req 6.73: its two jobs that read a published manifest
  // set up Go as rescan.yml does, for the tools built from triage/rescan.
  for (const wf of ["validate.yml", "e2e.yml", "rescan.yml", "build.yml"]) {
    const f = `.github/workflows/${wf}`;
    const text = read(f);
    const values = [...text.matchAll(/^\s*GOTOOLCHAIN:\s*go(\S+)\s*$/gm)].map((m) => m[1]);
    // The per-job step that writes GOTOOLCHAIN to GITHUB_ENV after setup-go
    // (GREEN-79): the same version, so it moves with the env key and go.mod.
    const writes = [...text.matchAll(/^.*\bGOTOOLCHAIN=go(\d+\.\d+\.\d+)\b.*$/gm)].map((m) => ({ line: m[0], v: m[1] }));
    const deps = (await customDeps(f)).filter((d) => d.datasource === "golang-version");
    const envDeps = deps.filter((d) => /GOTOOLCHAIN:/.test(d.replaceString ?? ""));
    const writeDeps = deps.filter((d) => /GOTOOLCHAIN=/.test(d.replaceString ?? ""));
    check(`pin rules go: ${wf} sets GOTOOLCHAIN`, values.length > 0);
    check(`pin rules go: ${wf} writes GOTOOLCHAIN to GITHUB_ENV`, writes.length > 0);
    // Was: deps.length === values.length (the env keys only). The writes are
    // extracted too now, so each kind is counted on its own.
    check(`pin rules go: every GOTOOLCHAIN env key in ${wf} is extracted once (${values.length})`, envDeps.length === values.length, JSON.stringify(envDeps));
    check(`pin rules go: every GOTOOLCHAIN=go write in ${wf} is extracted once (${writes.length})`, writeDeps.length === writes.length && deps.length === values.length + writes.length, JSON.stringify(deps));
    for (const v of values) {
      const d = envDeps.find((x) => x.currentValue === v);
      const e = d ? await effective(d, "custom.regex", f) : {};
      check(
        `pin rules go: ${wf} GOTOOLCHAIN go${v} reads as ${v}, a go.mod toolchain value, valid for its versioning`,
        !!d && toolchains.some((t) => t.value === v) && getVersioning(e.versioning ?? "semver").isValid(d.currentValue),
        JSON.stringify(d),
      );
      check(
        `pin rules go: ${wf} GOTOOLCHAIN go${v} is rewritten as go<new>`,
        !!d && (d.replaceString ?? "").replace(d.currentValue, "1.99.0").includes("GOTOOLCHAIN: go1.99.0"),
        JSON.stringify(d?.replaceString),
      );
      check(`pin rules go: ${wf} GOTOOLCHAIN go${v} moves in the go.mod toolchain group`, !!d && !!tcGroup && e.groupName === tcGroup, JSON.stringify({ groupName: e.groupName, tcGroup }));
      check(`pin rules go: ${wf} GOTOOLCHAIN go${v} waits 3 days, timestamp required`, !!d && waits(e), JSON.stringify({ a: e.minimumReleaseAge, b: e.minimumReleaseAgeBehaviour }));
    }
    for (const { line, v } of writes) {
      const d = writeDeps.find((x) => x.currentValue === v && line.includes(x.replaceString ?? "\0"));
      const e = d ? await effective(d, "custom.regex", f) : {};
      check(
        `pin rules go: ${wf} GOTOOLCHAIN=go${v} write reads as ${v} (go outside the value), golang-version, a go.mod toolchain value`,
        !!d && d.datasource === "golang-version" && d.depName === "go" && d.currentValue === v && toolchains.some((t) => t.value === v),
        JSON.stringify(d),
      );
      // Renovate's auto-replace swaps currentValue inside replaceString; the
      // line must come out with only the version changed.
      const rewritten = d ? line.replace(d.replaceString, d.replaceString.replace(d.currentValue, "1.99.0")) : "";
      check(
        `pin rules go: ${wf} GOTOOLCHAIN=go${v} write is rewritten as GOTOOLCHAIN=go<new>, the rest of the line kept`,
        !!d && rewritten === line.replace(`GOTOOLCHAIN=go${v}`, "GOTOOLCHAIN=go1.99.0"),
        JSON.stringify({ replaceString: d?.replaceString, rewritten }),
      );
      check(`pin rules go: ${wf} GOTOOLCHAIN=go${v} write moves in the go.mod toolchain group`, !!d && !!tcGroup && e.groupName === tcGroup, JSON.stringify({ groupName: e.groupName, tcGroup }));
      check(`pin rules go: ${wf} GOTOOLCHAIN=go${v} write waits 3 days, timestamp required`, !!d && waits(e), JSON.stringify({ a: e.minimumReleaseAge, b: e.minimumReleaseAgeBehaviour }));
    }
  }
  for (const t of toolchains) {
    check(`pin rules go: ${t.mod}'s toolchain update waits 3 days, timestamp required`, waits(t.e), JSON.stringify({ a: t.e.minimumReleaseAge, b: t.e.minimumReleaseAgeBehaviour }));
  }

  // (d) docker: the bot image moves with the validator's renovate.
  {
    const f = ".github/workflows/renovate.yml";
    const pin = /renovate-version:\s*([^\s@]+)@(sha256:[a-f0-9]{64})/.exec(read(f));
    const ds = (await customDeps(f)).filter((d) => d.datasource === "docker");
    const d = ds[0];
    check(
      "pin rules bot image: renovate.yml's renovate-version is extracted as one docker dep, packageName renovate/renovate, with its version and digest",
      ds.length === 1 && d.packageName === "renovate/renovate" && !!pin && d.currentValue === pin[1] && d.currentDigest === pin[2],
      JSON.stringify(ds),
    );
    // Where the pinned docker datasource looks it up, and why there.
    {
      const common = require("renovate/dist/modules/datasource/docker/common.js");
      const { DockerDatasource } = require("renovate/dist/modules/datasource/docker/index.js");
      const where = d ? common.getRegistryRepository(d.packageName ?? d.depName, d.registryUrls?.[0] ?? common.DOCKER_HUB) : {};
      check(
        "pin rules bot image: it is looked up on Docker Hub as renovate/renovate",
        where.registryHost === common.DOCKER_HUB && where.dockerRepository === "renovate/renovate" && !d?.registryUrls?.some((u) => u !== common.DOCKER_HUB),
        JSON.stringify({ where, registryUrls: d?.registryUrls }),
      );
      check(
        "pin rules bot image: the pinned docker datasource dates releases on Docker Hub only (the reason for the lookup)",
        /^Only supported on Docker Hub/.test(new DockerDatasource().releaseTimestampNote ?? ""),
      );
    }
    check(
      "pin rules bot image: renovate.yml still pulls ghcr.io/renovatebot/renovate (no renovate-image override)",
      !/renovate-image:/.test(read(f)) && /uses:\s*renovatebot\/github-action@/.test(read(f)),
    );
    check("pin rules bot image: its version is the one the validator lockfile holds", !!pin && pin[1] === locked("renovate"), `${pin?.[1]} vs ${locked("renovate")}`);
    const e = d ? await effective(d, "custom.regex", f) : {};
    const n = npmDeps.renovate ? await effective(npmDeps.renovate, "npm", "test/renovate/package.json") : {};
    check(
      "pin rules bot image: it moves in one group with the npm renovate update",
      !!d && !!e.groupName && e.groupName === n.groupName,
      JSON.stringify({ image: e.groupName, npm: n.groupName }),
    );
    check("pin rules bot image: that group is not the toolchain group", !!e.groupName && e.groupName !== tcGroup, JSON.stringify({ image: e.groupName, tcGroup }));
    check("pin rules bot image: its versioning reads its pinned tag", !!d && getVersioning(e.versioning ?? "docker").isValid(d.currentValue), `versioning=${e.versioning}`);
    check("pin rules bot image: an update waits 3 days, timestamp required", !!d && waits(e), JSON.stringify({ a: e.minimumReleaseAge, b: e.minimumReleaseAgeBehaviour }));
    // The rules name the image by the name it is looked up under.
    const hub = d ? await effective({ ...d, packageName: "renovate/renovate" }, "custom.regex", f) : {};
    check(
      "pin rules bot image: its Docker Hub lookup (renovate/renovate) moves in the group of the npm renovate update",
      !!hub.groupName && hub.groupName === n.groupName,
      JSON.stringify({ image: hub.groupName, npm: n.groupName }),
    );
    check("pin rules bot image: its Docker Hub lookup (renovate/renovate) waits 3 days, timestamp required", waits(hub), JSON.stringify({ a: hub.minimumReleaseAge, b: hub.minimumReleaseAgeBehaviour }));
  }
}

// --- a dismissed alert opens no fix PR (Req 3.15; ledger row 3.15) ----------
// The refusal itself is upstream's: Renovate decides what to open, this
// repository only supplies the input. So what is pinned here is that input:
// alerts are enabled at all, and the pinned Renovate's GitHub platform reads
// them from the open-alert endpoint alone, so an alert a maintainer dismissed
// (state `dismissed`) is never in the input a fix PR could come from.
{
  check(
    "dismissed alerts: the config enables vulnerability alerts, so alerts are an input",
    config.vulnerabilityAlerts?.enabled === true,
    `vulnerabilityAlerts=${JSON.stringify(config.vulnerabilityAlerts)}`,
  );

  const pinnedRenovate = JSON.parse(read("test/renovate/package.json")).dependencies?.renovate;
  try {
    const { getVulnerabilityAlerts } = require("renovate/dist/modules/platform/github/index.js");
    const src = String(getVulnerabilityAlerts);
    check(
      `dismissed alerts: the github platform reads alerts from the open-alert endpoint alone (pinned renovate ${pinnedRenovate})`,
      src.includes("dependabot/alerts?state=open") && (src.match(/dependabot\/alerts/g) ?? []).length === 1,
      JSON.stringify(src.match(/dependabot\/alerts[^\s"']*/g)),
    );
  } catch (e) {
    check("dismissed alerts: renovate github platform module loadable", false, `${e.message}: path moved on a renovate major?`);
  }

  const otherAlertKeys = Object.keys(config).filter((k) => /vulnerabilityalert/i.test(k) && k !== "vulnerabilityAlerts");
  check(
    "dismissed alerts: the config declares no second alert source that would bypass it",
    config.osvVulnerabilityAlerts === undefined && otherAlertKeys.length === 0,
    `osvVulnerabilityAlerts=${config.osvVulnerabilityAlerts}, other keys=${JSON.stringify(otherAlertKeys)}`,
  );
}

// --- every Renovate pull request passes the PR body check (Req 3.5, 3.12; review 3.15, F28) ---
// Renovate opens its pull requests as its GitHub App (Req 3.16), and
// scripts/check-pr-body.sh, which exempts no author, reads their bodies like
// any other. Renovate's own body opens with
// its updates table ("This PR contains the following updates:") and names
// no requirement id, so without a header every Renovate pull request, the
// automerge ones included, would go red and never merge. The config's
// prHeader puts a '## TL;DR' line and one sentence naming Req 3.2 above it.
// The body is composed here by the pinned Renovate itself: its getPrHeader
// renders the resolved prHeader, its default prBodyTemplate places it, and
// the table's opening sentence is read from its updates-table module. The
// header must reach every update type and every manager, a vulnerability
// alert's fix pull request included (Req 3.14): no packageRule, and not the
// vulnerabilityAlerts object Renovate applies to those, may take it away.
{
  const { spawnSync } = require("node:child_process");
  const { applyPackageRules } = require("renovate/dist/util/package-rules/index.js");
  const { getConfig } = require("renovate/dist/config/defaults.js");
  const { mergeChildConfig } = require("renovate/dist/config/index.js");
  const { getPrHeader } = require("renovate/dist/workers/repository/update/pr/body/header.js");
  const template = require("renovate/dist/util/template/index.js");
  const tableSrc = readFileSync(require.resolve("renovate/dist/workers/repository/update/pr/body/updates-table.js"), "utf8");
  const opening = /let res = (['"])(?:\\n)*([^'"\\]+?)(?:\\n)*\1;/.exec(tableSrc)?.[2];
  check(
    "pr body: the pinned renovate's updates table opens with 'This PR contains the following updates:'",
    opening === "This PR contains the following updates:",
    JSON.stringify(opening),
  );
  const defaults = getConfig();
  const full = mergeChildConfig(defaults, config);
  // A body as the pinned Renovate writes it for one resolved branch config.
  // `parts` replaces sections of it: the cut bodies at the end of this block
  // need long release notes or a long updates table.
  const bodyFor = (resolved, parts = {}) =>
    template
      .compile(defaults.prBodyTemplate, {
        header: getPrHeader(resolved),
        table: `\n\n${opening}\n\n| Package | Change |\n|---|---|\n| dhi.io/build | \`abc1234\` -> \`def5678\` |\n\n`,
        warnings: "",
        notes: "",
        changelogs: "",
        configDescription: "\n\n---\n\n### Configuration\n\n:vertical_traffic_light: **Automerge**: Enabled.\n\n",
        controls: "\n\n---\n\n - [ ] <!-- rebase-check -->If you want to rebase/retry this PR, check this box\n\n",
        footer: `\n\n---\n\n${defaults.prFooter}`,
        ...parts,
      }, false)
      .trim();
  const prCheck = (body) =>
    spawnSync(join(root, "scripts/check-pr-body.sh"), [], {
      encoding: "utf8",
      env: { ...process.env, PR_BODY: body, PR_AUTHOR: "mm-weber" },
    });

  // Control: the pinned Renovate's body without a header fails the check, so
  // a pass below is the header's doing.
  {
    const r = prCheck(bodyFor({ ...defaults, prHeader: null }));
    check("pr body: control, Renovate's default body without a header fails check-pr-body.sh", r.status === 1, JSON.stringify({ status: r.status, stderr: r.stderr }));
  }

  check("pr body: renovate.json5 sets a prHeader", typeof config.prHeader === "string" && config.prHeader.length > 0, JSON.stringify(config.prHeader));
  check(
    "pr body: no packageRule sets prHeader",
    config.packageRules.every((r) => !("prHeader" in r)),
    JSON.stringify(config.packageRules.filter((r) => "prHeader" in r)),
  );
  check("pr body: the vulnerabilityAlerts object does not set prHeader", !("prHeader" in (config.vulnerabilityAlerts ?? {})), JSON.stringify(config.vulnerabilityAlerts));
  {
    const header = getPrHeader(full);
    const lines = header.split("\n").filter((l) => l.trim() !== "");
    check(
      "pr body: the rendered header is '## TL;DR' then one sentence naming Req 3.2",
      lines.length === 2 && lines[0] === "## TL;DR" && /(^|[^\w])Req 3\.2([^\w.]|\.?$)/.test(lines[1]),
      JSON.stringify(header),
    );
  }

  const cases = [
    { manager: "custom.regex", datasource: "github-tags", depName: "mm-weber/hardened-app", packageFile: "image/hardened-app/image.yaml" },
    { manager: "custom.regex", datasource: "github-releases", depName: "grafana/grafana", packageFile: "image/grafana/image.yaml" },
    { manager: "custom.regex", datasource: "docker", depName: "dhi.io/build", packageFile: "image/hardened-app/image.yaml" },
    { manager: "github-actions", datasource: "github-tags", depName: "actions/checkout", packageFile: ".github/workflows/validate.yml" },
    { manager: "gomod", datasource: "go", depName: "sigs.k8s.io/e2e-framework", packageFile: "test/go.mod" },
    { manager: "npm", datasource: "npm", depName: "renovate", packageFile: "test/renovate/package.json" },
  ];
  const updateTypes = ["major", "minor", "patch", "digest", "pin", "pinDigest", "lockFileMaintenance", "rollback", "bump", "replacement"];
  for (const c of cases) {
    for (const updateType of updateTypes) {
      for (const alert of [false, true]) {
        const base = { ...full, ...c, packageName: c.depName, updateType };
        const resolved = await applyPackageRules(alert ? mergeChildConfig(base, config.vulnerabilityAlerts) : base);
        const name = `pr body: ${c.manager} ${c.depName} ${updateType}${alert ? " (vulnerability fix)" : ""}`;
        check(`${name} keeps the config's prHeader`, !!config.prHeader && resolved.prHeader === config.prHeader, JSON.stringify(resolved.prHeader));
        const r = prCheck(bodyFor(resolved));
        check(`${name}: its body passes check-pr-body.sh as mm-weber`, r.status === 0, JSON.stringify({ status: r.status, stderr: r.stderr }));
      }
    }
  }

  // A body Renovate cut for GitHub's size limit (Req 7.4; owner's decision
  // of 2026-12-08). Renovate passes every body through its platform's
  // massageMarkdown before it writes it, and the github platform cuts there
  // (smartTruncate) once a body reaches maxBodyLength(). Renovate puts a note
  // of its own, one line in 42 and two in 45, and a blank line above a body it
  // cut, so that body no longer opens with the prHeader. The required check
  // failed pull request #411 on that line on 2026-12-08, after the bump to
  // 42.68.5 (#495) had passed every check above: their bodies are a few
  // hundred characters long and never go through massageMarkdown, so none of
  // them is a cut body. scripts/check-pr-body.sh now passes over exactly that
  // note, as literals, once.
  //
  // These checks tie that literal to the pinned Renovate. A body longer than
  // the limit is composed as above, cut by the platform's own function and
  // judged by the script; the note's wording is asserted nowhere here. Both
  // ways smartTruncate cuts are held: a body with a "### Release Notes"
  // section before "### Configuration" (the release notes come from the
  // pinned Renovate's getChangelogs) loses the end of its release notes and
  // keeps the sections after them; any other body, here one with a long
  // updates table, is cut off at the limit. The control shows the cut by the
  // lengths, because an uncut body comes back changed as well (on github.com,
  // the platform as loaded here, massageMarkdown rewrites github.com links,
  // the footer's included), and the way by "### Configuration", kept in the
  // first and gone in the second.
  //
  // A failing "passes check-pr-body.sh" check means a later Renovate words
  // the note differently, puts it elsewhere or adds another line. It shows
  // here, in the pull request that bumps Renovate, and not on live pull
  // requests after the merge. Then scripts/check-pr-body.sh, its suite
  // (scripts/check-pr-body_test.sh) and docs/CONVENTIONS.md follow the new
  // note, or the owner decides otherwise. A failing control means the body
  // was not cut the way described here: read smartTruncate again first.
  {
    const { massageMarkdown, maxBodyLength } = require("renovate/dist/modules/platform/github/index.js");
    const { getChangelogs } = require("renovate/dist/workers/repository/update/pr/body/changelogs.js");
    const limit = maxBodyLength();
    // One line repeated until the lines alone are as long as the limit, so
    // the body that holds them is longer.
    const fill = (line) => line.repeat(Math.ceil(limit / line.length));
    const releaseNotes = getChangelogs({
      hasReleaseNotes: true,
      upgrades: [
        {
          hasReleaseNotes: true,
          repoName: "mm-weber/hardened-app",
          depName: "mm-weber/hardened-app",
          releases: [
            { version: "1.2.3", releaseNotes: { url: "https://github.com/mm-weber/hardened-app/releases/tag/v1.2.3", body: fill("- one line of the release's notes\n") } },
          ],
        },
      ],
    });
    const longTable = `\n\n${opening}\n\n| Package | Change |\n|---|---|\n${fill("| dhi.io/build | `abc1234` -> `def5678` |\n")}\n\n`;
    for (const [what, way, parts, keepsConfiguration] of [
      ["long release notes", "in the release notes", { changelogs: releaseNotes }, true],
      ["a long updates table and no release notes", "at the limit", { table: longTable }, false],
    ]) {
      const composed = bodyFor(full, parts);
      const cut = massageMarkdown(composed);
      const head = cut.slice(0, 200);
      check(
        `pr body: control, a body with ${what} is longer than the pinned renovate's limit and its github platform cuts it ${way}`,
        composed.length > limit && cut.length <= limit && cut !== composed && cut.includes("### Configuration") === keepsConfiguration,
        JSON.stringify({ limit, composed: composed.length, cut: cut.length, unchanged: cut === composed, keepsConfiguration: cut.includes("### Configuration"), head }),
      );
      const r = prCheck(cut);
      check(`pr body: a body with ${what}, cut ${way}, passes check-pr-body.sh as mm-weber`, r.status === 0, JSON.stringify({ status: r.status, stderr: r.stderr, head }));
    }
  }
}

// Which group a dependency lands in is asked of the pinned renovate's own
// packageRules engine, with the update as its manager reports it. Both
// "groups:" blocks below ask through this one helper.
const resolveUpdate = (dep) =>
  require("renovate/dist/util/package-rules/index.js").applyPackageRules({ packageRules: config.packageRules, ...dep });

// --- the test libraries travel as one pull request (Req 3.21) ---
{
  const testLibrary = (depName, currentValue, newValue, updateType) =>
    resolveUpdate({
      manager: "gomod",
      packageFile: "test/go.mod",
      depType: "require",
      datasource: "go",
      depName,
      packageName: depName,
      currentValue,
      newValue,
      updateType,
    });
  const ginkgo = await testLibrary("github.com/onsi/ginkgo/v2", "v2.34.0", "v2.40.3", "minor");
  check("groups: a minor of ginkgo in test/go.mod lands in \"e2e test libraries\" (Req 3.21)", ginkgo.groupName === "e2e test libraries", `expected "e2e test libraries", got ${JSON.stringify(ginkgo.groupName)}`);

  // A major waits behind the dashboard (Req 3.4) and does not hold the group.
  // The gomega minor and the patch are the controls. v3.0.0 is made up.
  const patch = await testLibrary("github.com/onsi/ginkgo/v2", "v2.34.0", "v2.34.1", "patch");
  check("groups: a patch of ginkgo in test/go.mod lands in \"e2e test libraries\" (Req 3.22)", patch.groupName === "e2e test libraries", `expected "e2e test libraries", got ${JSON.stringify(patch.groupName)}`);
  const gomega = await testLibrary("github.com/onsi/gomega", "v1.44.0", "v1.47.5", "minor");
  check("groups: a minor of gomega in test/go.mod lands in \"e2e test libraries\" (Req 3.22)", gomega.groupName === "e2e test libraries", `expected "e2e test libraries", got ${JSON.stringify(gomega.groupName)}`);
  const major = await testLibrary("github.com/onsi/ginkgo/v2", "v2.34.0", "v3.0.0", "major");
  check("groups: a major of ginkgo in test/go.mod waits for dashboard approval (Req 3.4)", major.dependencyDashboardApproval === true, `expected true, got ${JSON.stringify(major.dependencyDashboardApproval)}`);
  check("groups: a major of ginkgo in test/go.mod is not in \"e2e test libraries\" (Req 3.22)", major.groupName !== "e2e test libraries", `expected any group but "e2e test libraries", got ${JSON.stringify(major.groupName)}`);
}

// --- the catalogue's image versions under chart/ travel as one pull request (Req 3.21) ---
// valkey's and cert-manager's pins as the custom.regex manager reports them.
// The digest updates, the toolchain line, triage/rescan and the dependencies
// kept out of both groups are the controls. New versions are made up where
// none was offered.
{
  const valkeyPin = (newValue, updateType) =>
    resolveUpdate({
      manager: "custom.regex",
      packageFile: "chart/valkey/config/values-hardened.yaml",
      datasource: "docker",
      depName: "ghcr.io/mm-weber/dhc/valkey",
      packageName: "ghcr.io/mm-weber/dhc/valkey",
      currentValue: "9.1.3-alpine3.23",
      newValue,
      updateType,
    });
  const version = await valkeyPin("9.2.2-alpine3.23", "minor");
  check("groups: a minor of valkey's image pin under chart/ lands in \"chart image versions\" (Req 3.21)", version.groupName === "chart image versions", `expected "chart image versions", got ${JSON.stringify(version.groupName)}`);

  const digest = await valkeyPin("9.1.3-alpine3.23", "digest");
  check("groups: a digest update of valkey's pin is not in \"chart image versions\" and automerges (Req 3.12)", digest.groupName !== "chart image versions" && digest.automerge === true, `expected another group and automerge true, got ${JSON.stringify({ groupName: digest.groupName, automerge: digest.automerge })}`);
  const toolchain = await resolveUpdate({ manager: "gomod", packageFile: "test/go.mod", depType: "toolchain", datasource: "golang-version", depName: "go", packageName: "go", updateType: "patch" });
  check("groups: the toolchain line of test/go.mod stays in \"go toolchain\" (Req 3.21)", toolchain.groupName === "go toolchain", `expected "go toolchain", got ${JSON.stringify(toolchain.groupName)}`);
  const rescan = await resolveUpdate({ manager: "gomod", packageFile: "triage/rescan/go.mod", depType: "require", datasource: "go", depName: "github.com/onsi/gomega", packageName: "github.com/onsi/gomega", updateType: "minor" });
  check("groups: a minor in triage/rescan/go.mod is not in \"e2e test libraries\" (Req 3.21)", rescan.groupName !== "e2e test libraries", `expected any group but "e2e test libraries", got ${JSON.stringify(rescan.groupName)}`);

  const certManagerPin = (newValue, updateType) =>
    resolveUpdate({
      manager: "custom.regex",
      packageFile: "chart/cert-manager/config/values-hardened.yaml",
      datasource: "docker",
      depName: "ghcr.io/mm-weber/dhc/cert-manager-controller",
      packageName: "ghcr.io/mm-weber/dhc/cert-manager-controller",
      currentValue: "1.21.3-alpine3.23",
      newValue,
      updateType,
    });
  const certMinor = await certManagerPin("1.22.0-alpine3.23", "minor");
  check("groups: a minor of a cert-manager chart image pin lands in \"chart image versions\" (Req 3.21)", certMinor.groupName === "chart image versions", `expected "chart image versions", got ${JSON.stringify(certMinor.groupName)}`);
  const certDigest = await certManagerPin("1.21.3-alpine3.23", "digest");
  check("groups: a digest update of a cert-manager chart pin stays in \"cert-manager chart pins\" (Req 3.12)", certDigest.groupName === "cert-manager chart pins", `expected "cert-manager chart pins", got ${JSON.stringify(certDigest.groupName)}`);

  // Kept out of both groups, each under the group it had before (Req 3.21,
  // 3.22): undefined is a pull request of its own.
  const keptOut = async (what, want, dep) => {
    const got = (await resolveUpdate({ manager: "custom.regex", packageName: dep.depName, updateType: "minor", ...dep })).groupName;
    check(`groups: ${what} is in neither new group (Req 3.21)`, got === want, `expected ${JSON.stringify(want)}, got ${JSON.stringify(got)}`);
  };
  await keptOut("a minor of cert-manager/cert-manager in image/", "cert-manager monorepo", { packageFile: "image/cert-manager-controller/image.yaml", datasource: "github-tags", depName: "cert-manager/cert-manager" });
  await keptOut("a minor of aquasecurity/trivy", undefined, { packageFile: "scripts/install-scanners.sh", datasource: "github-releases", depName: "aquasecurity/trivy" });
  await keptOut("a minor of golang.org/x/vuln in build.yml", undefined, { packageFile: ".github/workflows/build.yml", datasource: "go", depName: "golang.org/x/vuln" });
  await keptOut("a minor of helm/helm", undefined, { packageFile: "scripts/install-tool.sh", datasource: "github-releases", depName: "helm/helm" });
  await keptOut("a minor of dhi.io/build", "dhi.io build layer", { packageFile: "image/hardened-app/image.yaml", datasource: "docker", depName: "dhi.io/build" });
  const valkeyMajor = await valkeyPin("10.0.0-alpine3.23", "major");
  check("groups: a major of valkey's image pin under chart/ is not in \"chart image versions\" (Req 3.22)", valkeyMajor.groupName !== "chart image versions", `expected any group but "chart image versions", got ${JSON.stringify(valkeyMajor.groupName)}`);
}

// --- Renovate runs as the App (Req 3.14, 3.16, 3.17; task 34.13) ---
// The workflow is read as YAML. The App's token is asked for first, the check
// that this identity bypasses nothing runs next, and Renovate starts after it.
{
  const yaml = require("js-yaml");
  const job = yaml.load(read(".github/workflows/renovate.yml")).jobs.renovate;
  const at = (pred) => job.steps.findIndex(pred);
  const tokenAt = at((s) => s.uses?.startsWith("actions/create-github-app-token@"));
  const bypassAt = at((s) => s.run?.includes("scripts/check-no-bypass.sh"));
  const renovateAt = at((s) => s.uses?.startsWith("renovatebot/github-action@"));
  const alertsAt = at((s) => s.run?.includes("scripts/check-alert-read.sh"));
  check("app: the job runs in the environment renovate (Req 3.16)", job.environment === "renovate", JSON.stringify(job.environment));
  check(
    "app: the token step, the bypass check, Renovate and the alert read stand in this order (Req 3.17, 3.14)",
    tokenAt >= 0 && tokenAt < bypassAt && bypassAt < renovateAt && renovateAt < alertsAt,
    JSON.stringify({ tokenAt, bypassAt, renovateAt, alertsAt }),
  );
  // Without a condition of its own a step is skipped after a failed one, and a
  // step that continues on error would let Renovate start after a refusal.
  check(
    "app: nothing lets Renovate start after a refused bypass check (Req 3.17)",
    bypassAt >= 0 && [bypassAt, renovateAt].every((i) => job.steps[i].if === undefined && job.steps[i]["continue-on-error"] === undefined),
    JSON.stringify([bypassAt, renovateAt].map((i) => [job.steps[i]?.if, job.steps[i]?.["continue-on-error"]])),
  );
  const asked = Object.fromEntries(Object.entries(job.steps[tokenAt]?.with ?? {}).filter(([k]) => k.startsWith("permission-")));
  const eight = {
    "permission-checks": "read",
    "permission-contents": "write",
    "permission-issues": "write",
    "permission-metadata": "read",
    "permission-pull-requests": "write",
    "permission-statuses": "write",
    "permission-vulnerability-alerts": "read",
    "permission-workflows": "write",
  };
  check(
    "app: the token is asked for with the eight permissions and no other (Req 3.16)",
    JSON.stringify(Object.entries(asked).sort()) === JSON.stringify(Object.entries(eight)),
    JSON.stringify(asked),
  );
  const token = "$"+"{{ steps.app-token.outputs.token }}";
  const readers = job.steps.flatMap((s, i) => (JSON.stringify(s).includes("steps.app-token.outputs.token") ? [i] : []));
  check(
    "app: the bypass check, Renovate and the alert read take the token, and no fourth step does (Req 3.16)",
    JSON.stringify(readers) === JSON.stringify([bypassAt, renovateAt, alertsAt]) &&
      job.steps[renovateAt].with.token === token &&
      [bypassAt, alertsAt].every((i) => job.steps[i].env.RENOVATE_TOKEN === token),
    JSON.stringify(readers),
  );
  check("app: GitHub makes and signs Renovate's commits (platformCommit, Req 3.16)", config.platformCommit === "enabled", JSON.stringify(config.platformCommit));
}

// --- the approval job (Req 3.18, 3.19; task 34.14) ---
// What scripts/lint-workflow-policy.sh does not hold: when the job starts, that
// a verdict is always followed by the review, and who reads the App's token.
{
  const yaml = require("js-yaml");
  let flow = {};
  try {
    flow = yaml.load(read(".github/workflows/renovate-approve.yml"));
  } catch (e) {
    check("approve: .github/workflows/renovate-approve.yml is there", false, e.message);
  }
  const job = flow.jobs?.approve ?? { steps: [] };
  const start = flow.on?.pull_request_target;
  // "edited" is also GitHub's word for a changed base. With a filter on the base,
  // commits pushed while the base is another branch would leave an approval standing.
  check("approve: starts when a pull request opens, reopens, gains commits or changes its base, whatever the base is (Req 3.18, 3.19)",
    JSON.stringify(Object.keys(flow.on ?? {})) === '["pull_request_target"]' && JSON.stringify(Object.keys(start ?? {})) === '["types"]' &&
      JSON.stringify([...(start?.types ?? [])].sort()) === '["edited","opened","reopened","synchronize"]', JSON.stringify(flow.on));
  check("approve: one run for one pull request, the newer commit ends the older run",
    flow.concurrency?.group === "renovate-approve-$" + "{{ github.event.pull_request.number }}" && flow.concurrency?.["cancel-in-progress"] === true, JSON.stringify(flow.concurrency));
  check("approve: GitHub's own token reads and writes nothing", JSON.stringify(flow.permissions) === '{"contents":"read","statuses":"read"}' && job.permissions === undefined, JSON.stringify(flow.permissions));
  const at = (pred) => job.steps.findIndex(pred);
  const judgeAt = at((s) => s.run?.includes("scripts/judge-renovate.sh"));
  const tokenAt = at((s) => s.uses?.startsWith("actions/create-github-app-token@"));
  const reviewAt = at((s) => s.run?.includes("scripts/review-renovate.sh"));
  const [judge, asked, review] = [judgeAt, tokenAt, reviewAt].map((i) => job.steps[i] ?? {});
  check("approve: the verdict, the App's token and the review stand in this order", judgeAt >= 0 && judgeAt < tokenAt && tokenAt < reviewAt, JSON.stringify({ judgeAt, tokenAt, reviewAt }));
  // A failed verdict withdraws an earlier approval, and the job ends red: no
  // step continues on error.
  check("approve: the review follows a verdict that failed (Req 3.19)",
    asked.if === "$" + "{{ !cancelled() && steps.judge.outcome != 'skipped' }}" && review.if === "$" + "{{ !cancelled() && steps.app-token.outcome == 'success' }}" && judge.id === "judge", JSON.stringify([asked.if, review.if]));
  check("approve: no step continues on error, so a failed verdict ends the job red", job.steps.length > 0 && job.steps.every((s) => s["continue-on-error"] === undefined));
  // A step's own limit ends the step and the review still runs; the job's would end both.
  check("approve: the verdict has a time limit of its own, above the 15 minutes of ADMIT_CHECK_LIMIT and below the job's",
    judge["timeout-minutes"] > 15 && judge["timeout-minutes"] < job["timeout-minutes"], JSON.stringify([judge["timeout-minutes"], job["timeout-minutes"]]));
  const permissions = Object.entries(asked.with ?? {}).filter(([k]) => k.startsWith("permission-"));
  check("approve: the App's token may write pull requests and nothing else", JSON.stringify(permissions) === '[["permission-pull-requests","write"]]', JSON.stringify(permissions));
  const readers = job.steps.flatMap((s, i) => (JSON.stringify(s).includes("steps.app-token.outputs.token") ? [i] : []));
  check("approve: the review alone takes that token", JSON.stringify(readers) === JSON.stringify([reviewAt]) && reviewAt >= 0, JSON.stringify(readers));
}

if (failures > 0) {
  console.error(`\n${failures} test(s) failed`);
  process.exit(1);
}
console.log("\nall renovate manager tests passed");
