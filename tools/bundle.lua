-- Bundler: src/**/*.lua + init.lua -> dist/vsrblx.lua, the single file a user runs.
--
--   luajit tools/bundle.lua
--
-- Follows the ProjectUAI single-chunk architecture:
--   1. Declares `local __VSRBLX_BUILD` and `local __VSRBLX_MODULES = {}` at top of chunk
--   2. Registers each `src/<id>.lua` factory via `__VSRBLX_MODULES["<id>"] = (function() ... end)()`
--   3. Emits `init.lua` at the bottom of the same chunk so `local MODULES = __VSRBLX_MODULES`
--      connects directly in lexical scope with zero external file/network fetches.
package.path = "test/?.lua;" .. package.path
local luau = require("luau")
local buildIdFn = dofile("tools/build_id.lua")
local loaderCommand = dofile("tools/loader_command.lua")

local checkOnly = false
for _, option in ipairs(arg or {}) do
	if option == "--check" then checkOnly = true end
end

local function listLua(dir)
	local out = {}
	local pipe = io.popen('find "' .. dir .. '" -name "*.lua" -type f 2>/dev/null')
	if not pipe then return out end
	for line in pipe:lines() do
		local clean = line:gsub("\\", "/"):gsub("%s+$", "")
		if clean ~= "" then out[#out + 1] = clean end
	end
	pipe:close()
	table.sort(out)
	return out
end

local function readAll(path)
	local fh = io.open(path, "rb")
	if not fh then return nil end
	local body = fh:read("*a")
	fh:close()
	return body
end

local function writeAll(path, body)
	local fh = io.open(path, "wb")
	if not fh then return false, "unable to write " .. path end
	fh:write(body)
	fh:close()
	return true
end

-- Compact indentation, safe punctuation-adjacent whitespace, and comments lexically without
-- changing physical newlines, preserving manifest source line mapping and quoted contents.
local function stripCodeIndent(source, tightPunctuation)
	local out = {}
	local i, n = 1, #source
	local lineStart = true
	local state = "code"
	local quote = nil
	local longEq = nil
	local tight = { [","] = true, [";"] = true, ["("] = true, [")"] = true, ["{"] = true, ["}"] = true, ["["] = true, ["]"] = true, ["="] = true, [":"] = true }

	local function trimCodeLineTail()
		while #out > 0 do
			local last = out[#out]
			if last == " " or last == "\t" then out[#out] = nil else break end
		end
	end

	local function longOpen(pos)
		if source:sub(pos, pos) ~= "[" then return nil end
		local j = pos + 1
		while source:sub(j, j) == "=" do j = j + 1 end
		if source:sub(j, j) == "[" then return source:sub(pos + 1, j - 1), j - pos + 1 end
		return nil
	end

	while i <= n do
		if lineStart and state == "code" then
			while source:sub(i, i) == " " or source:sub(i, i) == "\t" do i = i + 1 end
			lineStart = false
			if i > n then break end
		end

		local ch = source:sub(i, i)
		local next2 = source:sub(i, i + 1)
		if state == "code" then
			if ch == "\n" then
				out[#out + 1] = ch
				i = i + 1
				lineStart = true
			elseif next2 == "--" then
				trimCodeLineTail()
				i = i + 2
				local eq, width = longOpen(i)
				if eq ~= nil then
					i = i + width
					longEq = eq
					state = "long_comment"
				else
					state = "line_comment"
				end
			elseif (ch == " " or ch == "\t") and tightPunctuation then
				local j = i
				while source:sub(j, j) == " " or source:sub(j, j) == "\t" do j = j + 1 end
				local prev = #out > 0 and out[#out]:sub(-1) or ""
				local nextChar = source:sub(j, j)
				if tight[prev] or tight[nextChar] then i = j else out[#out + 1] = ch; i = i + 1 end
			elseif ch == "'" or ch == '"' then
				out[#out + 1] = ch
				quote = ch
				state = "quoted"
				i = i + 1
			elseif ch == "[" then
				local eq, width = longOpen(i)
				if eq ~= nil then
					out[#out + 1] = source:sub(i, i + width - 1)
					i = i + width
					longEq = eq
					state = "long_string"
				else
					out[#out + 1] = ch
					i = i + 1
				end
			else
				out[#out + 1] = ch
				i = i + 1
			end
		elseif state == "line_comment" then
			if ch == "\n" then
				out[#out + 1] = ch
				i = i + 1
				state = "code"
				lineStart = true
			else
				i = i + 1
			end
		elseif state == "quoted" then
			out[#out + 1] = ch
			i = i + 1
			if ch == "\\" and i <= n then
				out[#out + 1] = source:sub(i, i)
				if source:sub(i, i) == "\n" then lineStart = false end
				i = i + 1
			elseif ch == quote then
				state = "code"
			end
		elseif state == "long_string" or state == "long_comment" then
			local close = "]" .. longEq .. "]"
			if source:sub(i, i + #close - 1) == close then
				if state == "long_string" then out[#out + 1] = close end
				i = i + #close
				state = "code"
			else
				if state == "long_string" or ch == "\n" then out[#out + 1] = ch end
				i = i + 1
				if ch == "\n" then lineStart = false end
			end
		end
	end
	return table.concat(out)
end

local indentFixture = '  local quoted = "\\n\\tvalue"\n\tlocal long = [=[\n  keep this literal indent\n]=]\n\t--[=[\n  keep this comment body\n]=]\n\treturn quoted\n'
local compactFixture = 'local quoted="\\n\\tvalue"\nlocal long=[=[\n  keep this literal indent\n]=]\n\n\n\nreturn quoted\n'
if stripCodeIndent(indentFixture, true) ~= compactFixture then
	io.stderr:write("Bundle indentation compactor changed string/comment content.\n")
	os.exit(1)
end

-- ---------------------------------------------------------------------------
-- Byte compaction
--
-- The published loader is fetched with a single HttpGet and has a hard byte
-- budget, so the bundler squeezes the module text without changing what it
-- means:
--   * blank lines are dropped,
--   * spaces around binary operators are removed,
--   * trailing commas of table constructors are dropped,
--   * lines that continue an expression are joined.
--
-- Every step is purely syntactic.  String literals are never touched (the
-- scanner marks them first), the assembled bundle is still parsed by the
-- official Luau compiler before it is written, and the E2E suite executes the
-- result, so a mistake here fails loudly instead of shipping.
-- ---------------------------------------------------------------------------

local COMPACT_JOIN_END = {
	[","] = true, ["("] = true, ["{"] = true, ["["] = true,
	["="] = true, ["+"] = true, ["-"] = true, ["*"] = true,
	["/"] = true, ["%"] = true, ["^"] = true, ["<"] = true,
	[">"] = true, ["~"] = true,
}

local function isWordChar(c)
	return c ~= nil and c:match("[%w_]") ~= nil
end

local function isOperandEnd(c)
	return c ~= nil and (isWordChar(c) or c == ")" or c == "]" or c == "}")
end

local function isOperandStart(c)
	return c ~= nil and (isWordChar(c) or c == "(" or c == '"' or c == "'")
end

-- Marks every byte that belongs to a string literal so the compaction never
-- rewrites literal content.
local function scanStrings(text)
	local inString = {}
	local i, n = 1, #text
	while i <= n do
		local c = text:sub(i, i)
		if c == '"' or c == "'" then
			local quote = c
			local j = i + 1
			while j <= n do
				local ch = text:sub(j, j)
				if ch == "\\" then
					j = j + 2
				elseif ch == quote then
					break
				else
					j = j + 1
				end
			end
			for k = i, math.min(j, n) do inString[k] = true end
			i = j + 1
		elseif c == "[" then
			local eq = text:match("^%[(=*)%[", i)
			if eq then
				local close = "]" .. eq .. "]"
				local j = text:find(close, i + 1, true)
				if not j then j = n + 1 end
				for k = i, math.min(j + #close - 1, n) do inString[k] = true end
				i = j + #close
			else
				i = i + 1
			end
		else
			i = i + 1
		end
	end
	return inString
end

-- Removes the single optional space that follows a comma.  A comma already
-- terminates the preceding expression, so the space is pure noise.  The
-- character after the comma is never inspected, which keeps the rule safe for
-- every following token (including `--` comments and unary operators).
local function squeezeCommas(line, inString, base)
	local n = #line
	if n == 0 then return line end
	local out = {}
	local i = 1
	local pendingSpace = false
	while i <= n do
		local c = line:sub(i, i)
		if not inString[base + i] and c == "," then
			out[#out + 1] = ","
			i = i + 1
			while i <= n and line:sub(i, i) == " " do i = i + 1 end
		else
			out[#out + 1] = c
			i = i + 1
		end
	end
	return table.concat(out)
end

local function squeezeOperators(line, inString, base)
	local n = #line
	if n == 0 then return line end
	local drop = {}
	local i = 1
	while i <= n do
		local c = line:sub(i, i)
		local opLen = 0
		if not inString[base + i] then
			if c == "." and line:sub(i + 1, i + 1) == "." and not inString[base + i + 1] then
				opLen = 2
			elseif c:match("[%+%-%*/%%%^<>]") then
				opLen = 1
			end
		end
		if opLen == 0 then
			i = i + 1
		else
			local k = i - 1
			while k >= 0 and line:sub(k, k) == " " do k = k - 1 end
			local left = k >= 0 and line:sub(k, k) or nil
			local j = i + opLen
			while j <= n and line:sub(j, j) == " " do j = j + 1 end
			local right = j <= n and line:sub(j, j) or nil
			local ok = isOperandEnd(left) and isOperandStart(right)
			if ok then
				-- Never let the squeeze create a comment, a `++`, or a mangled
				-- number.
				if left == "-" and right == "-" then ok = false end
				if left == "+" and right == "+" then ok = false end
				if left == "." and right == "." then ok = false end
				if left:match("%d") and right == "." then ok = false end
				if left == "." and right:match("%d") then ok = false end
			end
			if ok then
				for z = k + 1, i - 1 do drop[z] = true end
				for z = i + opLen, j - 1 do drop[z] = true end
			end
			i = j > i and j or (i + 1)
		end
	end
	local removed = false
	for z = 1, n do
		if drop[z] then removed = true break end
	end
	if not removed then return line end
	local out = {}
	for z = 1, n do
		if not drop[z] then out[#out + 1] = line:sub(z, z) end
	end
	return table.concat(out)
end

local function compactSource(text)
	local inString = scanStrings(text)

	local lines = {}
	local lineStart = 1
	local base = 0
	while true do
		local nl = text:find("\n", lineStart, true)
		if not nl then
			lines[#lines + 1] = { text = text:sub(lineStart), base = base }
			break
		end
		lines[#lines + 1] = { text = text:sub(lineStart, nl - 1), base = base }
		base = nl
		lineStart = nl + 1
	end

	-- Drop the trailing comma of a table constructor and squeeze operators.
	for idx = 1, #lines do
		local entry = lines[idx]
		local line = entry.text
		local trimmed = line:match("^(.-)%s*$")
		if #trimmed > 0 and trimmed:sub(-1) == "," and not inString[entry.base + #trimmed] then
			local nxt = lines[idx + 1] and lines[idx + 1].text or ""
			local nxtChar = nxt:match("^%s*(.)")
			if nxtChar == "}" or nxtChar == "]" then
				line = trimmed:sub(1, #trimmed - 1) .. line:sub(#trimmed + 1)
			end
		end
		entry.text = squeezeOperators(line, inString, entry.base)
		entry.text = squeezeCommas(entry.text, inString, entry.base)
	end

	-- Drop blank lines and remember the boundary characters used for joining.
	local kept = {}
	for idx = 1, #lines do
		local line = lines[idx].text
		if line:match("%S") then
			local lastChar = line:match("(%S)%s*$")
			local lastIsCode = lastChar ~= nil and not inString[lines[idx].base + #line]
			kept[#kept + 1] = {
				text = line,
				firstChar = line:match("^%s*(.)"),
				lastChar = lastChar,
				lastIsCode = lastIsCode,
			}
		end
	end

	-- Join continuation lines.
	local out = {}
	local idx = 1
	while idx <= #kept do
		local entry = kept[idx]
		local line = entry.text
		local lastChar = entry.lastChar
		local lastIsCode = entry.lastIsCode
		while idx < #kept do
			local nextEntry = kept[idx + 1]
			local firstChar = nextEntry.firstChar
			-- A line that opens or continues an expression can be joined with
			-- the next one; a closing bracket can always be pulled up.
			local closesNext = firstChar == "}" or firstChar == ")" or firstChar == "]"
			local joinable = lastChar ~= nil and firstChar ~= nil
				and ((COMPACT_JOIN_END[lastChar] == true
					and lastIsCode
					and not (lastChar == "-" and firstChar == "-")
					and not (lastChar == "+" and firstChar == "+")
					and not (lastChar == "," and (firstChar == ")" or firstChar == "]" or firstChar == "}")))
					or closesNext)
			if joinable then
				line = line:match("^(.-)%s*$") .. nextEntry.text:match("^%s*(.*)$")
				lastChar = nextEntry.lastChar
				lastIsCode = nextEntry.lastIsCode
				idx = idx + 1
			else
				break
			end
		end
		out[#out + 1] = line
		idx = idx + 1
	end

	return table.concat(out, "\n")
end

local compactFixtureInput = 'local t = {\n\talpha = 1,\n\tbeta = 2,\n}\nlocal s = "a + b"\nlocal n = 1 + 2\nlocal c = f(\n\tx,\n\ty\n)\nreturn t, s, n, c\n'
local compactFixtureOutput = 'local t = {alpha = 1,beta = 2}\nlocal s = "a + b"\nlocal n = 1+2\nlocal c = f(x,y)\nreturn t,s,n,c'
if compactSource(compactFixtureInput) ~= compactFixtureOutput then
	io.stderr:write("Bundle byte compactor changed module semantics.\n")
	io.stderr:write("expected: " .. string.format("%q", compactFixtureOutput) .. "\n")
	io.stderr:write("actual:   " .. string.format("%q", compactSource(compactFixtureInput)) .. "\n")
	os.exit(1)
end

-- The comma squeeze must never reach inside a string literal.
local commaFixtureInput = 'local a = "x, y"\nlocal b = f(1, 2)\nlocal c = {1, 2}\nreturn a, b, c\n'
local commaFixtureOutput = 'local a = "x, y"\nlocal b = f(1,2)\nlocal c = {1,2}\nreturn a,b,c'
if compactSource(commaFixtureInput) ~= commaFixtureOutput then
	io.stderr:write("Bundle comma squeeze changed module semantics.\n")
	io.stderr:write("expected: " .. string.format("%q", commaFixtureOutput) .. "\n")
	io.stderr:write("actual:   " .. string.format("%q", compactSource(commaFixtureInput)) .. "\n")
	os.exit(1)
end

-- Every module calls `env.require("...")` several times.  Rewriting that to a
-- short local alias keeps the readable source untouched while shaving a few
-- bytes off each call site, which matters for the published loader budget.
-- The rewrite is purely syntactic and skips string literals.
local function aliasRequire(source)
	local inString = scanStrings(source)
	local envName = source:match("return%s+function%s*%(%s*([%a_][%w_]*)%s*%)")
	if not envName then return source end
	local needle = envName .. ".require("
	local out = {}
	local i, n = 1, #source
	while i <= n do
		if not inString[i] and source:sub(i, i + #needle - 1) == needle then
			out[#out + 1] = "req("
			i = i + #needle
		else
			out[#out + 1] = source:sub(i, i)
			i = i + 1
		end
	end
	local body = table.concat(out)
	-- Insert the alias right after the module factory header.
	local header = "return function(" .. envName .. ")"
	local at = body:find(header, 1, true)
	if not at then return source end
	local insertAt = at + #header
	return body:sub(1, insertAt - 1) .. "\nlocal req=" .. envName .. ".require" .. body:sub(insertAt)
end

local aliasFixtureInput = 'return function(env)\n\tlocal P = env.require("ui/primitives")\n\tlocal t = env.require("ui/theme")\n\tlocal s = "env.require("\n\treturn P, t, s\nend\n'
local aliasFixtureOutput = 'return function(env)\nlocal req=env.require\n\tlocal P = req("ui/primitives")\n\tlocal t = req("ui/theme")\n\tlocal s = "env.require("\n\treturn P, t, s\nend\n'
if aliasRequire(aliasFixtureInput) ~= aliasFixtureOutput then
	io.stderr:write("Bundle require alias changed module semantics.\n")
	io.stderr:write("expected: " .. string.format("%q", aliasFixtureOutput) .. "\n")
	io.stderr:write("actual:   " .. string.format("%q", aliasRequire(aliasFixtureInput)) .. "\n")
	os.exit(1)
end

local modules = {}
local totalBytes = 0
for _, path in ipairs(listLua("src")) do
	local id = path:match("^src/(.+)%.lua$") or path:match(".*/src/(.+)%.lua$")
	if id then
		local src = (readAll(path) or ""):gsub("\r\n", "\n"):gsub("%s+$", "")
		local ok, errs = luau.load(src, id)
		if not ok then
			io.stderr:write("Syntax error in " .. id .. ":\n")
			for _, e in ipairs(errs or {}) do
				io.stderr:write(string.format("  line %d: %s\n", e.line or 0, e.msg or "?"))
			end
			os.exit(1)
		end
		local mod = { id = id, source = src, bytes = #src }
		mod.hash = buildIdFn("module", { mod }, "")
		modules[#modules + 1] = mod
		totalBytes = totalBytes + #src
	end
end

if #modules == 0 then
	io.stderr:write("No modules found under src/\n")
	os.exit(1)
end

local boot = (readAll("init.lua") or ""):gsub("\r\n", "\n"):gsub("%s+$", "")
if boot == "" then
	io.stderr:write("init.lua is missing\n")
	os.exit(1)
end
local bootOk, bootErrs = luau.load(boot, "init.lua", { entry = true })
if not bootOk then
	io.stderr:write("Syntax error in init.lua:\n")
	for _, e in ipairs(bootErrs or {}) do
		io.stderr:write(string.format("  line %d: %s\n", e.line or 0, e.msg or "?"))
	end
	os.exit(1)
end

local version = boot:match('local VERSION = "([^"]+)"')
if not version then
	io.stderr:write('init.lua must declare local VERSION = "<semver>"\n')
	os.exit(1)
end
local buildId = buildIdFn(version, modules, boot)

local lines = {}
local lineCursor = 1
local function emit(block)
	lines[#lines + 1] = block
	local startLine = lineCursor
	local _, count = block:gsub("\n", "")
	lineCursor = lineCursor + count + 1
	return startLine, lineCursor - 1
end

emit("-- VS-RBLX " .. version .. " -- Visual Studio Code for Roblox (100% Luau).")
emit("-- Build " .. buildId)
emit("--")
emit("-- Generated by tools/bundle.lua. Do not edit: change src/ and rebuild.")
emit(string.format("-- %d modules, %d bytes of source.", #modules, totalBytes))
emit("--")
emit("-- Usage:")
emit("--     " .. loaderCommand.command)
emit("--")
-- The per-module sizes are informational only, so they are packed onto a few
-- wrapped lines instead of costing one header line per module.
do
	local packed = {}
	for _, mod in ipairs(modules) do
		packed[#packed + 1] = string.format("%s:%d", mod.id, mod.bytes)
	end
	local line = "-- modules:"
	local out = {}
	for _, entry in ipairs(packed) do
		if #line + #entry + 1 > 100 then
			out[#out + 1] = line
			line = "-- " .. entry
		else
			line = line .. " " .. entry
		end
	end
	out[#out + 1] = line
	for _, l in ipairs(out) do emit(l) end
end
emit("")
emit(string.format("local __VSRBLX_BUILD = %q", buildId))
emit("local __VSRBLX_MODULES = {}")
emit("")

for _, mod in ipairs(modules) do
	emit("-- " .. mod.id)
	emit(string.format('__VSRBLX_MODULES[%q] = (function()', mod.id))
	mod.startLine, mod.endLine = emit(compactSource(stripCodeIndent(aliasRequire(mod.source), true)))
	emit("end)()")
	emit("")
end

emit("-- bootstrap")
local bootStart, bootEnd = emit(compactSource(stripCodeIndent(boot, true)))
emit("")

local bundleText = table.concat(lines, "\n")
local localScriptText = "--!nocheck\n-- VS-RBLX Standalone LocalScript (StarterPlayerScripts / StarterGui)\n" .. bundleText
local MAX_LOADER_BYTES = 990000
if #bundleText > MAX_LOADER_BYTES then
	io.stderr:write(string.format(
		"Bundle is %d bytes; the direct HttpGet/loadstring safety budget is %d bytes. Reduce source or improve bundle compaction before publishing.\n",
		#bundleText,
		MAX_LOADER_BYTES
	))
	os.exit(1)
end

local parsedOk, parsedErrs = luau.load(bundleText, "dist/vsrblx.lua", { entry = true })
if not parsedOk then
	io.stderr:write("Assembled bundle failed syntax check:\n")
	for _, e in ipairs(parsedErrs or {}) do
		io.stderr:write(string.format("  dist/vsrblx.lua:%d: %s\n", e.line or 0, e.msg or "?"))
	end
	os.exit(1)
end

local manifestParts = {
	'{"format":"vsrblx-build","version":1,',
	string.format('"buildId":%q,', buildId),
	string.format('"bootstrap":{"sourceStartLine":%d,"sourceEndLine":%d},', bootStart, bootEnd),
	'"modules":[',
}
for i, mod in ipairs(modules) do
	manifestParts[#manifestParts + 1] = (i > 1 and "," or "") .. string.format(
		'{"id":%q,"bytes":%d,"hash":%q,"sourceStartLine":%d,"sourceEndLine":%d}',
		mod.id, mod.bytes, mod.hash, mod.startLine, mod.endLine
	)
end
manifestParts[#manifestParts + 1] = "]}\n"
local manifestText = table.concat(manifestParts)

if checkOnly then
	for path, expected in pairs({
		["dist/vsrblx.lua"] = bundleText,
		["dist/vsrblx.localscript.lua"] = localScriptText,
		["dist/vsrblx.manifest.json"] = manifestText,
	}) do
		local cur = readAll(path)
		if not cur or cur:gsub("\r\n", "\n") ~= expected then
			io.stderr:write(path .. " is stale; run luajit tools/bundle.lua\n")
			os.exit(1)
		end
	end
	print("Bundle and manifest are up to date: " .. buildId)
	return
end

os.execute("mkdir -p dist")
assert(writeAll("dist/vsrblx.lua", bundleText))
assert(writeAll("dist/vsrblx.localscript.lua", localScriptText))
assert(writeAll("dist/vsrblx.manifest.json", manifestText))
print(string.format("dist/vsrblx.lua written: %d modules, %d bytes (%s)", #modules, #bundleText, buildId))
