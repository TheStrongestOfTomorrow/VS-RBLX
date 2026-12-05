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
**byte-identical** to the merged artifact in this repository at that time:

```
sha256 (live raw response) = 0cb2dfb88ec51767b29b283dcb6d596b1f2831a47e99220ce0de0b955055e40c
sha256 (origin/main:dist)  = 0cb2dfb88ec51767b29b283dcb6d596b1f2831a47e99220ce0de0b955055e40c
```

The official Luau compiler accepts it (`luau-compile --binary` → exit 0, no diagnostics).
So the **live raw-GitHub response is not malformed** — it is the same valid bundle that
ships in the repository.

### 2.2 The recorded command is valid

The canonical command as published compiles cleanly with the same compiler
(`luau-compile --binary` → exit 0).

### 2.3 The error text has exactly one producer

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

### 2.4 The reported text is reproduced exactly

| Input | Official Luau diagnostic |
| --- | --- |
| canonical command | *(compiles, exit 0)* |
| canonical command **+ one stray `"`** | `Expected identifier when parsing expression, got malformed string` (line 1) — **exact match** |
| canonical command truncated mid-URL | `Malformed string; did you forget to finish it?` — different |
| `404: Not Found` body | `Expected identifier when parsing expression, got '404'` — different |
| HTML error body | `Expected identifier when parsing expression, got '<'` — different |

Only a stray quote appended to the pasted line reproduces the reported text, the
reported line number, and the reported "malformed string" token.

### 2.5 Conclusion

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

---

## 5. Reproducing the check locally

```bash
luajit tools/check_loader.lua                      # structural + drift gate
LUAU_COMPILE=/path/to/luau-compile luajit tools/check_loader.lua   # + exact diagnostics
luajit test/run.lua                                # includes loader suite 18
```
