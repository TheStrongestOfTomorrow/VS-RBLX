-- Runtime GUI audit for the workbench (tap targets, clipping, off-screen controls).
--
-- The v3.0 gate asks for hit-target and play-window placement checks in a real
-- Roblox client. Headless layout maths cannot see real rendered geometry, so
-- this module measures the mounted GUI tree at runtime and reports concrete
-- problems the user can then fix. It only reads geometry; it never mutates a
-- live instance.
return function(env)
	local M = {}

	local DEFAULTS = {
		-- `minTap` is the comfortable finger-sized target used by the mobile
		-- layouts (44px). `minFloor` is the hard accessibility minimum
		-- (WCAG 2.2 SC 2.5.8 "Target Size (Minimum)" asks for 24x24 CSS px).
		-- Findings below the floor are blocking; the rest are advisory.
		minTap = 44,
		minFloor = 24,
		maxNodes = 3000,
		maxFindings = 200,
	}

	local function clampNumber(value, fallback, minValue, maxValue)
		local number = tonumber(value)
		if not number then return fallback end
		if number < minValue then return minValue end
		if number > maxValue then return maxValue end
		return number
	end

	local function isClass(inst, className)
		if not inst or type(inst.IsA) ~= "function" then return false end
		local ok, result = pcall(function() return inst:IsA(className) end)
		return ok and result == true
	end

	local function readProp(inst, name)
		local ok, value = pcall(function() return inst[name] end)
		if not ok then return nil end
		return value
	end

	local function rectOf(inst)
		local pos = readProp(inst, "AbsolutePosition")
		local size = readProp(inst, "AbsoluteSize")
		if type(pos) ~= "table" or type(size) ~= "table" then return nil end
		local x = tonumber(pos.X) or tonumber(pos[1])
		local y = tonumber(pos.Y) or tonumber(pos[2])
		local w = tonumber(size.X) or tonumber(size[1])
		local h = tonumber(size.Y) or tonumber(size[2])
		if not (x and y and w and h) then return nil end
		return { x = x, y = y, w = w, h = h }
	end

	local function buildPath(inst, root)
		local parts = {}
		local current = inst
		local guard = 0
		while current and current ~= root and guard < 64 do
			guard = guard + 1
			local name = tostring(readProp(current, "Name") or "Instance")
			local parent = readProp(current, "Parent")
			if parent and type(parent.GetChildren) == "function" then
				local ok, children = pcall(function() return parent:GetChildren() end)
				if ok and type(children) == "table" then
					local same, index = 0, 0
					for _, sibling in ipairs(children) do
						if tostring(readProp(sibling, "Name") or "") == name then
							same = same + 1
							if sibling == current then index = same end
						end
					end
					if same > 1 then name = string.format("%s[%d]", name, index) end
				end
			end
			table.insert(parts, 1, name)
			current = parent
		end
		if current == root then
			table.insert(parts, 1, tostring(readProp(root, "Name") or "Root"))
		end
		return table.concat(parts, "/")
	end

	local function effectivelyVisible(inst)
		local current = inst
		local guard = 0
		while current and guard < 64 do
			guard = guard + 1
			if readProp(current, "Visible") == false then return false end
			current = readProp(current, "Parent")
		end
		return true
	end

	-- Returns "clipped", "truncated", or nil. Rendered text metrics are only
	-- approximate, so a small overflow is treated as noise instead of a defect.
	-- Counts user-perceived characters (UTF-8 code points).
	local function glyphCount(text)
		local count = 0
		for index = 1, #text do
			local byte = text:byte(index)
			if byte < 128 or byte >= 192 then count = count + 1 end
		end
		return count
	end

	local function textOverflow(inst, rect)
		local text = readProp(inst, "Text")
		if type(text) ~= "string" or text == "" then return nil end
		-- Single-glyph labels are decorative markers (tree chevrons, icon glyphs);
		-- their rendered width depends on the client font, not on a layout bug.
		if glyphCount(text) <= 1 then return nil end
		if readProp(inst, "TextWrapped") == true then return nil end
		if readProp(inst, "TextScaled") == true then return nil end
		if readProp(inst, "RichText") == true then return nil end
		local bounds = readProp(inst, "TextBounds")
		if type(bounds) ~= "table" then return nil end
		local bw = tonumber(bounds.X) or tonumber(bounds[1])
		local bh = tonumber(bounds.Y) or tonumber(bounds[2])
		if not (bw and bh) then return nil end
		local overflowX = bw - rect.w
		local overflowY = bh - rect.h
		local toleranceX = math.max(4, rect.w * 0.25)
		local toleranceY = math.max(3, rect.h * 0.25)
		if overflowX <= toleranceX and overflowY <= toleranceY then return nil end
		local detail = string.format("text %dx%d exceeds box %dx%d", math.floor(bw), math.floor(bh), math.floor(rect.w), math.floor(rect.h))
		local truncate = readProp(inst, "TextTruncate")
		if truncate ~= nil and tostring(truncate) ~= "None" then
			return "truncated", detail
		end
		return "clipped", detail
	end

	-- Audits a mounted GUI tree and returns a bounded report.
	function M.audit(root, opts)
		opts = opts or {}
		local minTap = clampNumber(opts.minTap, DEFAULTS.minTap, 8, 256)
		local minFloor = clampNumber(opts.minFloor, DEFAULTS.minFloor, 8, math.min(minTap, 256))
		local maxNodes = clampNumber(opts.maxNodes, DEFAULTS.maxNodes, 32, 20000)
		local maxFindings = clampNumber(opts.maxFindings, DEFAULTS.maxFindings, 1, 2000)

		local report = {
			root = tostring(opts.label or (root and readProp(root, "Name") or "unknown")),
			minTap = minTap,
			minFloor = minFloor,
			checked = 0,
			buttons = 0,
			blocking = 0,
			advisory = 0,
			findings = {},
			truncated = false,
		}
		if not root then
			report.error = "No GUI root was provided to audit."
			return report
		end

		local rootRect = rectOf(root)
		if not rootRect then
			report.error = "The GUI root does not expose absolute geometry yet."
			return report
		end

		local nodes = { root }
		if type(root.GetDescendants) == "function" then
			local ok, descendants = pcall(function() return root:GetDescendants() end)
			if ok and type(descendants) == "table" then
				for _, descendant in ipairs(descendants) do
					nodes[#nodes + 1] = descendant
					if #nodes >= maxNodes then
						report.truncated = true
						break
					end
				end
			end
		end

		local function addFinding(kind, path, detail, severity)
			if #report.findings >= maxFindings then
				report.truncated = true
				return
			end
			report.findings[#report.findings + 1] = { kind = kind, path = path, detail = detail, severity = severity }
		end

		for _, inst in ipairs(nodes) do
			-- Only real GUI objects carry layout geometry; decoration instances such as
			-- UICorner or UIStroke are excluded so they cannot raise false findings.
			if type(inst) == "table" and isClass(inst, "GuiObject") then
				local rect = rectOf(inst)
				if rect then
					report.checked = report.checked + 1
					local visible = effectivelyVisible(inst)
					local path = buildPath(inst, root)

					if visible and isClass(inst, "GuiButton") then
						report.buttons = report.buttons + 1
						if rect.w < minTap or rect.h < minTap then
							local smallest = math.min(rect.w, rect.h)
							local severity = (smallest < minFloor) and "blocking" or "advisory"
							if severity == "blocking" then
								report.blocking = report.blocking + 1
							else
								report.advisory = report.advisory + 1
							end
							addFinding("tap-target", path, string.format("control is %dx%d, below the %dpx minimum (%s)", math.floor(rect.w), math.floor(rect.h), minTap, severity), severity)
						end
					end

					if visible then
						local outsideRight = rect.x + rect.w <= rootRect.x - 1
						local outsideLeft = rect.x >= rootRect.x + rootRect.w + 1
						local outsideBottom = rect.y + rect.h <= rootRect.y - 1
						local outsideTop = rect.y >= rootRect.y + rootRect.h + 1
						if outsideRight or outsideLeft or outsideBottom or outsideTop then
							addFinding("offscreen", path, string.format("control sits outside the %dx%d root", math.floor(rootRect.w), math.floor(rootRect.h)))
						end
					end

					local parent = readProp(inst, "Parent")
					if visible and parent and readProp(parent, "ClipsDescendants") == true then
						local parentRect = rectOf(parent)
						if parentRect then
							local overflowX = math.max(parentRect.x - rect.x, (rect.x + rect.w) - (parentRect.x + parentRect.w))
							local overflowY = math.max(parentRect.y - rect.y, (rect.y + rect.h) - (parentRect.y + parentRect.h))
							if overflowX > 1 or overflowY > 1 then
								addFinding("clipped", path, string.format("control overflows its clipping parent by %dx%d px", math.floor(overflowX), math.floor(overflowY)))
							end
						end
					end

					if visible and (isClass(inst, "TextLabel") or isClass(inst, "TextButton")) then
						local overflowKind, detail = textOverflow(inst, rect)
						if overflowKind then
							addFinding("text-" .. overflowKind, path, detail)
						end
					end
				end
			end
		end

		return report
	end

	function M.summarize(report)
		if type(report) ~= "table" then return "No audit report available." end
		if report.error then return tostring(report.error) end
		local counts = {}
		for _, finding in ipairs(report.findings or {}) do
			counts[finding.kind] = (counts[finding.kind] or 0) + 1
		end
		local parts = {}
		for kind, count in pairs(counts) do
			parts[#parts + 1] = string.format("%s %d", kind, count)
		end
		local summary = string.format("%d node(s) checked, %d button(s), %d finding(s)", report.checked or 0, report.buttons or 0, #(report.findings or {}))
		if #parts > 0 then
			table.sort(parts)
			summary = summary .. " (" .. table.concat(parts, ", ") .. ")"
		end
		local blocking = tonumber(report.blocking) or 0
		local advisory = tonumber(report.advisory) or 0
		if blocking > 0 or advisory > 0 then
			summary = summary .. string.format(" - %d blocking, %d advisory", blocking, advisory)
		end
		if report.truncated then summary = summary .. " - results truncated" end
		return summary
	end

	return M
end
