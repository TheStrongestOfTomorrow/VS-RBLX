-- In-client interaction smoke test for the remaining Roblox-client gates.
--
-- The v3 gates need a real Roblox client. This runner performs the same
-- non-destructive interactions the UI triggers (viewlet switches, AI sidebar,
-- bottom panel, split editor, Play-While-Coding dock, command palette, modal
-- bounds, read-only UAI probe, geometry audit) and reports what actually
-- happened in the live client. It never marks a checklist item as verified:
-- only a human reviewing the screen can close a gate.
return function(env)
	local M = {}

	local function safeCall(fn, ...)
		if type(fn) ~= "function" then return false, "unavailable" end
		local ok, result = pcall(fn, ...)
		if not ok then return false, tostring(result) end
		return true, result
	end

	local function find(root, name)
		if not root then return nil end
		local ok, found = pcall(function() return root:FindFirstChild(name, true) end)
		if ok then return found end
		return nil
	end

	local function withinViewport(rect, vp)
		if not rect then return false end
		return rect.x >= vp.x - 1
			and rect.y >= vp.y - 1
			and rect.x + rect.w <= vp.x + vp.width + 1
			and rect.y + rect.h <= vp.y + vp.height + 1
	end

	-- ctx = { root, commands, responsive, codeStore, window, overlay, uaiAdapter, hitAudit }
	function M.run(ctx)
		ctx = ctx or {}
		local steps = {}
		local function record(id, label, ok, detail)
			steps[#steps + 1] = { id = id, label = label, ok = ok and true or false, detail = tostring(detail or "") }
		end

		local responsive = ctx.responsive
		local vp = responsive and responsive.usableRect(6) or { x = 0, y = 0, width = 0, height = 0 }
		local viewport = responsive and responsive.viewport or nil
		local touchDevice = false
		if responsive then
			local okTouch, result = pcall(function() return responsive.isTouchDevice() end)
			if okTouch then touchDevice = result == true end
		end

		-- 1. The workbench window is on screen and inside the usable viewport.
		local window = find(ctx.root, "VSCodeWindow")
		if window then
			local pos, size = window.AbsolutePosition, window.AbsoluteSize
			local ok = window.Visible == true and withinViewport({ x = pos.X, y = pos.Y, w = size.X, h = size.Y }, vp)
			record("window.visible", "Workbench window is visible inside the viewport", ok,
				string.format("pos %.0f,%.0f size %.0fx%.0f", pos.X, pos.Y, size.X, size.Y))
		else
			record("window.visible", "Workbench window is visible inside the viewport", false, "VSCodeWindow not found")
		end

		-- 2. Workspace viewlets switch.
		local commands = ctx.commands
		if commands then
			local ok, err = safeCall(commands.run, "view.explorer")
			local explorer = find(ctx.root, "ExplorerViewlet")
			record("viewlet.switch", "Workspace viewlet opens", ok and explorer ~= nil and explorer.Visible == true,
				ok and (explorer and explorer.Visible and "explorer visible" or "explorer not visible") or tostring(err))
		end

		-- 3. The integrated AI sidebar toggles (the panel may start open or closed).
		if commands then
			local sidebar = find(ctx.root, "AIChatSidebar")
			local before = sidebar ~= nil and sidebar.Visible == true
			local okOpen, errOpen = safeCall(commands.run, "ai.toggleChat")
			local after = sidebar ~= nil and sidebar.Visible == true
			local changed = okOpen and before ~= after
			record("ai.sidebar", "Integrated AI sidebar toggles", changed,
				changed and (after and "sidebar opened" or "sidebar closed") or tostring(errOpen))
			if changed then safeCall(commands.run, "ai.toggleChat") end
		end

		-- 4. The bottom panel toggles.
		if commands then
			local panel = find(ctx.root, "BottomPanelContainer")
			local before = panel ~= nil and panel.Visible == true
			local okOpen, errOpen = safeCall(commands.run, "workbench.togglePanel")
			local after = panel ~= nil and panel.Visible == true
			local changed = okOpen and before ~= after
			record("panel.toggle", "Bottom panel toggles", changed,
				changed and (after and "panel opened" or "panel closed") or tostring(errOpen))
			if changed then safeCall(commands.run, "workbench.togglePanel") end
		end

		-- 5. The split editor keeps a usable editor lane.
		local codeStore = ctx.codeStore
		if codeStore then
			local ok, err = safeCall(codeStore.toggleSplit)
			local stack = find(ctx.root, "MainEditorAndPanelStack")
			local lane = stack and stack.AbsoluteSize.X or 0
			local okLane = ok and lane > 0
			record("editor.split", "Split editor keeps a positive editor lane", okLane,
				okLane and string.format("lane %.0fpx", lane) or tostring(err))
			if ok then safeCall(codeStore.toggleSplit) end
		end

		-- 6. Play-While-Coding keeps the dock inside the safe area.
		local win = ctx.window
		if win and type(win.setPlayWhileCoding) == "function" then
			local ok, err = safeCall(win.setPlayWhileCoding, true)
			local dock = find(ctx.root, "VSCodeWindow")
			local inside = false
			if dock then
				local pos, size = dock.AbsolutePosition, dock.AbsoluteSize
				inside = withinViewport({ x = pos.X, y = pos.Y, w = size.X, h = size.Y }, vp)
			end
			record("play.dock", "Play-While-Coding dock stays inside the safe area", ok and inside, ok and (inside and "dock inside" or "dock outside") or tostring(err))
			safeCall(win.setPlayWhileCoding, false)
		end

		-- 7. The command palette opens and closes.
		if commands then
			local ok, err = safeCall(commands.run, "workbench.commandPalette")
			local palette = find(ctx.root, "CommandPaletteCard") or find(ctx.root, "PaletteModal")
			local opened = palette ~= nil and palette.Visible == true
			record("palette.open", "Command palette opens", ok and opened, opened and "palette visible" or tostring(err))
			if ctx.overlay then safeCall(ctx.overlay.closeModal) end
		end

		-- 8. Dialogs stay inside the usable viewport.
		if ctx.overlay and type(ctx.overlay.prompt) == "function" then
			local ok = safeCall(ctx.overlay.prompt, { title = "Client smoke prompt", message = "Bounds check" })
			local modal = find(ctx.root, "PromptModal")
			local inside = false
			if modal then
				local pos, size = modal.AbsolutePosition, modal.AbsoluteSize
				inside = withinViewport({ x = pos.X, y = pos.Y, w = size.X, h = size.Y }, vp)
			end
			record("modal.bounds", "Prompt dialog stays inside the viewport", ok and inside, inside and "prompt inside" or "prompt outside")
			safeCall(ctx.overlay.closeModal)
		end

		-- 9. The read-only Project UAI probe reports the client state.
		if ctx.uaiAdapter and type(ctx.uaiAdapter.inspect) == "function" then
			local ok, state = safeCall(ctx.uaiAdapter.inspect)
			local status = ok and type(state) == "table" and tostring(state.status or "unknown") or "unavailable"
			record("uai.probe", "Project UAI state probe", true, "status " .. status)
		end

		-- 10. The runtime geometry audit measures the live workbench. Targets
		-- below the accessibility floor (24px) fail the check; the remaining
		-- sub-44px advisories are reported without failing the run.
		if ctx.hitAudit and type(ctx.hitAudit.audit) == "function" then
			-- The accessibility floor applies to the compact touch layout only.
			local floor = 0
			if ctx.responsive then
				local okTouch, touch = pcall(function() return ctx.responsive.isTouchDevice() end)
				if okTouch and touch == true then
					local vp = ctx.responsive.viewport
					if (vp.X < 860) or (vp.Y < 540) then floor = 24 end
				end
			end
			if ctx.checklist and type(ctx.checklist.setContext) == "function" and viewport then
				safeCall(ctx.checklist.setContext, {
					viewport = string.format("%dx%d", math.floor(viewport.X), math.floor(viewport.Y)),
					touch = touchDevice,
					mode = floor > 0 and "compact-touch" or "desktop",
				})
			end
			local ok, report = safeCall(ctx.hitAudit.audit, ctx.root, { label = "VS-RBLX workbench", minFloor = floor })
			local findings = ok and type(report) == "table" and #(report.findings or {}) or 0
			local blocking = (ok and type(report) == "table") and (tonumber(report.blocking) or 0) or 0
			local advisory = (ok and type(report) == "table") and (tonumber(report.advisory) or 0) or 0
			record("layout.audit", "Runtime layout audit", blocking == 0,
				string.format("%d finding(s), %d blocking, %d advisory", findings, blocking, advisory))
		end

		local passed = 0
		for _, entry in ipairs(steps) do
			if entry.ok then passed = passed + 1 end
		end
		return {
			steps = steps,
			total = #steps,
			passed = passed,
			failed = #steps - passed,
		}
	end

	function M.summarize(report)
		if type(report) ~= "table" then return "No smoke report available." end
		local lines = {}
		for _, entry in ipairs(report.steps or {}) do
			lines[#lines + 1] = string.format("[%s] %s - %s", entry.ok and "ok" or "FAIL", entry.label, entry.detail)
		end
		lines[#lines + 1] = string.format("%d/%d interaction checks passed", report.passed or 0, report.total or 0)
		return table.concat(lines, "\n")
	end

	return M
end
