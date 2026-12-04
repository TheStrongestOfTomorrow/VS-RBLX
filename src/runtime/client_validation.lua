-- Roblox-client validation checklist for the remaining v3 gates.
--
-- Headless tests can assert layout maths, but the outstanding v3 gates are
-- visual/interaction checks that only a real Roblox client can satisfy. This
-- module owns the canonical checklist, the locally persisted per-item state
-- (pass / fail / skip / pending plus notes), the last in-client tap-target
-- audit, and an exportable report so a client session can be reviewed later.
--
-- The checklist never marks an item as verified by itself: only a human
-- running the app in a Roblox client can set a terminal status.
return function(env)
	local util = env.require("runtime/util")
	local fsx = env.require("runtime/fsx")
	local signal = env.require("runtime/signal")

	local FILE = "validation/client_checklist.json"
	local MAX_NOTE_BYTES = 400
	local MAX_FILE_BYTES = 256 * 1024

	local AREAS = {
		{ id = "ui", label = "v3.0 Workbench UI" },
		{ id = "marketplace", label = "v3D Extension Marketplace" },
		{ id = "uai", label = "v3E Project UAI" },
	}

	-- Every item describes a manual interaction that only a Roblox client can confirm.
	local TEMPLATE = {
		{
			id = "ui.phone-portrait",
			area = "ui",
			title = "Phone portrait layout (320x568, 360x640)",
			steps = "Confirm the workbench window, editor lane, tab bar, and title bar stay inside the viewport with no clipped controls.",
		},
		{
			id = "ui.phone-landscape",
			area = "ui",
			title = "Phone landscape layout (844x390)",
			steps = "Confirm the window, bottom panel, and AI overlay remain reachable in the short viewport.",
		},
		{
			id = "ui.tall-phone",
			area = "ui",
			title = "Tall phone portrait layout (390x844)",
			steps = "Confirm the drawer, status bar, and minimised launcher behave on a tall portrait screen.",
		},
		{
			id = "ui.tablet",
			area = "ui",
			title = "Tablet layout (768x1024)",
			steps = "Confirm sidebar, editor, and AI overlay widths remain usable at tablet size.",
		},
		{
			id = "ui.desktop",
			area = "ui",
			title = "Desktop layout (1366x768)",
			steps = "Confirm normal, maximised, and minimised window states and the restored launcher.",
		},
		{
			id = "ui.keyboard",
			area = "ui",
			title = "On-screen keyboard behaviour",
			steps = "Open a text field, confirm the keyboard-safe prompt/dialog placement, then close the keyboard and confirm reflow.",
		},
		{
			id = "ui.drawer",
			area = "ui",
			title = "Compact touch drawer navigation",
			steps = "Open the overlay drawer, switch viewlets, and confirm the drawer dismisses without covering the editor.",
		},
		{
			id = "ui.hit-targets",
			area = "ui",
			title = "Tap-target sizes",
			steps = "Run the tap-target audit and confirm it reports no blocking (sub-24px) targets, then confirm every remaining advisory control is reachable with a finger.",
		},
		{
			id = "ui.play-dock",
			area = "ui",
			title = "Play-While-Coding dock placement",
			steps = "Enable Play-While-Coding and confirm the coding dock keeps a usable gameplay lane on screen.",
		},
		{
			id = "ui.ai-overlay",
			area = "ui",
			title = "AI sidebar overlay behaviour",
			steps = "Open the AI sidebar on a compact viewport and confirm it overlays instead of squeezing the editor.",
		},
		{
			id = "marketplace.detail",
			area = "marketplace",
			title = "Extension detail modal",
			steps = "Open a marketplace card and confirm the detail modal shows manifest, README, permissions, and changelog.",
		},
		{
			id = "marketplace.tabs",
			area = "marketplace",
			title = "Extension detail tabs and GitHub discussion",
			steps = "Switch the detail tabs and confirm fetched community discussion renders without breaking layout.",
		},
		{
			id = "marketplace.install",
			area = "marketplace",
			title = "Extension install / update actions",
			steps = "Install or update from the detail modal and confirm the client offers the update explicitly.",
		},
		{
			id = "uai.consent",
			area = "uai",
			title = "UAI first-load consent dialog",
			steps = "Trigger the Project UAI action and confirm the confirmation dialog states the shared executor trust boundary.",
		},
		{
			id = "uai.decline",
			area = "uai",
			title = "UAI consent decline path",
			steps = "Decline the UAI confirmation and confirm nothing is downloaded, compiled, or started.",
		},
		{
			id = "uai.setup",
			area = "uai",
			title = "UAI vault / setup flow",
			steps = "Complete UAI's own vault or setup prompt and confirm VS-RBLX does not replace or re-implement it.",
		},
		{
			id = "uai.reuse",
			area = "uai",
			title = "UAI compatible-handle reuse",
			steps = "Open UAI twice and confirm the second open reuses the running client instead of replacing it.",
		},
		{
			id = "uai.pending",
			area = "uai",
			title = "UAI pending-startup feedback",
			steps = "Open UAI before it publishes a handle and confirm VS-RBLX reports a pending state, not an incompatible SDK.",
		},
		{
			id = "uai.incompatible",
			area = "uai",
			title = "UAI incompatible-handle feedback",
			steps = "Confirm an incompatible SDK/handle is refused with a clear message and no request is sent.",
		},
	}

	local VALID_STATUS = {
		pending = true,
		pass = true,
		fail = true,
		skip = true,
	}

	local M = {
		changed = signal.new("client.validation.changed"),
		FILE = FILE,
	}

	local states = {}
	local audit = nil
	local smoke = nil
	-- The device/viewport the review was performed on, so an exported report
	-- records which client session produced the results.
	local context = nil

	local function nowStamp()
		return os and os.time and os.time() or 0
	end

	local function defaultStates()
		local out = {}
		for _, item in ipairs(TEMPLATE) do
			out[item.id] = { status = "pending", note = "", updatedAt = 0 }
		end
		return out
	end

	local function cleanNote(value)
		local text = tostring(value or "")
		text = util.trim(text)
		if #text > MAX_NOTE_BYTES then text = text:sub(1, MAX_NOTE_BYTES) end
		while #text > 0 and not util.validUtf8(text) do text = text:sub(1, -2) end
		return text
	end

	function M.areas()
		local out = {}
		for _, area in ipairs(AREAS) do
			out[#out + 1] = { id = area.id, label = area.label }
		end
		return out
	end

	function M.items()
		local out = {}
		for _, item in ipairs(TEMPLATE) do
			local state = states[item.id] or { status = "pending", note = "" }
			out[#out + 1] = {
				id = item.id,
				area = item.area,
				title = item.title,
				steps = item.steps,
				status = state.status,
				note = state.note,
				updatedAt = state.updatedAt,
			}
		end
		return out
	end

	function M.itemsForArea(areaId)
		local out = {}
		for _, item in ipairs(M.items()) do
			if item.area == areaId then out[#out + 1] = item end
		end
		return out
	end

	function M.status(id)
		local state = states[id]
		return state and state.status or "pending"
	end

	function M.note(id)
		local state = states[id]
		return state and state.note or ""
	end

	-- Terminal statuses are only ever written by an explicit user action.
	function M.setStatus(id, status, opts)
		if type(id) ~= "string" or not VALID_STATUS[status] then return false end
		local known = false
		for _, item in ipairs(TEMPLATE) do
			if item.id == id then known = true break end
		end
		if not known then return false end
		states[id] = states[id] or { status = "pending", note = "" }
		states[id].status = status
		states[id].updatedAt = nowStamp()
		if not (opts and opts.defer) then M.save() end
		M.changed:fire(id)
		return true
	end

	function M.setNote(id, note, opts)
		if type(id) ~= "string" then return false end
		if not states[id] then return false end
		states[id].note = cleanNote(note)
		states[id].updatedAt = nowStamp()
		if not (opts and opts.defer) then M.save() end
		M.changed:fire(id)
		return true
	end

	function M.reset(id)
		if type(id) ~= "string" or not states[id] then return false end
		states[id] = { status = "pending", note = states[id].note or "", updatedAt = nowStamp() }
		M.save()
		M.changed:fire(id)
		return true
	end

	function M.resetAll()
		for id in pairs(states) do
			states[id] = { status = "pending", note = states[id].note or "", updatedAt = nowStamp() }
		end
		M.save()
		M.changed:fire(nil)
		return true
	end

	function M.progress()
		local total, reviewed, passed, failed, skipped, pending = 0, 0, 0, 0, 0, 0
		for _, item in ipairs(M.items()) do
			total = total + 1
			local status = item.status
			if status == "pass" then
				passed = passed + 1
				reviewed = reviewed + 1
			elseif status == "fail" then
				failed = failed + 1
				reviewed = reviewed + 1
			elseif status == "skip" then
				skipped = skipped + 1
				reviewed = reviewed + 1
			else
				pending = pending + 1
			end
		end
		return {
			total = total,
			reviewed = reviewed,
			passed = passed,
			failed = failed,
			skipped = skipped,
			pending = pending,
		}
	end

	-- Records the viewport, input type and layout mode of the current client
	-- session. It is descriptive only: it never changes a checklist status.
	function M.setContext(info)
		if type(info) ~= "table" then return false end
		local viewport = tostring(info.viewport or "")
		local touch = info.touch == true
		local mode = tostring(info.mode or "desktop")
		if viewport == "" and mode == "" then return false end
		context = { viewport = viewport, touch = touch, mode = mode, savedAt = nowStamp() }
		M.save()
		M.changed:fire(nil)
		return true
	end

	function M.context()
		return context
	end

	-- The most recent in-client tap-target audit (if any) travels with the report.
	function M.setAudit(report)
		audit = report
		M.save()
		M.changed:fire(nil)
		return true
	end

	function M.audit()
		return audit
	end

	-- The most recent in-client interaction smoke run travels with the report.
	function M.setSmoke(report)
		smoke = report
		M.save()
		M.changed:fire(nil)
		return true
	end

	function M.smoke()
		return smoke
	end

	function M.report()
		local progress = M.progress()
		return {
			version = 1,
			generatedAt = nowStamp(),
			build = env.info and env.info.build or "unknown",
			progress = progress,
			items = M.items(),
			audit = audit,
			smoke = smoke,
			context = context,
		}
	end

	function M.exportText()
		local report = M.report()
		local lines = {
			string.format("VS-RBLX Roblox-client validation report (build %s)", tostring(report.build)),
			string.format("Reviewed %d/%d items - pass %d, fail %d, skip %d, pending %d",
				report.progress.reviewed, report.progress.total, report.progress.passed,
				report.progress.failed, report.progress.skipped, report.progress.pending),
			"",
		}
		for _, area in ipairs(AREAS) do
			lines[#lines + 1] = "== " .. area.label .. " =="
			for _, item in ipairs(M.itemsForArea(area.id)) do
				lines[#lines + 1] = string.format("[%s] %s (%s)", item.status:upper(), item.title, item.id)
				if item.note ~= "" then lines[#lines + 1] = "    note: " .. item.note end
			end
			lines[#lines + 1] = ""
		end
		if report.smoke and type(report.smoke.steps) == "table" then
			lines[#lines + 1] = string.format("In-client interaction smoke: %d/%d interaction checks passed",
				report.smoke.passed or 0, report.smoke.total or 0)
			for _, entry in ipairs(report.smoke.steps) do
				lines[#lines + 1] = string.format("  - [%s] %s - %s", entry.ok and "ok" or "FAIL", tostring(entry.label), tostring(entry.detail))
			end
		end
		if report.context then
			lines[#lines + 1] = string.format("Client session: viewport %s, input %s, layout %s",
				tostring(report.context.viewport or "unknown"),
				report.context.touch and "touch" or "mouse",
				tostring(report.context.mode or "unknown"))
			lines[#lines + 1] = ""
		end
		if report.audit then
			lines[#lines + 1] = string.format("Tap-target audit: %d finding(s) over %d checked node(s) - %d blocking, %d advisory%s",
				#(report.audit.findings or {}), report.audit.checked or 0,
				tonumber(report.audit.blocking) or 0, tonumber(report.audit.advisory) or 0,
				report.audit.truncated and " (truncated)" or "")
			for _, finding in ipairs(report.audit.findings or {}) do
				lines[#lines + 1] = string.format("  - [%s] %s (%s)", tostring(finding.kind), tostring(finding.path), tostring(finding.detail))
			end
		end
		return table.concat(lines, "\n")
	end

	function M.save()
		local payload = {
			version = 1,
			states = states,
			audit = audit,
			smoke = smoke,
			context = context,
			savedAt = nowStamp(),
		}
		local encoded = util.jsonEncode(payload)
		if not encoded or #encoded > MAX_FILE_BYTES then return false end
		return fsx.write(FILE, encoded)
	end

	function M.load()
		local raw = fsx.read(FILE)
		if type(raw) ~= "string" or raw == "" then
			states = defaultStates()
			return false
		end
		local decoded = util.jsonDecode(raw)
		if type(decoded) ~= "table" then
			states = defaultStates()
			return false
		end
		local restored = defaultStates()
		local stored = decoded.states
		if type(stored) == "table" then
			for id, state in pairs(stored) do
				if type(id) == "string" and type(state) == "table" and restored[id] and VALID_STATUS[state.status] then
					restored[id] = {
						status = state.status,
						note = cleanNote(state.note),
						updatedAt = tonumber(state.updatedAt) or 0,
					}
				end
			end
		end
		states = restored
		if type(decoded.audit) == "table" and type(decoded.audit.findings) == "table" then
			audit = decoded.audit
		else
			audit = nil
		end
		if type(decoded.smoke) == "table" and type(decoded.smoke.steps) == "table" then
			smoke = decoded.smoke
		else
			smoke = nil
		end
		M.changed:fire(nil)
		return true
	end

	states = defaultStates()
	M.load()

	return M
end
