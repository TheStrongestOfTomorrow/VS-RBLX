-- Canonical VS-RBLX loader command (`tools/loader_command.lua`).
--
-- Single source of truth for the loader command published in `README.md`,
-- `AGENTS.md`, the `init.lua` header and the generated bundle header.
-- `tools/check_loader.lua` (and the loader suite in `test/run.lua`) fail the build
-- whenever a published copy drifts away from the strings below, so the command a
-- user copies can never silently differ from the one that is verified.
--
-- Why the command ends with `--`:
--
-- Roblox executor consoles routinely append stray characters to a pasted line --
-- most commonly the closing `"` emitted by their auto-close-quote helper.  A
-- stray quote leaves the URL literal unterminated, so the client rejects the whole
-- paste *before any of our code runs* and reports:
--
--     Expected identifier when parsing expression, got malformed string
--
-- A trailing line comment swallows whatever the console appends, so the published
-- command parses whether the client hands it over untouched or tacks characters
-- onto the end.  The comment is intentionally empty: it has to stay the last thing
-- on the line and must never contain a quote of its own.
--
-- `bare` is the same command without the paste guard.  It is kept only so the
-- regression gate can prove that the guard is precisely what fixes the reported
-- client failure.

local URL = "https://raw.githubusercontent.com/TheStrongestOfTomorrow/VS-RBLX/main/dist/vsrblx.lua"

local BARE = 'loadstring(game:HttpGet("' .. URL .. '"))()'
local COMMAND = BARE .. "--"

return {
	url = URL,
	bare = BARE,
	command = COMMAND,
}
