-- Pure Roblox Frame-drawn vector VS Code Codicons & Seti-style colored file/folder icons.
-- Requires zero external rbxassetid uploads so icons never break, blur, or get moderated.
return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local languages = env.require("runtime/languages")
	local util = env.require("runtime/util")

	local M = {}

	local function lineBar(parent, x, y, w, h, col, rot, z, rad)
		local b = P.frame(parent, {
			size = UDim2.fromOffset(w, h),
			pos = UDim2.fromOffset(x, y),
			bg = col,
			radius = rad,
			zIndex = z,
		})
		if rot then b.Rotation = rot end
		return b
	end

	local function outlineBox(parent, x, y, w, h, col, radius, z, strokeW)
		local f = P.frame(parent, {
			size = UDim2.fromOffset(w, h),
			pos = UDim2.fromOffset(x, y),
			radius = radius or 2,
			border = col,
			borderWidth = strokeW or 1.4,
			zIndex = z,
		})
		return f
	end

	-- Draws a straight stroke between two points, rotated to follow the line.  Used
	-- for the angled strokes that make a codicon read as a real glyph instead of a
	-- row of disconnected bars.
	local function edgeBar(parent, x1, y1, x2, y2, thickness, col, z, rad)
		local dx, dy = x2 - x1, y2 - y1
		local len = math.sqrt(dx * dx + dy * dy)
		local ang = math.deg(math.atan2(dy, dx))
		local t = thickness or 1.4
		local b = P.frame(parent, {
			size = UDim2.fromOffset(len, t),
			pos = UDim2.fromOffset((x1 + x2) / 2 - len / 2, (y1 + y2) / 2 - t / 2),
			bg = col,
			radius = rad,
			zIndex = z,
		})
		b.Rotation = ang
		return b
	end

	function M.codicon(parent, name, size, color, zIndex)
		local s = size or 20
		local col = color or theme.color.activityIcon
		local z = zIndex or 5
		local root = P.frame(parent, {
			name = "Icon_" .. tostring(name),
			size = UDim2.fromOffset(s, s),
			zIndex = z,
		})

		if name == "explorer" then
			-- Two overlapping document pages with folded corner line
			outlineBox(root, 2, 5, s - 8, s - 7, col, 2, z + 1, 1.4)
			local front = P.frame(root, {
				size = UDim2.fromOffset(s - 8, s - 7),
				pos = UDim2.fromOffset(6, 2),
				bg = theme.color.activityBar,
				radius = theme.metrics.radius.sm,
				border = col,
				borderWidth = 1.4,
				zIndex = z + 2,
			})
			front.BackgroundTransparency = 0.25
			lineBar(front, 3, 4, math.max(4, s - 14), 1, col, 0, z + 3)
			lineBar(front, 3, 7, math.max(3, s - 16), 1, col, 0, z + 3)
		elseif name == "search" then
			local r = math.floor(s * 0.58)
			local circle = outlineBox(root, 2, 2, r, r, col, math.floor(r / 2) + 1, z + 1, 1.5)
			circle.Name = "Lens"
			lineBar(root, math.floor(s * 0.56), math.floor(s * 0.69), math.floor(s * 0.36), 2, col, 45, z + 1, 1)
		elseif name == "scm" then
			outlineBox(root, 3, 2, 5, 5, col, 3, z + 2, 1.4)
			outlineBox(root, 3, s - 7, 5, 5, col, 3, z + 2, 1.4)
			outlineBox(root, s - 8, 5, 5, 5, col, 3, z + 2, 1.4)
			lineBar(root, 5, 7, 2, s - 14, col, 0, z + 1)
			lineBar(root, 6, math.floor(s * 0.46), s - 13, 2, col, -20, z + 1)
		elseif name == "debug" then
			-- Play triangle + small debug bug circle on bottom-left
			outlineBox(root, 2, s - 8, 6, 6, col, 3, z + 2, 1.3)
			edgeBar(root, 3, 2, 3, s - 3, 1.5, col, z + 2)
			edgeBar(root, 3, 2, s - 4, s / 2, 1.5, col, z + 2)
			edgeBar(root, s - 4, s / 2, 3, s - 3, 1.5, col, z + 2)
		elseif name == "extensions" then
			local b = math.floor((s - 7) / 2)
			outlineBox(root, 2, 3, b, b, col, 1, z + 1, 1.4)
			outlineBox(root, 2, 4 + b, b, b, col, 1, z + 1, 1.4)
			outlineBox(root, 3 + b, 4 + b, b, b, col, 1, z + 1, 1.4)
			local detached = outlineBox(root, 5 + b, 1, b, b, col, 1, z + 2, 1.4)
			detached.Rotation = 12
		elseif name == "settings" then
			local r = s - 6
			outlineBox(root, 3, 3, r, r, col, math.floor(r / 2), z + 1, 1.4)
			outlineBox(root, math.floor(s / 2) - 2, math.floor(s / 2) - 2, 4, 4, col, 2, z + 2, 1.4)
			lineBar(root, math.floor(s / 2) - 1, 1, 2, 3, col, 0, z + 1)
			lineBar(root, math.floor(s / 2) - 1, s - 4, 2, 3, col, 0, z + 1)
			lineBar(root, 1, math.floor(s / 2) - 1, 3, 2, col, 0, z + 1)
			lineBar(root, s - 4, math.floor(s / 2) - 1, 3, 2, col, 0, z + 1)
		elseif name == "account" then
			outlineBox(root, math.floor(s / 2) - 4, 2, 8, 8, col, 4, z + 1, 1.4)
			outlineBox(root, 3, s - 8, s - 6, 6, col, 3, z + 1, 1.4)
		elseif name == "sidebar" then
			outlineBox(root, 2, 3, s - 4, s - 6, col, 2, z + 1, 1.3)
			lineBar(root, 6, 4, 2, s - 8, col, 0, z + 2)
		elseif name == "panel" then
			outlineBox(root, 2, 3, s - 4, s - 6, col, 2, z + 1, 1.3)
			lineBar(root, 3, s - 7, s - 6, 2, col, 0, z + 2)
		elseif name == "split" then
			outlineBox(root, 2, 3, s - 4, s - 6, col, 2, z + 1, 1.3)
			lineBar(root, math.floor(s / 2), 4, 1, s - 8, col, 0, z + 2)
		elseif name == "zen" then
			-- Four inward/outward focus corners
			lineBar(root, 2, 2, 4, 1, col, 0, z + 1)
			lineBar(root, 2, 2, 1, 4, col, 0, z + 1)
			lineBar(root, s - 6, 2, 4, 1, col, 0, z + 1)
			lineBar(root, s - 3, 2, 1, 4, col, 0, z + 1)
			lineBar(root, 2, s - 3, 4, 1, col, 0, z + 1)
			lineBar(root, 2, s - 6, 1, 4, col, 0, z + 1)
			lineBar(root, s - 6, s - 3, 4, 1, col, 0, z + 1)
			lineBar(root, s - 3, s - 6, 1, 4, col, 0, z + 1)
			outlineBox(root, 5, 5, s - 10, s - 10, col, 1, z + 2, 1.2)
		elseif name == "opacity" then
			-- Half-filled contrast circle (`◐`)
			local r = s - 4
			local c = outlineBox(root, 2, 2, r, r, col, math.floor(r / 2), z + 1, 1.3)
			c.ClipsDescendants = true
			lineBar(c, 0, 0, math.floor(r / 2), r, col, 0, z + 2)
		elseif name == "newFile" then
			outlineBox(root, 3, 2, s - 7, s - 4, col, 2, z + 1, 1.3)
			lineBar(root, s - 6, s - 7, 5, 1, col, 0, z + 2)
			lineBar(root, s - 4, s - 9, 1, 5, col, 0, z + 2)
		elseif name == "newFolder" then
			lineBar(root, 2, 3, 6, 2, col, 0, z + 1, 1)
			outlineBox(root, 2, 5, s - 5, s - 7, col, 2, z + 1, 1.3)
			lineBar(root, s - 6, s - 7, 5, 1, col, 0, z + 2)
			lineBar(root, s - 4, s - 9, 1, 5, col, 0, z + 2)
		elseif name == "refresh" then
			-- Circular arrow: an arc closed by an arrow head.
			local cx, cy, r = s / 2, s / 2, math.max(3, s * 0.30)
			local t = s < 16 and 1.2 or 1.5
			edgeBar(root, cx - r, cy, cx, cy - r, t, col, z + 1, t / 2)
			edgeBar(root, cx, cy - r, cx + r, cy - r * 0.2, t, col, z + 1, t / 2)
			edgeBar(root, cx + r, cy - r * 0.2, cx + r * 0.45, cy + r * 0.75, t, col, z + 1, t / 2)
			edgeBar(root, cx + r * 0.45, cy + r * 0.75, cx - r * 0.75, cy + r * 0.55, t, col, z + 1, t / 2)
			edgeBar(root, cx - r * 0.75, cy + r * 0.55, cx - r, cy, t, col, z + 1, t / 2)
			edgeBar(root, cx + r * 0.30, cy - r * 1.05, cx + r * 1.05, cy - r * 0.35, t, col, z + 2, t / 2)
			edgeBar(root, cx + r * 1.05, cy - r * 0.35, cx + r * 0.30, cy - r * 0.35, t, col, z + 2, t / 2)
		elseif name == "saveAll" then
			outlineBox(root, 2, 4, s - 6, s - 6, col, 2, z + 1, 1.3)
			outlineBox(root, 4, 2, s - 6, s - 6, col, 2, z + 2, 1.3)
			lineBar(root, 6, 4, s - 10, 3, col, 0, z + 3)
		elseif name == "todo" then
			outlineBox(root, 2, 2, s - 4, s - 4, col, 3, z + 1, 1.3)
			local t = s < 16 and 1.2 or 1.5
			edgeBar(root, s * 0.26, s * 0.52, s * 0.44, s * 0.70, t, col, z + 2, t / 2)
			edgeBar(root, s * 0.44, s * 0.70, s * 0.76, s * 0.32, t, col, z + 2, t / 2)
		elseif name == "pin" then
			lineBar(root, math.floor(s / 2) - 3, 3, 6, 2, col, 0, z + 2, 1)
			outlineBox(root, math.floor(s / 2) - 2, 5, 4, 5, col, 1, z + 2, 1.2)
			lineBar(root, math.floor(s / 2) - 1, 10, 2, 5, col, 0, z + 1)
		elseif name == "minimize" then
			lineBar(root, 4, math.floor(s / 2), s - 8, 1, col, 0, z + 1)
		elseif name == "maximize" then
			outlineBox(root, 4, 4, s - 8, s - 8, col, 1, z + 1, 1.3)
		elseif name == "close" then
			-- Thin diagonal cross spanning the glyph box.  Drawn as two
			-- explicit strokes (not rotated bars) so the cross stays crisp at
			-- 12px instead of turning into a blurry X.
			local inset = math.max(2, math.floor(s * 0.18))
			local t = s < 16 and 1.3 or math.max(1.4, s * 0.09)
			edgeBar(root, inset, inset, s - inset, s - inset, t, col, z + 1, t / 2)
			edgeBar(root, s - inset, inset, inset, s - inset, t, col, z + 1, t / 2)
		elseif name == "check" then
			-- Tick: two strokes meeting at a low point.
			local t = s < 16 and 1.3 or 1.6
			edgeBar(root, s * 0.16, s * 0.52, s * 0.40, s * 0.74, t, col, z + 1, t / 2)
			edgeBar(root, s * 0.40, s * 0.74, s * 0.86, s * 0.26, t, col, z + 1, t / 2)
		elseif name == "error" then
			-- Circled cross.
			local r = s - 4
			local c = outlineBox(root, 2, 2, r, r, col, math.floor(r / 2), z + 1, 1.3)
			local cx, cy, arm = r / 2, r / 2, math.max(2, math.floor(r * 0.3))
			edgeBar(c, cx - arm, cy - arm, cx + arm, cy + arm, 1.4, col, z + 2, 0.7)
			edgeBar(c, cx + arm, cy - arm, cx - arm, cy + arm, 1.4, col, z + 2, 0.7)
		elseif name == "warning" then
			-- Warning triangle with an exclamation bar.
			local apexX, apexY = math.floor(s / 2), 2
			local leftX, leftY = 2, s - 3
			local rightX, rightY = s - 3, s - 3
			edgeBar(root, apexX, apexY, leftX, leftY, 1.4, col, z + 1)
			edgeBar(root, apexX, apexY, rightX, rightY, 1.4, col, z + 1)
			edgeBar(root, leftX, leftY, rightX, rightY, 1.4, col, z + 1)
			lineBar(root, math.floor(s / 2) - 1, s - 8, 2, 3, col, 0, z + 2)
		elseif name == "lock" then
			-- Closed padlock: shackle over a body block.
			lineBar(root, math.floor(s * 0.3), 2, 2, math.floor(s * 0.26), col, 0, z + 1)
			lineBar(root, math.floor(s * 0.7) - 2, 2, 2, math.floor(s * 0.26), col, 0, z + 1)
			lineBar(root, math.floor(s * 0.3), 2, math.floor(s * 0.4), 2, col, 0, z + 1)
			outlineBox(root, math.floor(s * 0.22), math.floor(s * 0.42), math.floor(s * 0.56), math.floor(s * 0.42), col, 2, z + 2, 1.3)
		elseif name == "unlock" then
			-- Open padlock: shackle lifted clear on the left.
			lineBar(root, math.floor(s * 0.2), 2, 2, math.floor(s * 0.22), col, 0, z + 1)
			lineBar(root, math.floor(s * 0.58), math.floor(s * 0.14), 2, math.floor(s * 0.2), col, 0, z + 1)
			outlineBox(root, math.floor(s * 0.3), math.floor(s * 0.42), math.floor(s * 0.52), math.floor(s * 0.42), col, 2, z + 2, 1.3)
		elseif name == "device" then
			-- Phone/tablet outline with a home indicator.
			outlineBox(root, math.floor(s * 0.26), 2, math.floor(s * 0.48), s - 4, col, 2, z + 1, 1.3)
			lineBar(root, math.floor(s * 0.4), s - 6, math.floor(s * 0.2), 1, col, 0, z + 2)
		elseif name == "clipboard" then
			-- Board with a clip tab.
			outlineBox(root, math.floor(s * 0.18), math.floor(s * 0.2), math.floor(s * 0.64), s - 4, col, 2, z + 1, 1.3)
			outlineBox(root, math.floor(s * 0.34), 2, math.floor(s * 0.32), 4, col, 1, z + 2, 1.2)
		elseif name == "download" then
			-- Down arrow over a baseline.
			lineBar(root, math.floor(s / 2) - 1, 3, 2, math.floor(s * 0.45), col, 0, z + 1)
			lineBar(root, math.floor(s / 2) - 1, math.floor(s * 0.45), math.floor(s * 0.3), 2, col, 45, z + 1)
			lineBar(root, math.floor(s / 2) - 1, math.floor(s * 0.45), math.floor(s * 0.3), 2, col, -45, z + 1)
			lineBar(root, 3, s - 4, s - 6, 2, col, 0, z + 1)
		elseif name == "upload" then
			-- Up arrow over a baseline.
			lineBar(root, math.floor(s / 2) - 1, math.floor(s * 0.45), 2, math.floor(s * 0.45), col, 0, z + 1)
			lineBar(root, math.floor(s / 2) - 1, math.floor(s * 0.45), math.floor(s * 0.3), 2, col, 45, z + 1)
			lineBar(root, math.floor(s / 2) - 1, math.floor(s * 0.45), math.floor(s * 0.3), 2, col, -45, z + 1)
			lineBar(root, 3, s - 4, s - 6, 2, col, 0, z + 1)
		elseif name == "snapshot" then
			-- Camera body with a lens.
			outlineBox(root, 2, math.floor(s * 0.3), s - 4, math.floor(s * 0.5), col, 2, z + 1, 1.3)
			lineBar(root, math.floor(s * 0.32), math.floor(s * 0.3), math.floor(s * 0.22), 2, col, 0, z + 2)
			local lens = outlineBox(root, math.floor(s * 0.36), math.floor(s * 0.4), math.floor(s * 0.28), math.floor(s * 0.28), col, 2, z + 2, 1.2)
			lens.Name = "Lens"
		elseif name == "zap" then
			-- Lightning bolt: down-left, across, then down-left again.
			local topX, midY, botY = math.floor(s * 0.64), math.floor(s * 0.54), s - 2
			local midX = math.floor(s * 0.36)
			edgeBar(root, topX, 2, midX, midY, 2, col, z + 1)
			edgeBar(root, midX, midY, topX, midY, 2, col, z + 1)
			edgeBar(root, topX, midY, math.floor(s * 0.34), botY, 2, col, z + 1)
		elseif name == "shield" then
			-- Shield outline: flat top, straight sides, pointed base.  Small
			-- sizes get a shorter shoulder so the point stays visible.
			local half = math.max(3, math.floor(s * 0.32))
			local top = math.max(1, math.floor(s * 0.16))
			local midY = math.floor(s * 0.52)
			local bot = s - math.max(1, math.floor(s * 0.10))
			local t = s < 16 and 1.2 or 1.4
			edgeBar(root, s / 2 - half, top, s / 2 + half, top, t, col, z + 1, t / 2)
			edgeBar(root, s / 2 - half, top, s / 2 - half, midY, t, col, z + 1, t / 2)
			edgeBar(root, s / 2 + half, top, s / 2 + half, midY, t, col, z + 1, t / 2)
			edgeBar(root, s / 2 - half, midY, s / 2, bot, t, col, z + 1, t / 2)
			edgeBar(root, s / 2 + half, midY, s / 2, bot, t, col, z + 1, t / 2)
		elseif name == "gamepad" then
			-- Gamepad: rounded body, d-pad cross and two buttons.
			outlineBox(root, 2, math.floor(s * 0.3), s - 4, math.floor(s * 0.44), col, 3, z + 1, 1.3)
			lineBar(root, math.floor(s * 0.28), math.floor(s * 0.45), 5, 1, col, 0, z + 2)
			lineBar(root, math.floor(s * 0.28) + 2, math.floor(s * 0.45) - 2, 1, 5, col, 0, z + 2)
			local b1 = outlineBox(root, s - 8, math.floor(s * 0.4), 3, 3, col, 1, z + 2, 1.1)
			local b2 = outlineBox(root, s - 10, math.floor(s * 0.55), 3, 3, col, 1, z + 2, 1.1)
			b1.Name = "BtnA"
			b2.Name = "BtnB"
		elseif name == "terminal" then
			-- Shell window with a prompt chevron.
			outlineBox(root, 2, 3, s - 4, s - 6, col, 2, z + 1, 1.3)
			lineBar(root, 5, math.floor(s * 0.45), math.floor(s * 0.25), 2, col, 45, z + 2)
			lineBar(root, 5, math.floor(s * 0.45), math.floor(s * 0.25), 2, col, -45, z + 2)
			lineBar(root, math.floor(s * 0.5), math.floor(s * 0.62), math.floor(s * 0.28), 2, col, 0, z + 2)
		elseif name == "plus" then
			lineBar(root, math.floor(s / 2) - 1, 3, 2, s - 6, col, 0, z + 1)
			lineBar(root, 3, math.floor(s / 2) - 1, s - 6, 2, col, 0, z + 1)
		elseif name == "ellipsis" then
			local d = 2
			local o1 = outlineBox(root, 3, math.floor(s / 2) - 1, d, d, col, 1, z + 1, 1.1)
			local o2 = outlineBox(root, math.floor(s / 2) - 1, math.floor(s / 2) - 1, d, d, col, 1, z + 1, 1.1)
			local o3 = outlineBox(root, s - 5, math.floor(s / 2) - 1, d, d, col, 1, z + 1, 1.1)
			o1.Name = "Dot1"
			o2.Name = "Dot2"
			o3.Name = "Dot3"
		elseif name == "stop" then
			-- Filled square: the universal stop mark.
			local inset = math.max(2, math.floor(s * 0.24))
			lineBar(root, inset, inset, s - inset * 2, s - inset * 2, col, 0, z + 1, 1)
		elseif name == "chevronLeft" then
			-- Disclosure triangle pointing left.
			edgeBar(root, s * 0.62, s * 0.28, s * 0.36, s * 0.5, 1.5, col, z + 1)
			edgeBar(root, s * 0.36, s * 0.5, s * 0.62, s * 0.72, 1.5, col, z + 1)
		elseif name == "chevronUp" then
			-- Disclosure triangle pointing up.
			edgeBar(root, s * 0.28, s * 0.62, s * 0.5, s * 0.36, 1.5, col, z + 1)
			edgeBar(root, s * 0.5, s * 0.36, s * 0.72, s * 0.62, 1.5, col, z + 1)
		elseif name == "keyboard" then
			-- Keyboard: rounded body with a row of keys and a space bar.
			local kx, ky, kw, kh = 1, math.floor(s * 0.22), s - 2, math.floor(s * 0.58)
			outlineBox(root, kx, ky, kw, kh, col, 2, z + 1, 1.3)
			local keyW = math.max(1, math.floor((kw - 5) / 4))
			for i = 0, 3 do
				lineBar(root, kx + 2 + i * (keyW + 1), ky + 3, keyW, 1.4, col, 0, z + 2)
			end
			lineBar(root, kx + 3, ky + kh - 5, kw - 6, 1.4, col, 0, z + 2)
		elseif name == "diff" then
			-- Side-by-side diff: two columns split by a divider.
			local gap = math.floor(s * 0.14)
			local colW = math.floor((s - 2 - gap) / 2)
			outlineBox(root, 1, 2, colW, s - 4, col, 1, z + 1, 1.2)
			outlineBox(root, 1 + colW + gap, 2, colW, s - 4, col, 1, z + 1, 1.2)
			lineBar(root, 1 + colW + math.floor(gap / 2), 1, 1.4, s - 2, col, 0, z + 2)
		elseif name == "chevronRight" then
			-- Disclosure triangle pointing right.
			edgeBar(root, s * 0.38, s * 0.28, s * 0.64, s * 0.5, 1.5, col, z + 1)
			edgeBar(root, s * 0.64, s * 0.5, s * 0.38, s * 0.72, 1.5, col, z + 1)
		elseif name == "chevronDown" then
			-- Disclosure triangle pointing down.
			edgeBar(root, s * 0.28, s * 0.38, s * 0.5, s * 0.64, 1.5, col, z + 1)
			edgeBar(root, s * 0.5, s * 0.64, s * 0.72, s * 0.38, 1.5, col, z + 1)
		elseif name == "menu" then
			-- Hamburger: three evenly spaced rules.
			lineBar(root, 2, 4, s - 4, 2, col, 0, z + 1)
			lineBar(root, 2, math.floor(s / 2) - 1, s - 4, 2, col, 0, z + 1)
			lineBar(root, 2, s - 6, s - 4, 2, col, 0, z + 1)
		elseif name == "resize" then
			-- Diagonal resize handle: two opposed arrows.
			edgeBar(root, 3, s - 3, s - 3, 3, 1.5, col, z + 1)
			edgeBar(root, s - 7, 3, s - 3, 3, 1.5, col, z + 2)
			edgeBar(root, s - 8, 8, s - 3, 3, 1.5, col, z + 3)
			edgeBar(root, 3, s - 8, 8, s - 3, 1.5, col, z + 3)
		elseif name == "sparkle" then
			-- Four-pointed star used for AI affordances.
			local cx, cy = s / 2, s / 2
			local r = s * 0.42
			edgeBar(root, cx, cy - r, cx, cy + r, 1.5, col, z + 1)
			edgeBar(root, cx - r, cy, cx + r, cy, 1.5, col, z + 1)
			edgeBar(root, cx - r * 0.5, cy - r * 0.5, cx + r * 0.5, cy + r * 0.5, 1.1, col, z + 2)
			edgeBar(root, cx + r * 0.5, cy - r * 0.5, cx - r * 0.5, cy + r * 0.5, 1.1, col, z + 2)
		elseif name == "arrowLeft" then
			lineBar(root, s - 5, math.floor(s / 2) - 1, s - 8, 2, col, 0, z + 1)
			lineBar(root, s - 9, math.floor(s * 0.32), math.floor(s * 0.34), 2, col, 45, z + 2)
			lineBar(root, s - 9, math.floor(s * 0.68), math.floor(s * 0.34), 2, col, -45, z + 2)
		elseif name == "bell" then
			-- Notification bell.
			local cx = s / 2
			edgeBar(root, cx - s * 0.28, s - 6, cx - s * 0.22, 4, 1.5, col, z + 1)
			edgeBar(root, cx + s * 0.28, s - 6, cx + s * 0.22, 4, 1.5, col, z + 1)
			edgeBar(root, cx - s * 0.22, 4, cx + s * 0.22, 4, 1.5, col, z + 1)
			lineBar(root, cx - s * 0.32, s - 7, s * 0.64, 1.5, col, 0, z + 2)
			lineBar(root, cx - 1.5, s - 5, 3, 2, col, 0, z + 2)
		elseif name == "cloud" then
			-- Cloud outline used for sync/remote states: a flat base with two
			-- rounded lobes so it reads as a cloud rather than a trapezoid.
			local base = s - 4
			local t = s < 16 and 1.2 or 1.4
			lineBar(root, s * 0.16, base, s * 0.68, t, col, 0, z + 1, t / 2)
			-- Left lobe.
			local lcx, lcy, lr = s * 0.36, s * 0.62, s * 0.22
			edgeBar(root, s * 0.16, base, lcx - lr * 0.6, lcy - lr * 0.5, t, col, z + 1, t / 2)
			edgeBar(root, lcx - lr * 0.6, lcy - lr * 0.5, lcx, lcy - lr, t, col, z + 1, t / 2)
			edgeBar(root, lcx, lcy - lr, lcx + lr * 0.8, lcy - lr * 0.35, t, col, z + 1, t / 2)
			-- Right lobe.
			local rcx, rcy, rr = s * 0.66, s * 0.58, s * 0.19
			edgeBar(root, lcx + lr * 0.8, lcy - lr * 0.35, rcx, rcy - rr, t, col, z + 1, t / 2)
			edgeBar(root, rcx, rcy - rr, rcx + rr * 0.75, rcy - rr * 0.3, t, col, z + 1, t / 2)
			edgeBar(root, rcx + rr * 0.75, rcy - rr * 0.3, s * 0.84, base, t, col, z + 1, t / 2)
		elseif name == "beaker" then
			-- Test tube.
			local cx = math.floor(s / 2)
			lineBar(root, cx - 1, 2, 2, math.floor(s * 0.42), col, 0, z + 1)
			edgeBar(root, cx - 1, math.floor(s * 0.42), cx - s * 0.22, s - 3, 1.4, col, z + 1)
			edgeBar(root, cx + 1, math.floor(s * 0.42), cx + s * 0.22, s - 3, 1.4, col, z + 1)
			lineBar(root, cx - s * 0.24, s - 3, s * 0.48, 1.5, col, 0, z + 2)
		elseif name == "arrowRight" then
			lineBar(root, 3, math.floor(s / 2) - 1, s - 8, 2, col, 0, z + 1)
			lineBar(root, s - 9, math.floor(s * 0.32), math.floor(s * 0.34), 2, col, 45, z + 1)
			lineBar(root, s - 9, math.floor(s * 0.68), math.floor(s * 0.34), 2, col, -45, z + 1)
		elseif name == "sync" then
			-- Circular arrow: a ring of short strokes plus an arrow head.
			local cx, cy = s / 2, s / 2
			local r = s * 0.31
			local steps = 8
			for i = 0, steps - 1 do
				local a0 = math.rad((i / steps) * 360 - 55)
				local a1 = math.rad(((i + 1) / steps) * 360 - 55)
				edgeBar(root,
					cx + r * math.cos(a0), cy + r * math.sin(a0),
					cx + r * math.cos(a1), cy + r * math.sin(a1),
					1.6, col, z + 1)
			end
			edgeBar(root, s - 6, 2, s - 6, 6, 1.6, col, z + 2)
			edgeBar(root, s - 6, 6, s - 10, 3, 1.6, col, z + 2)
		elseif name == "gitBranch" then
			-- Two nodes joined by a stem.
			local n1 = outlineBox(root, 3, 3, 4, 4, col, 2, z + 1, 1.2)
			local n2 = outlineBox(root, s - 7, 3, 4, 4, col, 2, z + 1, 1.2)
			local n3 = outlineBox(root, 3, s - 7, 4, 4, col, 2, z + 1, 1.2)
			n1.Name = "Node1"
			n2.Name = "Node2"
			n3.Name = "Node3"
			lineBar(root, 4, 6, 2, s - 11, col, 0, z + 1)
			lineBar(root, 4, 6, s - 8, 2, col, 0, z + 1)
		elseif name == "target" then
			-- Eyedropper target: concentric rings with a crosshair.
			local outer = outlineBox(root, 2, 2, s - 4, s - 4, col, math.floor((s - 4) / 2), z + 1, 1.3)
			outer.Name = "Outer"
			local inner = outlineBox(root, math.floor(s * 0.32), math.floor(s * 0.32), math.floor(s * 0.36), math.floor(s * 0.36), col, 2, z + 2, 1.2)
			inner.Name = "Inner"
		elseif name == "package" then
			-- Box with a lid seam.
			outlineBox(root, 3, 4, s - 6, s - 7, col, 2, z + 1, 1.3)
			lineBar(root, 3, math.floor(s * 0.42), s - 6, 2, col, 0, z + 2)
		elseif name == "key" then
			-- Key: round bow plus a shaft with teeth.
			local bow = outlineBox(root, 2, math.floor(s * 0.32), math.floor(s * 0.36), math.floor(s * 0.36), col, 2, z + 1, 1.3)
			bow.Name = "Bow"
			lineBar(root, math.floor(s * 0.36), math.floor(s / 2) - 1, math.floor(s * 0.5), 2, col, 0, z + 1)
			lineBar(root, s - 5, math.floor(s / 2) - 1, 2, 4, col, 0, z + 2)
		elseif name == "brush" then
			-- Paint brush: diagonal handle plus a squared ferrule.
			edgeBar(root, 3, s - 4, s - 10, 9, 2, col, z + 1)
			outlineBox(root, s - 11, 2, 9, 9, col, 1, z + 2, 1.3)
		elseif name == "gear" then
			-- Gear: hub plus radial teeth.
			local hub = outlineBox(root, math.floor(s * 0.28), math.floor(s * 0.28), math.floor(s * 0.44), math.floor(s * 0.44), col, 2, z + 1, 1.3)
			hub.Name = "Hub"
			lineBar(root, math.floor(s / 2) - 1, 1, 2, 4, col, 0, z + 2)
			lineBar(root, math.floor(s / 2) - 1, s - 5, 2, 4, col, 0, z + 2)
			lineBar(root, 1, math.floor(s / 2) - 1, 4, 2, col, 0, z + 2)
			lineBar(root, s - 5, math.floor(s / 2) - 1, 4, 2, col, 0, z + 2)
		elseif name == "wand" then
			-- Magic wand with sparkles.
			lineBar(root, 3, s - 5, math.floor(s * 0.6), 2, col, -45, z + 1)
			lineBar(root, s - 8, 2, 5, 5, col, 0, z + 2)
			lineBar(root, math.floor(s * 0.62), 3, 1, 4, col, 0, z + 2)
			lineBar(root, math.floor(s * 0.62) + 1, 4, 4, 1, col, 0, z + 2)
		elseif name == "flask" then
			-- Test flask: narrow neck, sloping shoulders and a flat base.
			local cx = math.floor(s / 2)
			local neck = math.floor(s * 0.34)
			local baseY = math.floor(s * 0.74)
			local leftX = math.floor(s * 0.2)
			local rightX = s - math.floor(s * 0.2)
			lineBar(root, cx - 1, 2, 2, neck, col, 0, z + 1)
			lineBar(root, cx + 1, 2, 2, neck, col, 0, z + 1)
			edgeBar(root, cx - 1, neck, leftX, baseY, 1.4, col, z + 1)
			edgeBar(root, cx + 1, neck, rightX, baseY, 1.4, col, z + 1)
			edgeBar(root, leftX, baseY, rightX, baseY, 1.4, col, z + 1)
		elseif name == "folderClosed" then
			-- Folder with a tab.
			lineBar(root, 2, 4, 6, 2, col, 0, z + 1)
			outlineBox(root, 2, 6, s - 5, s - 9, col, 2, z + 1, 1.3)
		elseif name == "goToDef" then
			-- Arrow pointing into a bracket.
			lineBar(root, 3, math.floor(s / 2) - 1, math.floor(s * 0.45), 2, col, 0, z + 1)
			lineBar(root, math.floor(s * 0.45), math.floor(s * 0.36), math.floor(s * 0.26), 2, col, 45, z + 1)
			lineBar(root, math.floor(s * 0.45), math.floor(s * 0.64), math.floor(s * 0.26), 2, col, -45, z + 1)
			lineBar(root, s - 5, 3, 2, s - 6, col, 0, z + 2)
		elseif name == "add" then
			-- Plus sign.
			local t = math.max(1.6, s * 0.11)
			lineBar(root, s * 0.2, s * 0.5, s * 0.8, t, col, 0, z + 1, t / 2)
			lineBar(root, s * 0.5, s * 0.2, t, s * 0.8, col, 0, z + 1, t / 2)
		elseif name == "undo" then
			-- Curved arrow sweeping counter-clockwise.
			local r = math.floor(s * 0.32)
			local arc = outlineBox(root, 2, math.floor(s * 0.18), r * 2, r * 2, col, r, z + 1, 1.5)
			arc.BackgroundTransparency = 1
			lineBar(root, 2, math.floor(s * 0.18), 1.5, math.floor(s * 0.44), col, 0, z + 2)
			edgeBar(root, 2, math.floor(s * 0.44), 2, math.floor(s * 0.26), 1.5, col, z + 2)
			edgeBar(root, 2, math.floor(s * 0.26), 2, math.floor(s * 0.44), 1.5, col, z + 2)
		elseif name == "redo" then
			local r = math.floor(s * 0.32)
			local arc = outlineBox(root, s - 2 - r * 2, math.floor(s * 0.18), r * 2, r * 2, col, r, z + 1, 1.5)
			arc.BackgroundTransparency = 1
			lineBar(root, s - 3, math.floor(s * 0.18), 1.5, math.floor(s * 0.44), col, 0, z + 2)
			edgeBar(root, s - 2, math.floor(s * 0.44), s - 2, math.floor(s * 0.26), 1.5, col, z + 2)
			edgeBar(root, s - 2, math.floor(s * 0.26), s - 2, math.floor(s * 0.44), 1.5, col, z + 2)
		elseif name == "run" then
			-- Filled play triangle drawn from three strokes.
			local g = P.frame(root, {
				size = UDim2.fromOffset(s, s),
				zIndex = z + 1,
			})
			g.Name = "RunGlyph"
			local t = math.max(1.6, s * 0.16)
			edgeBar(g, s * 0.26, s * 0.16, s * 0.26, s * 0.84, t, col, z + 1, t / 2)
			edgeBar(g, s * 0.26, s * 0.16, s * 0.82, s * 0.5, t, col, z + 1, t / 2)
			edgeBar(g, s * 0.82, s * 0.5, s * 0.26, s * 0.84, t, col, z + 1, t / 2)
		elseif name == "eye" then
			-- Lens shape: a flattened ring.
			local r = math.floor(s * 0.3)
			local eye = outlineBox(root, 2, math.floor(s * 0.3), s - 4, r * 2, col, r, z + 1, 1.4)
			eye.Name = "Eye"
			local pupil = P.frame(root, {
				size = UDim2.fromOffset(math.max(3, math.floor(s * 0.22)), math.max(3, math.floor(s * 0.22))),
				pos = UDim2.fromOffset(math.floor((s - math.floor(s * 0.22)) * 0.5), math.floor(s * 0.38)),
				bg = col,
				radius = math.floor(s * 0.11),
				zIndex = z + 2,
			})
			pupil.Name = "Pupil"
		elseif name == "trash" then
			-- Bin with a lid.
			local w = math.max(5, math.floor(s * 0.56))
			local x = math.floor((s - w) * 0.5)
			lineBar(root, x - 2, 3, w + 4, 1.4, col, 0, z + 1)
			lineBar(root, x + w * 0.5 - 2, 1, 4, 1.4, col, 0, z + 1)
			local body = outlineBox(root, x, 4, w, s - 8, col, 1, z + 1, 1.4)
			body.BackgroundTransparency = 1
			lineBar(root, x + 2, 6, 1.2, s - 12, col, 0, z + 2)
			lineBar(root, x + w - 3, 6, 1.2, s - 12, col, 0, z + 2)
		elseif name == "listTree" then
			-- Indented list rows: three bullets each with a trailing rule.
			for _, f in ipairs({ 0.24, 0.5, 0.76 }) do
				local y = math.floor(s * f)
				lineBar(root, 2, y, math.floor(s * 0.3), 1.4, col, 0, z + 1)
				lineBar(root, math.floor(s * 0.42), y, s - 2 - math.floor(s * 0.42), 1.4, col, 0, z + 1)
			end
		elseif name == "comment" then
			-- Speech bubble with a tail.
			local body = outlineBox(root, 2, 3, s - 5, s - 9, col, 2, z + 1, 1.4)
			body.BackgroundTransparency = 1
			edgeBar(root, 5, s - 6, 8, s - 2, 1.4, col, z + 2)
			edgeBar(root, 8, s - 2, 10, s - 6, 1.4, col, z + 2)
		end

		return root
	end

	-- Authentic VS Code Seti-style file & folder icon colors and emblems
	local SETI_FOLDER_COLORS = {
		src = Color3.fromRGB(78, 201, 176),
		ui = Color3.fromRGB(86, 156, 214),
		runtime = Color3.fromRGB(197, 134, 192),
		tools = Color3.fromRGB(220, 173, 96),
		test = Color3.fromRGB(115, 201, 145),
		docs = Color3.fromRGB(79, 193, 255),
		dist = Color3.fromRGB(206, 145, 120),
		web = Color3.fromRGB(241, 224, 90),
		scripts = Color3.fromRGB(0, 162, 255),
		[".github"] = Color3.fromRGB(156, 220, 254),
	}

	local SETI_FILE_SPECS = {
		luau = { glyph = "LU", rgb = { 0, 162, 255 }, boxed = true },
		lua = { glyph = "LU", rgb = { 81, 160, 213 }, boxed = true },
		typescript = { glyph = "TS", rgb = { 49, 120, 198 }, solid = true },
		javascript = { glyph = "JS", rgb = { 241, 224, 90 }, solid = true, darkText = true },
		python = { glyph = "PY", rgb = { 53, 114, 165 }, boxed = true },
		json = { glyph = "{}", rgb = { 203, 203, 65 } },
		html = { glyph = "<>", rgb = { 227, 76, 38 } },
		css = { glyph = "#", rgb = { 66, 165, 245 } },
		markdown = { glyph = "MD", rgb = { 81, 154, 186 }, boxed = true },
		rust = { glyph = "RS", rgb = { 222, 165, 132 }, boxed = true },
		go = { glyph = "GO", rgb = { 0, 173, 216 }, boxed = true },
		c = { glyph = "C", rgb = { 104, 159, 216 }, boxed = true },
		cpp = { glyph = "C+", rgb = { 243, 75, 125 }, boxed = true },
		csharp = { glyph = "C#", rgb = { 23, 134, 0 }, boxed = true },
		sql = { glyph = "DB", rgb = { 227, 140, 0 }, boxed = true },
		yaml = { glyph = "YML", rgb = { 203, 23, 30 } },
		shell = { glyph = "$_", rgb = { 137, 224, 81 } },
		plaintext = { glyph = "TXT", rgb = { 150, 150, 150 } },
	}

	local SPECIAL_FILENAMES = {
		["readme.md"] = { glyph = "RM", rgb = { 79, 193, 255 } },
		["license"] = { glyph = "LIC", rgb = { 215, 186, 125 } },
		[".gitignore"] = { glyph = "GI", rgb = { 241, 76, 76 } },
		["settings.json"] = { glyph = "CFG", rgb = { 156, 220, 254 } },
	}

	function M.fileBadge(parent, langOrPath, isDir, zIndex, isExpanded)
		local z = zIndex or 5
		if isDir then
			local folderName = type(langOrPath) == "string" and util.basename(langOrPath):lower() or ""
			local folderCol = SETI_FOLDER_COLORS[folderName] or Color3.fromRGB(220, 173, 96)
			local wrap = P.frame(parent, {
				name = "FolderBadge",
				size = UDim2.fromOffset(16, 13),
				zIndex = z,
			})
			-- Folder top tab
			P.frame(wrap, {
				size = UDim2.fromOffset(7, 3),
				pos = UDim2.fromOffset(0, 1),
				bg = folderCol,
				radius = theme.metrics.radius.xs,
				zIndex = z + 1,
			})
			-- Folder body
			local body = P.frame(wrap, {
				size = UDim2.fromOffset(15, 10),
				pos = UDim2.fromOffset(0, 3),
				bg = folderCol,
				transparency = isExpanded and 0.32 or 0.08,
				radius = theme.metrics.radius.sm,
				border = isExpanded and folderCol or nil,
				borderWidth = isExpanded and 1.2 or nil,
				zIndex = z + 1,
			})
			if isExpanded then
				P.frame(body, {
					size = UDim2.fromOffset(13, 5),
					pos = UDim2.fromOffset(1, 4),
					bg = folderCol,
					radius = theme.metrics.radius.xs,
					zIndex = z + 2,
				})
			end
			return wrap
		end

		local spec = nil
		if type(langOrPath) == "string" then
			local baseLower = util.basename(langOrPath):lower()
			if SPECIAL_FILENAMES[baseLower] then
				spec = SPECIAL_FILENAMES[baseLower]
			end
		end

		if not spec then
			local lang
			if type(langOrPath) == "table" then
				lang = langOrPath
			elseif type(langOrPath) == "string" and langOrPath:find("%.", 1, true) then
				lang = languages.detect(langOrPath)
			else
				lang = languages.get(langOrPath)
			end
			spec = SETI_FILE_SPECS[lang.id] or {
				glyph = (lang.badge or "F"):sub(1, 2),
				rgb = lang.badgeColor or { 150, 150, 150 },
				boxed = true,
			}
		end

		local rgb = spec.rgb or { 150, 150, 150 }
		local col = Color3.fromRGB(rgb[1], rgb[2], rgb[3])

		local holder = P.frame(parent, {
			name = "SetiBadge",
			size = UDim2.fromOffset(18, 14),
			bg = spec.solid and col or (spec.boxed and col or nil),
			transparency = spec.solid and 0.08 or (spec.boxed and 0.84 or 1),
			radius = theme.metrics.radius.md,
			border = spec.boxed and col or nil,
			borderWidth = spec.boxed and 1 or nil,
			zIndex = z,
		})

		local textCol = col
		if spec.solid then
			textCol = spec.darkText and Color3.fromRGB(24, 24, 24) or Color3.fromRGB(255, 255, 255)
		end

		P.label(holder, {
			name = "SetiGlyph",
			size = UDim2.fromScale(1, 1),
			text = spec.text or spec.glyph or "TXT",
			mono = true,
			bold = true,
			textSize = theme.type.micro,
			color = textCol,
			alignX = Enum.TextXAlignment.Center,
			zIndex = z + 1,
		})
		return holder
	end

	return M
end
