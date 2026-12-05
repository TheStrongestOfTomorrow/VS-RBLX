-- Canonical loader command gate (`tools/check_loader.lua`).
--
--   luajit tools/check_loader.lua
--
-- Verifies that:
--   1. the canonical loader command parses;
--   2. it still parses when the executor console appends stray characters to the
--      pasted line -- the reported client failure;
--   3. without the trailing paste guard the same mangling reproduces the reported
--      failure, so the guard cannot be silently dropped;
--   4. every published copy (README, AGENTS, init.lua, both bundles) matches.
--
-- When the official Luau compiler is available (set `LUAU_COMPILE`, or put
-- `luau-compile` on PATH) the gate additionally asserts the exact diagnostic text
-- the client showed in the bug report.

package.path = "test/?.lua;" .. package.path
local luau = require("luau")
local spec = dofile("tools/loader_command.lua")

local checks = 0
local failures = 0

local function report(ok, label, detail)
	checks = checks + 1
	if ok then
		print("ok   " .. label)
	else
		failures = failures + 1
		print("FAIL " .. label)
		if detail then print("     " .. tostring(detail)) end
	end
end

local function readFile(path)
	local fh = io.open(path, "rb")
	if not fh then return nil end
	local data = fh:read("*a")
	fh:close()
	return data
end

-- Parses a source string with the repository's Luau-aware validator.
local function parses(source)
	local fn, errs = luau.load(source, "loader_command.lua", { entry = true })
	return fn ~= nil, errs
end

local function firstError(errs)
	if type(errs) ~= "table" then return nil end
	local first = errs[1]
	if type(first) ~= "table" then return nil end
	return first.msg or first.line
end

-- 1. The canonical command parses on its own.
local ok, errs = parses(spec.command)
report(ok, "canonical loader command parses", firstError(errs))

-- 2. Paste safety: whatever the executor console appends to the pasted line is
--    swallowed by the trailing comment, so the command still parses.
local STRAY = { '"', "'", ")", ";", " ", "x", "\\", "]]", "--", "())" }
for _, extra in ipairs(STRAY) do
	local strayOk, strayErrs = parses(spec.command .. extra)
	report(strayOk, string.format("canonical loader command survives an appended %q", extra), firstError(strayErrs))
end

-- 3. Without the guard the very same mangling fails to parse.  This is the
--    reported client failure, so the guard is proven to be the fix rather than
--    decoration.
local bareOk = parses(spec.bare .. '"')
report(bareOk == false, "unguarded command reproduces the reported client failure")

-- 4. Every published copy matches the canonical command.
local PUBLISHED = {
	{ path = "README.md", label = "README quick start" },
	{ path = "AGENTS.md", label = "AGENTS contributor rules" },
	{ path = "init.lua", label = "init.lua header" },
	{ path = "dist/vsrblx.lua", label = "bundle header" },
	{ path = "dist/vsrblx.localscript.lua", label = "LocalScript bundle header" },
}
for _, item in ipairs(PUBLISHED) do
	local body = readFile(item.path)
	if not body then
		report(false, string.format("%s is published in %s", item.label, item.path), "file not found")
	else
		report(body:find(spec.command, 1, true) ~= nil, string.format("%s publishes the canonical command in %s", item.label, item.path))
	end
end

-- 5. Optional: assert the exact official Luau diagnostics.
local function findLuauCompile()
	local explicit = os.getenv("LUAU_COMPILE")
	if explicit and explicit ~= "" then return explicit end
	local pipe = io.popen("command -v luau-compile 2>/dev/null")
	if not pipe then return nil end
	local path = pipe:read("*l")
	pipe:close()
	if path and path ~= "" then return path end
	return nil
end

-- Compiles a source string and returns only the compiler's diagnostics (stderr).
-- The compiled output itself is discarded: `luau-compile --binary` writes bytecode to
-- stdout, so stdout has to be dropped separately from the diagnostics.
local function compileWith(compiler, source)
	local tmp = os.tmpname()
	local errFile = tmp .. ".err"
	local fh = io.open(tmp, "wb")
	if not fh then return nil end
	fh:write(source)
	fh:close()
	local pipe = io.popen(string.format('"%s" --binary "%s" >/dev/null 2>"%s"', compiler, tmp, errFile))
	if not pipe then
		os.remove(tmp)
		return nil
	end
	pipe:read("*a")
	pipe:close()
	os.remove(tmp)
	local efh = io.open(errFile, "rb")
	local diagnostics = ""
	if efh then
		diagnostics = efh:read("*a") or ""
		efh:close()
	end
	os.remove(errFile)
	return diagnostics
end

local compiler = findLuauCompile()
if compiler then
	local guardedOut = compileWith(compiler, spec.command)
	report(guardedOut == "", "official Luau compiler accepts the canonical loader command", guardedOut)

	local guardedStrayOut = compileWith(compiler, spec.command .. '"')
	report(guardedStrayOut == "", "official Luau compiler accepts the pasted command with a stray quote", guardedStrayOut)

	local bareOut = compileWith(compiler, spec.bare .. '"')
	report(
		type(bareOut) == "string" and bareOut:find("Expected identifier when parsing expression, got malformed string", 1, true) ~= nil,
		"unguarded command reproduces the reported client diagnostic",
		bareOut
	)
else
	print("skip official Luau diagnostic check (luau-compile not found; set LUAU_COMPILE to enable)")
end

print(string.format("\nLoader command check: %d checks, %d failures", checks, failures))
if failures > 0 then
	os.exit(1)
end
