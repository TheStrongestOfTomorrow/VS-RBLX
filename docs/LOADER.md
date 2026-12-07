# VS-RBLX Loader — Client Failure Diagnosis and Paste Guard

This document records the diagnosis of the Roblox-client loader failure reported in
`Screenshot_20261205-135446.png`, the evidence behind it, and the guard that now
protects the published loader command.

---

## 1. Symptom

The executor console reported a single line before any VS-RBLX UI could mount:

```
13:54:10 -- :1: Expected identifier when parsing expression, got malformed string
```

The message is a **parse** error, so it was produced while compiling the pasted text —
before a single line of VS-RBLX code ran. Nothing about the workbench itself was
exercised, which is why no window appeared.

The two questions that had to be answered first were:

1. Did the malformed text come from the **command the user entered**, or from the
   **live raw-GitHub response** the command fetches?
2. If the published artifact is fine, what actually broke?

---

## 2. Evidence

### 2.1 The published artifact is valid

The blob GitHub served for `dist/vsrblx.lua` on `main` when the report was filed
(blob SHA `0f74d3ae4e4b1fecfdd75803a41a3cb1bc9a8533`, 980,071 bytes) was
**byte-identical** to the merged artifact in this repository at that time.

> **Snapshot, taken at the time of the report (main @ `4151969`).** `main` moves on,
> so this hash describes the artifact that was published *then* — it is not a
> statement about the current `main` blob. See §2.2 for the live values and how to
> re-derive them.

```
sha256 (live raw response) = 0cb2dfb88ec51767b29b283dcb6d596b1f2831a47e99220ce0de0b955055e40c
sha256 (origin/main:dist)  = 0cb2dfb88ec51767b29b283dcb6d596b1f2831a47e99220ce0de0b955055e40c
```

The official Luau compiler accepts it (`luau-compile --binary` → exit 0, no diagnostics).
So the **live raw-GitHub response is not malformed** — it is the same valid bundle that
ships in the repository.

### 2.2 The current published artifact, and how to re-verify it

`main` is a moving reference, so a hard-coded hash for it is only ever a snapshot.
The values below were current when this section was written; re-derive them with
the commands that follow rather than trusting the table.

| Artifact | Bytes | Build id | SHA-256 |
| --- | --- | --- | --- |
| `dist/vsrblx.lua` in this branch | 983,946 | `1.0.0-a358e540de225067` | `25c2f8a1a6d01eb2ecc96673ace7db153447451d8519f1621101b4639457d5e4` |
| `dist/vsrblx.lua` as published on `main` | 980,043 | `1.0.0-62957a30d0c6fa60` | `5fd8f95f7797df045511767802b6bcc76b1812477121b522172a89bea9ecbf29` |

```bash
# What the repository currently holds (source of truth for this branch):
sha256sum dist/vsrblx.lua
grep -m1 '^-- Build' dist/vsrblx.lua

# What `main` currently publishes:
git fetch origin main
git show origin/main:dist/vsrblx.lua | sha256sum
git show origin/main:dist/vsrblx.lua | grep -m1 '^-- Build'

# What a user actually downloads (raw.githubusercontent.com serves `main`):
curl -sL https://raw.githubusercontent.com/TheStrongestOfTomorrow/VS-RBLX/main/dist/vsrblx.lua | sha256sum
```

The two `main` values must agree; if the raw response differs from
`origin/main:dist`, GitHub's CDN is serving something other than the merged tree and
that is worth knowing about before blaming the paste.

**A stale `dist/` is a real, previously-observed failure mode.** The visual-polish
pass reviewed and merged a large `src/` change without regenerating `dist/`, which
left the published loader serving the previous build — the source that was reviewed
was not the code users ran. That is now impossible to merge silently:

* `.github/scripts/check_bundle_freshness.js` recomputes every module's byte count,
  module hash and the overall build id from `src/**` + `init.lua`, and compares them
  against `dist/vsrblx.manifest.json` and the build id embedded in both bundles.
* CI (`.github/workflows/luau-syntax.yml`, job `bundle-freshness`) runs it on every
  push and pull request that touches `src/`, `init.lua` or `dist/`.

The gate re-implements `tools/build_id.lua`'s float64 hashing in Node (Lua's `%` is
`a - floor(a / b) * b`, not a truncated remainder, and the accumulators overflow into
that regime), so it reproduces the Lua bundler's hashes exactly without needing a Lua
runtime on the runner.

### 2.3 A stale published bundle is not a "missing features" problem — it is a boot failure

The staleness described above was not academic. The `main` bundle that shipped with
PR #17 (build `1.0.0-62957a30d0c6fa60`, 980,043 bytes) contained a call-signature
mistake in `src/ui/icons.lua`:

```lua
-- the helper
local function lineBar(parent, x, y, w, h, col, rot, z, rad)
    local b = P.frame(parent, { bg = col, radius = rad, zIndex = z })
    if rot then b.Rotation = rot end
    return b
end

-- 24 of the call sites passed the arguments shifted by one
lineBar(root, 3, 3, s - 3, s - 3, t, col, 45, z + 1)   -- thickness where col goes
```

So `bg` received a **number** and `Rotation` received a **Color3**. Roblox rejects
both ("Unable to assign property BackgroundColor3 with value of type number"), and
because the very first glyph the workbench draws is the title bar's close icon, the
error aborts the mount: the canonical command returns **no SDK handle at all** and
no window appears.

The headless mock accepted any value, so nothing failed locally and the broken
bundle shipped. `test/mock/env.lua` now enforces the property types Roblox enforces,
and headless suite 19 (*GUI Property Types*) audits the mounted workbench for them —
running it against that bundle reports the offender directly:

```
Frame.BackgroundColor3 is number (expected Color3)
```

This is the concrete reason the freshness gate matters: a stale `dist/` is not merely
an older feature set, it can be a bundle that does not run at all.

### 2.4 The recorded command is valid

The canonical command as published compiles cleanly with the same compiler
(`luau-compile --binary` → exit 0).

### 2.5 The error text has exactly one producer

Luau reports `Expected identifier when parsing expression, got malformed string` only
when a `BrokenString` token is found where a prefix expression is expected. In the
Luau parser (`Ast/src/Parser.cpp`):

* `parsePrefixExpr` falls back to `parseNameExpr("expression")` for anything that is
  not `(`;
* `parseNameExpr` → `reportNameError("expression")` →
  `report(..., "Expected identifier when parsing %s, got %s", ...)`;
* `Lexeme::BrokenString` renders as the literal text `malformed string`
  (`Ast/src/Lexer.cpp`).

A `BrokenString` is produced by `readQuotedString` when a quoted literal hits a
newline or end-of-file before its closing quote.

**So the client was handed text containing a quote that was opened and never closed,
sitting at the start of a statement.** That is a property of the *pasted command*, not
of the fetched bundle: the bundle's first line is a comment, and the command's URL
literal is balanced.

### 2.6 The reported text is reproduced exactly

| Input | Official Luau diagnostic |
| --- | --- |
| canonical command | *(compiles, exit 0)* |
| canonical command **+ one stray `"`** | `Expected identifier when parsing expression, got malformed string` (line 1) — **exact match** |
| canonical command truncated mid-URL | `Malformed string; did you forget to finish it?` — different |
| `404: Not Found` body | `Expected identifier when parsing expression, got '404'` — different |
| HTML error body | `Expected identifier when parsing expression, got '<'` — different |

Only a stray quote appended to the pasted line reproduces the reported text, the
reported line number, and the reported "malformed string" token.

### 2.7 Conclusion

> **The malformed input was in the user-entered command as the executor console handed
> it over — not in the live raw-GitHub response.**

Roblox executor consoles routinely append characters to a pasted line; the most common
one is the closing `"` emitted by their auto-close-quote helper. A stray quote leaves
the URL literal unterminated, the client rejects the whole paste while parsing it, and
the workbench never gets a chance to mount.

---

## 3. The fix

### 3.1 Paste guard on the published command

The canonical command now ends with a line comment:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/TheStrongestOfTomorrow/VS-RBLX/main/dist/vsrblx.lua"))()--
```

The trailing `--` opens a line comment, so **anything the console appends is
swallowed**. The command now parses whether the client hands it over untouched or
tacks a quote, a parenthesis, a semicolon or any other character onto the end. It is
still a single line, still a single `loadstring(game:HttpGet(...))()` call, and it
still runs the exact same artifact.

The comment is intentionally empty: it has to stay the last thing on the line and must
never contain a quote of its own.

### 3.2 One source of truth

`tools/loader_command.lua` now owns the published command. `README.md`, `AGENTS.md`,
the `init.lua` header and the generated bundle header are all checked against it, so
the command a user copies can never drift away from the command that is verified.

### 3.3 Regression gate

`tools/check_loader.lua` (also run as suite 18 of `test/run.lua`) asserts that:

1. the canonical command parses;
2. it still parses when `"`, `'`, `)`, `;`, a space, `x`, `\`, `]]` or `--` is appended;
3. **without** the paste guard the same mangling fails to parse — proving the guard is
   what fixes the failure rather than decoration;
4. every published copy matches the canonical command.

When the official Luau compiler is available (`LUAU_COMPILE`, or `luau-compile` on
`PATH`) the gate additionally asserts the exact reported diagnostic for the unguarded
command, so the regression stays pinned to the original symptom.

CI (`.github/workflows/luau-syntax.yml`) compiles the command published in `README.md`
and the same command with a stray quote appended.

---

## 4. What a user should do

1. Copy the **whole** Quick Start line from `README.md`, including the trailing `--`.
2. If the console still rejects the paste, type the line by hand — the trailing `--`
   is what makes it survive a console that edits the paste.
3. If the console reports `Expected identifier when parsing expression, got malformed
   string` again, the console is still mangling the paste. Verify the artifact
   independently with:

   ```lua
   print(#game:HttpGet("https://raw.githubusercontent.com/TheStrongestOfTomorrow/VS-RBLX/main/dist/vsrblx.lua"))
   ```

   A healthy response prints the bundle size (roughly 980 KB). `404: Not Found` means the
   URL is wrong; an HTML error page means the request never reached GitHub.

   The number is also the build id's fingerprint: `dist/vsrblx.lua` starts with
   `-- VS-RBLX <version> ...` / `-- Build <version>-<hash>`, so the size printed above
   should match the byte count of the bundle whose `-- Build` line you can read from
   the same response.

---

## 5. Reproducing the check locally

```bash
luajit tools/check_loader.lua                      # structural + drift gate
LUAU_COMPILE=/path/to/luau-compile luajit tools/check_loader.lua   # + exact diagnostics
luajit test/run.lua                                # includes loader suite 18

luajit tools/bundle.lua                            # regenerate dist/ from src/
luajit tools/bundle.lua --check                    # fail if dist/ is stale
node .github/scripts/check_bundle_freshness.js     # same freshness gate, no Lua needed
node .github/scripts/check_bundle_freshness.js --self-test
```
