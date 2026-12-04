-- Roblox-client validation modal (v3 gates) with a runtime tap-target audit.
--
-- The remaining v3 acceptance gates need a real Roblox client. This modal lets
-- the user work through the outstanding checks in-client, run a live geometry
-- audit of the mounted workbench, and export a reviewable report. Headless
-- tests cover the checklist model, persistence, the audit maths, and the UI
-- wiring; the pass/fail marks themselves can only be set by a human in-client.
return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local overlay = env.require("ui/overlay")
	local fsx = env.require("runtime/fsx")
	local checklist = env.require("runtime/client_validation")
	local hitAudit = env.require("runtime/hit_audit")
	local uaiAdapter = env.require("ai/uai_adapter")
	local extensionHub = env.require("runtime/extension_hub")
	local clientSmoke = env.require("runtime/client_smoke")
	local responsive = env.require("ui/responsive")

	local ROW_HEIGHT = 122
	local REPORT_FILE = "validation/client_report.txt"

	local STATUS_COLORS = {
		pending = theme.color.muted,
		pass = theme.color.good,
		fail = theme.color.bad,
		skip = theme.color.warn,
	}

	local M = { lastAudit = nil }

	local function statusColor(status)
		return STATUS_COLORS[status] or theme.color.muted
	end

	local function progressText()
		local progress = checklist.progress()
		return string.format("Reviewed %d/%d - pass %d, fail %d, skip %d, pending %d",
			progress.reviewed, progress.total, progress.passed, progress.failed,
			progress.skipped, progress.pending)
	end

	local function refreshHeader(header, summary)
		header.Text = progressText()
		header.TextColor3 = theme.color.muted
		if summary then summary.Text = summary end
	end

	local function buildRow(parent, item, order)
		local row = P.frame(parent, {
			name = "ValidationRow_" .. item.id,
			size = UDim2.new(1, -6, 0, ROW_HEIGHT),
			pos = UDim2.fromOffset(0, 0),
			bg = theme.color.inputBg,
			transparency = 0.25,
			radius = 4,
			order = order,
			zIndex = 240,
		})
		P.pad(row, 6, 8, 6, 8)

		P.label(row, {
			name = "ValidationTitle",
			size = UDim2.new(1, -8, 0, 18),
			text = item.title,
			bold = true,
			textSize = 12,
			color = theme.color.tabActiveText,
			zIndex = 241,
		})

		P.label(row, {
			name = "ValidationSteps",
			size = UDim2.new(1, -8, 0, 30),
			pos = UDim2.fromOffset(0, 20),
			text = item.steps,
			wrap = true,
			textSize = 11,
			color = theme.color.muted,
			zIndex = 241,
		})

		local buttons = P.frame(row, {
			name = "ValidationButtons",
			size = UDim2.new(1, -8, 0, 26),
			pos = UDim2.fromOffset(0, 52),
			zIndex = 241,
		})
		P.list(buttons, Enum.FillDirection.Horizontal, 4, Enum.HorizontalAlignment.Left)

		local statusLabel = nil
		local function statusButton(label, status, width)
			local button = P.button(buttons, {
				name = "ValidationSet_" .. item.id .. "_" .. label,
				size = UDim2.fromOffset(width or 52, 24),
				bg = (item.status == status) and statusColor(status) or theme.color.inputBg,
				hoverBg = statusColor(status),
				color = theme.color.sideBarText,
				text = label,
				textSize = 11,
				radius = 4,
				order = 1,
				zIndex = 242,
				onClick = function()
					checklist.setStatus(item.id, status)
					item.status = status
					if statusLabel then
						statusLabel.Text = status:upper()
						statusLabel.TextColor3 = statusColor(status)
					end
					for _, child in ipairs(buttons:GetChildren()) do
						local prefix = "ValidationSet_" .. item.id .. "_"
						if child.Name:sub(1, #prefix) == prefix then
							local wanted = child.Name:sub(#prefix + 1)
							local active = (wanted == status)
							child.BackgroundColor3 = active and statusColor(wanted) or theme.color.inputBg
						end
					end
				end,
			})
			return button
		end

		statusButton("Pass", "pass", 54)
		statusButton("Fail", "fail", 54)
		statusButton("Skip", "skip", 54)
		statusButton("Reset", "pending", 60)

		statusLabel = P.label(row, {
			name = "ValidationStatus",
			size = UDim2.new(1, -8, 0, 16),
			pos = UDim2.fromOffset(0, 82),
			text = item.status:upper(),
			bold = true,
			textSize = 10,
			color = statusColor(item.status),
			zIndex = 241,
		})

		local noteWrap, noteBox = P.input(row, {
			name = "ValidationNote",
			size = UDim2.new(1, -8, 0, 24),
			pos = UDim2.fromOffset(0, 100),
			value = item.note or "",
			placeholder = "Note (optional)",
			textSize = 11,
			zIndex = 241,
			onChange = function(value)
				checklist.setNote(item.id, value, { defer = true })
			end,
			onFocusLost = function(value)
				checklist.setNote(item.id, value)
			end,
		})
		noteWrap.BackgroundTransparency = 0
		noteBox.TextSize = 11
		return row
	end

	-- Opens the validation modal. `opts.root` is the GUI tree to audit.
	function M.open(opts)
		opts = opts or {}
		if not overlay.layer then return false end
		local card, backdrop = overlay.openModal("ClientValidationModal", 620, 520)
		if not card then return false end
		P.pad(card, 10, 12, 10, 12)

		P.label(card, {
			name = "ValidationTitle",
			size = UDim2.new(1, -8, 0, 20),
			text = "ROBLOX CLIENT VALIDATION",
			bold = true,
			textSize = 13,
			color = theme.color.tabActiveText,
			zIndex = 241,
		})

		local header = P.label(card, {
			name = "ValidationProgress",
			size = UDim2.new(1, -8, 0, 16),
			pos = UDim2.fromOffset(0, 22),
			text = progressText(),
			textSize = 11,
			color = theme.color.muted,
			zIndex = 241,
		})

		local summary = P.label(card, {
			name = "ValidationAuditSummary",
			size = UDim2.new(1, -8, 0, 16),
			pos = UDim2.fromOffset(0, 40),
			text = "Run the tap-target audit to measure the mounted workbench in this client.",
			textSize = 11,
			color = theme.color.muted,
			zIndex = 241,
		})

		local toolbar = P.frame(card, {
			name = "ValidationToolbar",
			size = UDim2.new(1, -8, 0, 28),
			pos = UDim2.fromOffset(0, 60),
			zIndex = 241,
		})
		P.list(toolbar, Enum.FillDirection.Horizontal, 6, Enum.HorizontalAlignment.Left)

		local function rebuild()
			local progress = checklist.progress()
			refreshHeader(header)
			header.Text = string.format("Reviewed %d/%d - pass %d, fail %d, skip %d, pending %d",
				progress.reviewed, progress.total, progress.passed, progress.failed,
				progress.skipped, progress.pending)
		end

		P.button(toolbar, {
			name = "ValidationRunAuditBtn",
			size = UDim2.fromOffset(126, 26),
			bg = theme.color.accent,
			color = Color3.fromRGB(255, 255, 255),
			bold = true,
			text = "▶ Run tap audit",
			textSize = 11,
			radius = 4,
			order = 1,
			zIndex = 242,
			onClick = function()
				-- The 24px accessibility floor only applies where the workbench
				-- runs its compact touch layout; desktop-sized layouts keep the
				-- mouse-oriented chrome and report sub-44px targets as advisories.
				local floor = 0
				local okTouch, touch = pcall(function() return responsive.isTouchDevice() end)
				if okTouch and touch == true then
					local vp = responsive.viewport
					if (vp.X < 860) or (vp.Y < 540) then floor = 24 end
				end
				-- Record which client session produced the audit so the exported
				-- report documents the viewport it was measured on.
				local vp = responsive.viewport
				checklist.setContext({
					viewport = string.format("%dx%d", math.floor(vp.X), math.floor(vp.Y)),
					touch = floor > 0,
					mode = floor > 0 and "compact-touch" or "desktop",
				})
				local report = hitAudit.audit(opts.root, { label = "VS-RBLX workbench", minFloor = floor })
				M.lastAudit = report
				checklist.setAudit(report)
				summary.Text = hitAudit.summarize(report)
				-- Blocking findings (below the accessibility floor) warn, the
				-- remaining sub-44px advisories are informational.
				local blocking = tonumber(report.blocking) or 0
				local advisory = tonumber(report.advisory) or 0
				local toastKind = "good"
				if blocking > 0 then
					toastKind = "warn"
				elseif advisory > 0 then
					toastKind = "info"
				end
				overlay.toast(summary.Text, toastKind, 5)
			end,
		})

		P.button(toolbar, {
			name = "ValidationSmokeBtn",
			size = UDim2.fromOffset(118, 26),
			bg = theme.color.inputBg,
			hoverBg = theme.color.accent,
			text = "Run smoke test",
			textSize = 11,
			radius = 4,
			order = 2,
			zIndex = 242,
			onClick = function()
				local ctx = opts.smokeContext
				if type(ctx) ~= "table" then
					overlay.toast("The smoke runner is unavailable in this build", "bad", 4)
					return
				end
				local report = clientSmoke.run(ctx)
				checklist.setSmoke(report)
				local okCount = report.passed or 0
				summary.Text = string.format("In-client smoke: %d/%d interaction checks passed", okCount, report.total or 0)
				summary.TextColor3 = (report.failed or 0) > 0 and theme.color.warn or theme.color.good
				overlay.toast(summary.Text, (report.failed or 0) > 0 and "warn" or "good", 5)
			end,
		})

		P.button(toolbar, {
			name = "ValidationUaiProbeBtn",
			size = UDim2.fromOffset(104, 26),
			bg = theme.color.inputBg,
			hoverBg = theme.color.accent,
			text = "Probe UAI",
			textSize = 11,
			radius = 4,
			order = 3,
			zIndex = 242,
			onClick = function()
				-- Read-only probe: it never downloads, compiles, or starts Project UAI.
				local state = uaiAdapter.inspect()
				summary.Text = string.format("Project UAI: %s - %s",
					tostring(state.status or "unknown"),
					tostring(state.reason or ("v" .. tostring(state.version or "?") .. " / SDK " .. tostring(state.sdkVersion or "?"))))
				summary.TextColor3 = state.compatible and theme.color.good or theme.color.warn
			end,
		})

		P.button(toolbar, {
			name = "ValidationMarketplaceBtn",
			size = UDim2.fromOffset(132, 26),
			bg = theme.color.inputBg,
			hoverBg = theme.color.accent,
			text = "Open extension detail",
			textSize = 11,
			radius = 4,
			order = 4,
			zIndex = 242,
			onClick = function()
				local extensions = opts.extensions
				local catalog = extensionHub.remoteCatalog or {}
				if type(extensions) == "table" and type(extensions.openDetailsById) == "function" and #catalog > 0 then
					local first = catalog[1]
					local manifest = first.manifest or (first.scan and first.scan.manifest) or {}
					local extId = tostring(manifest.id or first.id or "")
					if extId ~= "" and extensions.openDetailsById(extId) then
						overlay.closeModal()
						overlay.toast("Opened extension details for " .. extId, "info", 3)
						return
					end
				end
				overlay.toast("No marketplace entry is loaded yet - open the Extensions hub first", "warn", 4)
			end,
		})

		P.button(toolbar, {
			name = "ValidationExportBtn",
			size = UDim2.fromOffset(112, 26),
			bg = theme.color.inputBg,
			hoverBg = theme.color.accent,
			text = "Export report",
			textSize = 11,
			radius = 4,
			order = 5,
			zIndex = 242,
			onClick = function()
				local text = checklist.exportText()
				local ok = fsx.write(REPORT_FILE, text)
				if ok then
					overlay.toast("Report written to " .. REPORT_FILE, "good", 4)
				else
					overlay.toast("Could not write the validation report", "bad", 4)
				end
			end,
		})

		P.button(toolbar, {
			name = "ValidationResetBtn",
			size = UDim2.fromOffset(96, 26),
			bg = theme.color.inputBg,
			hoverBg = theme.color.bad,
			text = "Reset all",
			textSize = 11,
			radius = 4,
			order = 6,
			zIndex = 242,
			onClick = function()
				checklist.resetAll()
				rebuild()
				overlay.toast("Cleared every validation status", "warn", 3)
			end,
		})

		P.button(toolbar, {
			name = "ValidationCloseBtn",
			size = UDim2.fromOffset(72, 26),
			bg = theme.color.inputBg,
			hoverBg = theme.color.hover,
			text = "Close",
			textSize = 11,
			radius = 4,
			order = 7,
			zIndex = 242,
			onClick = function()
				overlay.closeModal()
			end,
		})

		local list = P.scroll(card, {
			name = "ValidationList",
			size = UDim2.new(1, -8, 1, -100),
			pos = UDim2.fromOffset(0, 94),
			bg = theme.color.editor,
			transparency = 0,
			barThickness = 6,
			autoCanvas = Enum.AutomaticSize.Y,
			zIndex = 240,
		})
		P.pad(list, 4, 6, 8, 4)

		local order = 0
		for _, area in ipairs(checklist.areas()) do
			order = order + 1
			P.label(list, {
				name = "ValidationArea_" .. area.id,
				size = UDim2.new(1, -8, 0, 20),
				text = area.label:upper(),
				bold = true,
				textSize = 11,
				color = theme.color.accent,
				order = order,
				zIndex = 241,
			})
			for _, item in ipairs(checklist.itemsForArea(area.id)) do
				order = order + 1
				buildRow(list, item, order)
			end
		end

		return true
	end

	return M
end
