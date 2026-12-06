-- Authentic VS Code 22px Bottom Status Bar.
--
-- Left: remote/host indicator, branch switcher, sync, eyedropper picker,
-- error/warning counts, TODO counter and Roblox-client validation progress.
-- Right: cursor position, indentation, encoding and language mode.
--
-- Every entry is drawn with the monochrome codicon library (never emoji) and
-- uses the shared status-bar typography so the bar reads like VS Code's.
return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local icons = env.require("ui/icons")
	local overlay = env.require("ui/overlay")
	local caps = env.require("runtime/caps")
	local fsx = env.require("runtime/fsx")
	local config = env.require("runtime/config")
	local languages = env.require("runtime/languages")
	local codeStore = env.require("runtime/code_store")
	local diagnostics = env.require("runtime/diagnostics")
	local todoScanner = env.require("runtime/todo_scanner")
	local gitState = env.require("runtime/git_state")
	local githubSync = env.require("tools/github_sync")
	local commands = env.require("runtime/command_catalog")
	local clientValidation = env.require("runtime/client_validation")

	local M = {}

	function M.new(parent)
		local h = theme.sizes.statusBar
		local bar = P.frame(parent, {
			name = "StatusBar",
			size = UDim2.new(1, 0, 0, h),
			pos = UDim2.new(0, 0, 1, -h),
			bg = theme.color.statusBar,
			zIndex = 30,
		})

		local leftRow = P.frame(bar, {
			name = "StatusLeft",
			size = UDim2.new(0.60, 0, 1, 0),
			zIndex = 31,
		})
		P.list(leftRow, Enum.FillDirection.Horizontal, 0, Enum.HorizontalAlignment.Left, Enum.VerticalAlignment.Center)

		local rightRow = P.frame(bar, {
			name = "StatusRight",
			size = UDim2.new(0.40, -8, 1, 0),
			pos = UDim2.new(0.60, 0, 0, 0),
			zIndex = 31,
		})
		P.list(rightRow, Enum.FillDirection.Horizontal, 0, Enum.HorizontalAlignment.Right, Enum.VerticalAlignment.Center)

		-- A status-bar entry: a flat button that holds an optional codicon plus
		-- a text run, mirroring VS Code's compact pill-free indicators.
		local function statusItem(parentEl, name, width, order, onClick)
			local btn = P.button(parentEl, {
				name = name,
				size = UDim2.fromOffset(width, h),
				color = theme.color.statusBarText,
				text = "",
				order = order,
				zIndex = 32,
				onClick = onClick,
			})
			return btn
		end

		local function itemGlyph(btn, iconName, x, color, size)
			size = size or 14
			local holder = P.frame(btn, {
				name = "Glyph",
				size = UDim2.fromOffset(size, size),
				pos = UDim2.fromOffset(x, math.floor((h - size) / 2)),
				zIndex = 33,
			})
			icons.codicon(holder, iconName, size, color or theme.color.statusBarText, 33)
			return holder
		end

		local function itemText(btn, text, x, width, align)
			local lbl = P.label(btn, {
				name = "Text",
				size = UDim2.fromOffset(width, h),
				pos = UDim2.fromOffset(x, 0),
				text = text,
				textSize = theme.type.status,
				color = theme.color.statusBarText,
				alignX = align or Enum.TextXAlignment.Left,
				truncate = true,
				zIndex = 33,
			})
			return lbl
		end

		-- Remote / host indicator (VS Code's left-most status item).
		local hostPill = statusItem(leftRow, "HostBadge", 150, 1, function() commands.run("view.extensions") end)
		hostPill.BackgroundColor3 = theme.color.statusBarRemote
		hostPill.BackgroundTransparency = 0
		local hostGlyph = itemGlyph(hostPill, "terminal", 6)
		local hostText = itemText(hostPill, "", 24, 120)

		-- Source control branch.
		local branchBtn = statusItem(leftRow, "BranchBadge", 120, 2, function()
			commands.run("github.switchBranch")
		end)
		local branchGlyph = itemGlyph(branchBtn, "gitBranch", 6)
		local branchText = itemText(branchBtn, "main", 24, 92)

		-- Sync / clone.
		local syncBtn = statusItem(leftRow, "SyncBadge", 116, 3, function()
			if gitState.repo then
				commands.run("github.pull")
			else
				commands.run("github.clone")
			end
		end)
		local syncGlyph = itemGlyph(syncBtn, "sync", 6)
		local syncText = itemText(syncBtn, "Sync GitHub", 24, 88)

		-- Roblox instance eyedropper.
		local pickerBtn = statusItem(leftRow, "EyedropperBadge", 62, 4, function()
			commands.run("roblox.pickInstance")
		end)
		local pickerGlyph = itemGlyph(pickerBtn, "target", 6)
		local pickerText = itemText(pickerBtn, "Pick", 24, 34)

		-- Problems: error and warning counters side by side.
		local problemsBtn = statusItem(leftRow, "ProblemsBadge", 74, 5, function()
			commands.run("view.problems")
		end)
		local errGlyph = itemGlyph(problemsBtn, "error", 6)
		local errText = itemText(problemsBtn, "0", 24, 20, Enum.TextXAlignment.Center)
		local warnGlyph = itemGlyph(problemsBtn, "warning", 46)
		local warnText = itemText(problemsBtn, "0", 64, 20, Enum.TextXAlignment.Center)

		-- TODO / FIXME counter.
		local todosBtn = statusItem(leftRow, "TodosBadge", 82, 6, function()
			commands.run("view.todos")
		end)
		local todoGlyph = itemGlyph(todosBtn, "todo", 6)
		local todoText = itemText(todosBtn, "0 TODO", 24, 54)

		-- Roblox-client validation progress: the remaining v3 gates are only
		-- closable in a real client, so the status bar keeps them visible.
		local clientChecksBtn = statusItem(leftRow, "ClientChecksBadge", 112, 7, function()
			commands.run("workbench.clientValidation")
		end)
		local clientGlyph = itemGlyph(clientChecksBtn, "flask", 6)
		local clientText = itemText(clientChecksBtn, "0/0 checks", 24, 84)

		local function refreshClientChecks()
			local progress = clientValidation.progress()
			clientText.Text = string.format("%d/%d checks", progress.reviewed, progress.total)
			local tint = progress.pending > 0 and theme.color.warn or theme.color.good
			clientText.TextColor3 = tint
			clientGlyph:ClearAllChildren()
			icons.codicon(clientGlyph, "flask", 14, tint, 33)
		end
		refreshClientChecks()
		clientValidation.changed:connect(refreshClientChecks)

		-- Cursor position.
		local cursorLbl = statusItem(rightRow, "CursorBadge", 92, 1, function()
			commands.run("editor.gotoLine")
		end)
		local cursorText = itemText(cursorLbl, "Ln 1, Col 1", 6, 82)

		-- Indentation.
		local indentBtn = statusItem(rightRow, "IndentBadge", 78, 2, function()
			local cur = config.get("editor.insertSpaces", true)
			config.set("editor.insertSpaces", not cur)
		end)
		local indentText = itemText(indentBtn, "Spaces: 4", 6, 68)

		-- Encoding.
		local utfLbl = P.label(rightRow, {
			size = UDim2.fromOffset(48, h),
			text = "UTF-8",
			textSize = theme.type.status,
			color = theme.color.statusBarText,
			alignX = Enum.TextXAlignment.Center,
			order = 3,
			zIndex = 32,
		})

		-- Language mode picker.
		local langBtn = statusItem(rightRow, "LanguageBadge", 92, 4)
		local langText = itemText(langBtn, "Luau", 6, 82)
		langBtn.Activated:Connect(function()
			local doc = codeStore.active()
			if not doc then return end
			local menuItems = {}
			for _, lang in ipairs(languages.list) do
				menuItems[#menuItems + 1] = {
					label = lang.name,
					shortcut = "." .. (lang.extensions[1] or ""),
					onClick = function()
						codeStore.setLanguage(doc.id, lang.id)
					end,
				}
			end
			local p = langBtn.AbsolutePosition
			overlay.dropdown(math.max(12, p.X - 90), math.max(20, p.Y - (#menuItems * 24 + 14)), menuItems, 185)
		end)

		local function refresh()
			local doc = codeStore.active()
			if doc then
				cursorText.Text = string.format("Ln %d, Col %d", doc.view.line or 1, doc.view.col or 1)
				langText.Text = languages.get(doc.langId).name
			else
				cursorText.Text = "Ln 1, Col 1"
				langText.Text = "Luau"
			end

			hostText.Text = string.format("%s | %s",
				caps.executor:sub(1, 10),
				fsx.isBackedByDisk() and "Disk" or "Mem")

			local spaces = config.get("editor.insertSpaces", true)
			local tabSz = tonumber(config.get("editor.tabSize", 4)) or 4
			indentText.Text = spaces and ("Spaces: " .. tostring(tabSz)) or ("Tab Size: " .. tostring(tabSz))

			local st = gitState.status()
			local branchLabel = st.branch or "main"
			if st.repo then
				branchLabel = branchLabel .. (st.total > 0 and "*" or "")
			end
			branchText.Text = branchLabel

			if githubSync.busy then
				syncText.Text = "Syncing..."
			elseif st.repo then
				syncText.Text = st.repo:match("([^/]+)$")
			else
				syncText.Text = "Clone Repo"
			end

			local _, errs, warns = diagnostics.all()
			errText.Text = tostring(errs)
			warnText.Text = tostring(warns)
			refreshClientChecks()

			local _, todoCounts = todoScanner.scanAll()
			todoText.Text = string.format("%d TODO", todoCounts.total or 0)
		end

		codeStore.changed:connect(refresh)
		codeStore.cursorChanged:connect(refresh)
		diagnostics.changed:connect(refresh)
		todoScanner.changed:connect(refresh)
		gitState.changed:connect(refresh)
		githubSync.progress:connect(refresh)
		config.changed:connect(refresh)
		theme.changed:connect(function()
			bar.BackgroundColor3 = theme.color.statusBar
			hostPill.BackgroundColor3 = theme.color.statusBarRemote
			for _, w in ipairs({ hostText, branchText, syncText, pickerText, errText, warnText, todoText, clientText, cursorText, indentText, utfLbl, langText }) do
				w.TextColor3 = theme.color.statusBarText
			end
			for _, holder in ipairs({ hostGlyph, branchGlyph, syncGlyph, pickerGlyph, errGlyph, warnGlyph, todoGlyph }) do
				holder:ClearAllChildren()
			end
			icons.codicon(hostGlyph, "terminal", 14, theme.color.statusBarText, 33)
			icons.codicon(branchGlyph, "gitBranch", 14, theme.color.statusBarText, 33)
			icons.codicon(syncGlyph, "sync", 14, theme.color.statusBarText, 33)
			icons.codicon(pickerGlyph, "target", 14, theme.color.statusBarText, 33)
			icons.codicon(errGlyph, "error", 14, theme.color.statusBarText, 33)
			icons.codicon(warnGlyph, "warning", 14, theme.color.statusBarText, 33)
			icons.codicon(todoGlyph, "todo", 14, theme.color.statusBarText, 33)
			refreshClientChecks()
		end)

		refresh()

		local function reflowStatus(barW)
			local w = tonumber(barW) or bar.AbsoluteSize.X
			if w <= 0 then w = 980 end
			local ultra = w < 480
			local medium = w < 720
			todosBtn.Visible = not medium
			syncBtn.Visible = not medium
			pickerBtn.Visible = not ultra
			utfLbl.Visible = not medium
			indentBtn.Visible = not ultra
			hostPill.Visible = not ultra
			clientChecksBtn.Visible = not medium
			if ultra then
				-- Below ~480px only the branch, the diagnostics counters and the
				-- cursor position survive; anything else would overlap.
				leftRow.Size = UDim2.new(0.50, 0, 1, 0)
				rightRow.Size = UDim2.new(0.50, -6, 1, 0)
				rightRow.Position = UDim2.new(0.50, 0, 0, 0)
			else
				leftRow.Size = UDim2.new(0.60, 0, 1, 0)
				rightRow.Size = UDim2.new(0.40, -8, 1, 0)
				rightRow.Position = UDim2.new(0.60, 0, 0, 0)
			end
		end

		return {
			root = bar,
			branchButton = branchBtn,
			refresh = refresh,
			reflow = reflowStatus,
		}
	end

	return M
end
