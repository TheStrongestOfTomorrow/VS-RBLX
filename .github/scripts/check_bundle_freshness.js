#!/usr/bin/env node
/**
 * VS-RBLX Bundle Freshness Gate
 * (`.github/scripts/check_bundle_freshness.js`)
 *
 * Fails the build when the committed `dist/` artifacts no longer match the
 * committed `src/**` + `init.lua` sources.
 *
 * Why this exists
 * ---------------
 * `tools/bundle.lua` regenerates `dist/vsrblx.lua`, `dist/vsrblx.localscript.lua`
 * and `dist/vsrblx.manifest.json` from `src/**` + `init.lua`. The bundle carries a
 * build id and a per-module hash, so a stale `dist/` is *detectable* — but nothing
 * in CI was checking it. A source-only commit could therefore merge while the
 * published loader still served the previous build, and users would load an
 * artifact that does not contain the source they just reviewed.
 *
 * How it works
 * ------------
 * `tools/build_id.lua` hashes with FNV-1a style accumulators evaluated in Lua
 * *float64* arithmetic, where `%` is `a - floor(a / b) * b` (not a truncated
 * remainder). Reproducing that exactly here keeps the gate honest: it must agree
 * with `tools/bundle.lua` byte for byte, otherwise it would either pass stale
 * artifacts or reject fresh ones.
 *
 * The gate therefore recomputes, from `src/**` + `init.lua`:
 *   - every module's `bytes` and `hash`,
 *   - the overall `buildId`,
 * and compares them against `dist/vsrblx.manifest.json`, plus the `-- Build`
 * header and the `__VSRBLX_BUILD` constant embedded in both generated bundles.
 *
 * Usage:
 *   node .github/scripts/check_bundle_freshness.js            # gate the repo
 *   node .github/scripts/check_bundle_freshness.js --self-test # validate the checker
 */

"use strict";

const fs = require("fs");
const path = require("path");

const REPO_ROOT = path.resolve(__dirname, "..", "..");
const SRC_DIR = path.join(REPO_ROOT, "src");
const MANIFEST_PATH = path.join(REPO_ROOT, "dist", "vsrblx.manifest.json");
const BUNDLE_PATHS = [
  path.join(REPO_ROOT, "dist", "vsrblx.lua"),
  path.join(REPO_ROOT, "dist", "vsrblx.localscript.lua"),
];

// Mirrors the constants in tools/build_id.lua.
const FNV_PRIME = 16777619;
const FNV_PRIME_ALT = 65599;
const MOD_PRIME = 4294967291;
const MOD_PRIME_ALT = 4294967279;
const HASH_SEED_1 = 2166136261;
const HASH_SEED_2 = 16777619;

/**
 * Lua's `%` on floats is `a - floor(a / b) * b`, which differs from a truncated
 * remainder for negative operands and for values that lose precision. The hash
 * accumulators overflow into that regime, so the difference is observable.
 */
function luaModulo(a, b) {
  return a - Math.floor(a / b) * b;
}

/**
 * Normalizes source the way `tools/bundle.lua` does before hashing:
 * CRLF -> LF, then trailing whitespace stripped (Lua's `%s+$`).
 */
function normalizeSource(buffer) {
  const text = buffer.toString("latin1").replace(/\r\n/g, "\n");
  let end = text.length;
  while (end > 0 && " \t\n\v\f\r".includes(text[end - 1])) end--;
  return Buffer.from(text.slice(0, end), "latin1");
}

/**
 * FNV-1a style dual-accumulator hash, evaluated in float64 exactly like
 * `tools/build_id.lua` so the result matches the Lua bundler bit for bit.
 */
function hashParts(parts) {
  let h1 = HASH_SEED_1;
  let h2 = HASH_SEED_2;
  for (const part of parts) {
    const bytes = Buffer.isBuffer(part) ? part : Buffer.from(String(part), "utf8");
    for (const byte of bytes) {
      h1 = luaModulo((h1 + byte) * FNV_PRIME, MOD_PRIME);
      h2 = luaModulo((h2 * FNV_PRIME_ALT) + byte, MOD_PRIME_ALT);
    }
  }
  const hex = (value) => Math.floor(value).toString(16).padStart(8, "0");
  return hex(h1) + hex(h2);
}

/**
 * Recursively lists every `*.lua` file under `src/`.
 *
 * Ordering mirrors `tools/bundle.lua`, which collects `find src -name "*.lua"`
 * output and sorts the full paths byte-wise with `table.sort`. Because every
 * path shares the `src/` prefix, sorting the full path is the same as sorting
 * the path relative to `src/`, and that relative path (with the `.lua` suffix
 * still attached) is what this function sorts on.
 */
function listSourceModules() {
  const found = [];
  const walk = (dir) => {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, entry.name);
      if (entry.isDirectory()) walk(full);
      else if (entry.name.endsWith(".lua")) found.push(full);
    }
  };
  if (fs.existsSync(SRC_DIR)) walk(SRC_DIR);
  return found
    .map((full) => ({
      relPath: path.relative(REPO_ROOT, full).split(path.sep).join("/"),
      id: path.relative(SRC_DIR, full).split(path.sep).join("/").replace(/\.lua$/, ""),
      source: normalizeSource(fs.readFileSync(full)),
    }))
    .sort((a, b) => (a.relPath < b.relPath ? -1 : a.relPath > b.relPath ? 1 : 0));
}

/** Recomputes the module list, module hashes and overall build id from source. */
function computeExpectedBuild() {
  const modules = listSourceModules();
  const boot = normalizeSource(fs.readFileSync(path.join(REPO_ROOT, "init.lua")));
  const versionMatch = boot.toString("utf8").match(/local VERSION = "([^"]+)"/);
  if (!versionMatch) throw new Error('init.lua must declare local VERSION = "<semver>"');
  const version = versionMatch[1];
  const buildId = `${version}-${hashParts([version, ...modules.flatMap((m) => [m.id, m.source]), boot])}`;
  return { version, modules, buildId };
}

/** Extracts the `-- Build <id>` header comment from a generated bundle. */
function readBundleHeaderBuildId(bundleText) {
  const match = bundleText.match(/^-- Build (\S+)$/m);
  return match ? match[1] : null;
}

/** Extracts the `local __VSRBLX_BUILD = "<id>"` constant from a generated bundle. */
function readBundleConstantBuildId(bundleText) {
  const match = bundleText.match(/local __VSRBLX_BUILD = "([^"]+)"/);
  return match ? match[1] : null;
}

/**
 * Compares a parsed manifest against the source-derived expectation.
 * Returns a list of human-readable problems; an empty list means "in sync".
 */
function compareManifestToSource(manifest, expected) {
  const problems = [];

  if (manifest.buildId !== expected.buildId) {
    problems.push(
      `manifest buildId is ${manifest.buildId} but src/ + init.lua hash to ${expected.buildId}`
    );
  }

  const manifestIds = (manifest.modules || []).map((m) => m.id);
  const expectedIds = expected.modules.map((m) => m.id);
  const missing = expectedIds.filter((id) => !manifestIds.includes(id));
  const extra = manifestIds.filter((id) => !expectedIds.includes(id));
  if (missing.length) problems.push(`manifest is missing module(s): ${missing.join(", ")}`);
  if (extra.length) problems.push(`manifest lists module(s) that no longer exist: ${extra.join(", ")}`);

  const byId = new Map(expected.modules.map((m) => [m.id, m]));
  for (const mod of manifest.modules || []) {
    const current = byId.get(mod.id);
    if (!current) continue;
    const expectedBytes = current.source.length;
    if (mod.bytes !== expectedBytes) {
      problems.push(
        `module ${mod.id}: manifest records ${mod.bytes} bytes but source is ${expectedBytes} bytes`
      );
    }
    const expectedHash = `module-${hashParts(["module", mod.id, current.source, ""])}`;
    if (mod.hash !== expectedHash) {
      problems.push(
        `module ${mod.id}: manifest hash ${mod.hash} does not match source hash ${expectedHash}`
      );
    }
  }

  return problems;
}

/**
 * Returns a list of human-readable problems. An empty list means the committed
 * `dist/` artifacts are in sync with the committed sources.
 */
function findFreshnessProblems() {
  const problems = [];

  if (!fs.existsSync(MANIFEST_PATH)) {
    return ["dist/vsrblx.manifest.json is missing; run `luajit tools/bundle.lua`"];
  }

  let manifest;
  try {
    manifest = JSON.parse(fs.readFileSync(MANIFEST_PATH, "utf8"));
  } catch (err) {
    return [`dist/vsrblx.manifest.json is not valid JSON: ${err.message}`];
  }

  const expected = computeExpectedBuild();
  problems.push(...compareManifestToSource(manifest, expected));

  // Both generated bundles must carry the same build id as the manifest.
  for (const bundlePath of BUNDLE_PATHS) {
    const rel = path.relative(REPO_ROOT, bundlePath);
    if (!fs.existsSync(bundlePath)) {
      problems.push(`${rel} is missing; run \`luajit tools/bundle.lua\``);
      continue;
    }
    const text = fs.readFileSync(bundlePath, "utf8");
    const headerBuildId = readBundleHeaderBuildId(text);
    const constantBuildId = readBundleConstantBuildId(text);
    if (headerBuildId !== manifest.buildId) {
      problems.push(`${rel} header says "Build ${headerBuildId}" but the manifest says ${manifest.buildId}`);
    }
    if (constantBuildId !== manifest.buildId) {
      problems.push(
        `${rel} declares __VSRBLX_BUILD ${constantBuildId} but the manifest says ${manifest.buildId}`
      );
    }
  }

  return problems;
}

/**
 * Validates the checker itself. Deliberately independent of the repository
 * state, so it stays meaningful even when the gate is (correctly) failing.
 */
function selfTest() {
  // The hash must reproduce the Lua bundler's known output for fixed inputs.
  // These vectors were produced by tools/build_id.lua under LuaJIT.
  assertEqual(hashParts(["abc"]), "18947068d84f77fd", 'hashParts(["abc"])');
  assertEqual(
    hashParts(["module", "ui/signal", ""]),
    "202e628cdbaa8c76",
    'hashParts(["module","ui/signal",""])'
  );

  // luaModulo must use floor semantics, not truncation.
  assertEqual(luaModulo(5, 3), 2, "luaModulo(5, 3)");
  assertEqual(luaModulo(-1, 3), 2, "luaModulo(-1, 3)");

  // normalizeSource must fold CRLF and strip trailing whitespace.
  assertEqual(
    normalizeSource(Buffer.from("a\r\nb  \n\n", "latin1")).toString("latin1"),
    "a\nb",
    "normalizeSource"
  );

  // The comparison logic must flag a stale manifest. Build a synthetic manifest
  // that claims a different build id / module hash and confirm it is rejected.
  const expected = computeExpectedBuild();
  const stale = {
    buildId: "0.0.0-0000000000000000",
    modules: expected.modules.map((m) => ({
      id: m.id,
      bytes: m.source.length,
      hash: `module-${hashParts(["module", m.id, m.source, ""])}`,
    })),
  };
  const staleProblems = compareManifestToSource(stale, expected);
  if (staleProblems.length !== 1 || !staleProblems[0].includes("buildId")) {
    throw new Error(
      `self-test failed: a stale buildId was not detected (got ${JSON.stringify(staleProblems)})`
    );
  }

  // A manifest with one tampered module hash must also be rejected.
  const tampered = {
    buildId: expected.buildId,
    modules: stale.modules.map((m, i) => (i === 0 ? { ...m, hash: "module-0000000000000000" } : m)),
  };
  const tamperedProblems = compareManifestToSource(tampered, expected);
  if (!tamperedProblems.some((p) => p.includes("does not match source hash"))) {
    throw new Error(
      `self-test failed: a tampered module hash was not detected (got ${JSON.stringify(tamperedProblems)})`
    );
  }

  console.log(
    "PASS check_bundle_freshness.js self-test " +
      "(hash vectors=match, floor-modulo=match, stale-manifest=detected, tampered-hash=detected)"
  );
}

function assertEqual(actual, expected, label) {
  if (actual !== expected) {
    throw new Error(
      `self-test failed: ${label}: expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`
    );
  }
}

if (require.main === module) {
  if (process.argv.includes("--self-test")) {
    selfTest();
  } else {
    const problems = findFreshnessProblems();
    if (problems.length) {
      console.error("Bundle freshness check FAILED:");
      for (const problem of problems) console.error(`  - ${problem}`);
      console.error(
        "\nRun `luajit tools/bundle.lua` and commit dist/vsrblx.lua, dist/vsrblx.localscript.lua and dist/vsrblx.manifest.json."
      );
      process.exit(1);
    }
    console.log("Bundle freshness check passed: committed dist/ matches src/ and init.lua.");
  }
}

module.exports = {
  findFreshnessProblems,
  compareManifestToSource,
  computeExpectedBuild,
  hashParts,
  normalizeSource,
  luaModulo,
  selfTest,
};
