-- Shared UI primitives for VS-RBLX.
--
-- Every panel builds its chrome from these constructors so spacing, radii,
-- typography, borders and interaction states stay identical across the
-- workbench.  Geometry comes from `theme.metrics` / `theme.type`, colors from
-- `theme.color`; nothing here hard-codes a palette value.
return function(env)
	local theme = env.require("ui/theme")
	local P = {}

	local METRICS = theme.metrics
	local TYPE = theme.type
	local iconsMod = nil

	-- `ui/icons` depends on this module, so it is resolved lazily (and cached)
	-- to keep the dependency graph acyclic.
	local function icons()
		if iconsMod == nil then
			iconsMod = env.require("ui/icons")
		end
		return iconsMod
	end

	function P.corner(inst, radius)
		local c = Instance.new("UICorner", inst)
		c.CornerRadius = UDim.new(0, radius or METRICS.radius.xs)
		return c
	end

	function P.stroke(inst, color, thickness)
		local s = Instance.new("UIStroke", inst)
		s.Color = color or theme.color.widgetBorder
		s.Thickness = thickness or METRICS.border.thin
		s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		return s
	end

	function P.pad(inst, top, right, bottom, left)
		local p = Instance.new("UIPadding", inst)
		p.PaddingTop = UDim.new(0, top or 0)
		p.PaddingRight = UDim.new(0, right or top or 0)
		p.PaddingBottom = UDim.new(0, bottom or top or 0)
		p.PaddingLeft = UDim.new(0, left or right or top or 0)
		return p
	end

	function P.list(inst, dir, gap, hAlign, vAlign)
		local l = Instance.new("UIListLayout", inst)
		l.FillDirection = dir or Enum.FillDirection.Vertical
		l.SortOrder = Enum.SortOrder.LayoutOrder
		l.Padding = UDim.new(0, gap or 0)
		if hAlign then l.HorizontalAlignment = hAlign end
		if vAlign then l.VerticalAlignment = vAlign end
		return l
	end

	function P.frame(parent, props)
		props = props or {}
		local f = Instance.new("Frame", parent)
		f.Name = props.name or "Frame"
		f.BorderSizePixel = 0
		f.Size = props.size or UDim2.fromScale(1, 1)
		f.Position = props.pos or UDim2.fromOffset(0, 0)
		if props.anchor then f.AnchorPoint = props.anchor end
		if props.bg then
			f.BackgroundColor3 = props.bg
			f.BackgroundTransparency = props.transparency or 0
		else
			f.BackgroundTransparency = 1
		end
		if props.clip then f.ClipsDescendants = true end
		if props.zIndex then f.ZIndex = props.zIndex end
		if props.order then f.LayoutOrder = props.order end
		if props.visible ~= nil then f.Visible = props.visible end
		if props.active ~= nil then f.Active = props.active end
		-- Corners are opt-in: VS Code surfaces are flat by default.
		if props.radius then P.corner(f, props.radius) end
		if props.border then P.stroke(f, props.border, props.borderWidth) end
		return f
	end

	function P.label(parent, props)
		props = props or {}
		local lbl = Instance.new("TextLabel", parent)
		lbl.Name = props.name or "Label"
		lbl.BorderSizePixel = 0
		lbl.BackgroundTransparency = props.bg and (props.transparency or 0) or 1
		if props.bg then lbl.BackgroundColor3 = props.bg end
		lbl.Size = props.size or UDim2.new(1, 0, 0, 20)
		lbl.Position = props.pos or UDim2.fromOffset(0, 0)
		lbl.Font = props.mono and theme.font.mono or (props.bold and theme.font.uiBold or theme.font.ui)
		lbl.TextSize = props.textSize or TYPE.body
		lbl.TextColor3 = props.color or theme.color.sideBarText
		lbl.Text = tostring(props.text or "")
		lbl.RichText = props.rich == true
		lbl.TextWrapped = props.wrap == true
		-- Only labels that opt in elide their text: decorative glyph labels (tree
		-- chevrons, icon glyphs) must never be replaced by an ellipsis.
		lbl.TextTruncate = props.truncate and Enum.TextTruncate.AtEnd or Enum.TextTruncate.None
		lbl.TextXAlignment = props.alignX or Enum.TextXAlignment.Left
		lbl.TextYAlignment = props.alignY or Enum.TextYAlignment.Center
		if props.zIndex then lbl.ZIndex = props.zIndex end
		if props.order then lbl.LayoutOrder = props.order end
		if props.visible ~= nil then lbl.Visible = props.visible end
		return lbl
	end

	function P.button(parent, props)
		props = props or {}
		local btn = Instance.new("TextButton", parent)
		btn.Name = props.name or "Button"
		btn.BorderSizePixel = 0
		btn.AutoButtonColor = false
		local baseBg = props.bg
		local hoverBg = props.hoverBg or theme.color.listHover
		btn.BackgroundColor3 = baseBg or hoverBg
		btn.BackgroundTransparency = baseBg and (props.transparency or 0) or 1
		btn.Size = props.size or UDim2.fromOffset(80, METRICS.control.button)
		btn.Position = props.pos or UDim2.fromOffset(0, 0)
		btn.Font = props.mono and theme.font.mono or (props.bold and theme.font.uiMedium or theme.font.ui)
		btn.TextSize = props.textSize or TYPE.body
		btn.TextColor3 = props.color or theme.color.sideBarText
		btn.Text = tostring(props.text or "")
		btn.TextXAlignment = props.alignX or Enum.TextXAlignment.Center
		btn.TextTruncate = Enum.TextTruncate.AtEnd
		if props.zIndex then btn.ZIndex = props.zIndex end
		if props.order then btn.LayoutOrder = props.order end
		if props.visible ~= nil then btn.Visible = props.visible end
		if props.radius then P.corner(btn, props.radius) end
		if props.border then P.stroke(btn, props.border, props.borderWidth) end

		btn.MouseEnter:Connect(function()
			if props.activeState and props.activeState() then return end
			btn.BackgroundColor3 = hoverBg
			btn.BackgroundTransparency = 0
		end)
		btn.MouseLeave:Connect(function()
			if props.activeState and props.activeState() then return end
			if baseBg then
				btn.BackgroundColor3 = baseBg
				btn.BackgroundTransparency = props.transparency or 0
			else
				btn.BackgroundTransparency = 1
			end
		end)
		if props.onClick then
			btn.Activated:Connect(props.onClick)
		end
		return btn
	end

	function P.input(parent, props)
		props = props or {}
		local wrap = P.frame(parent, {
			name = props.name or "InputWrap",
			size = props.size or UDim2.new(1, 0, 0, METRICS.control.input),
			pos = props.pos,
			bg = props.bg or theme.color.inputBg,
			radius = METRICS.radius.sm,
			order = props.order,
			zIndex = props.zIndex,
		})
		local borderStroke = P.stroke(wrap, props.border or theme.color.widgetBorder, METRICS.border.thin)
		P.pad(wrap, 0, 6, 0, 6)

		local box = Instance.new("TextBox", wrap)
		box.Name = "Field"
		box.BorderSizePixel = 0
		box.BackgroundTransparency = 1
		box.Size = UDim2.fromScale(1, 1)
		box.ClearTextOnFocus = false
		box.MultiLine = props.multiLine == true
		box.Font = props.mono and theme.font.mono or theme.font.ui
		box.TextSize = props.textSize or TYPE.body
		box.TextColor3 = theme.color.editorText
		box.PlaceholderText = props.placeholder or ""
		box.PlaceholderColor3 = theme.color.inputPlaceholder
		box.Text = props.value or ""
		box.TextXAlignment = Enum.TextXAlignment.Left
		box.TextYAlignment = props.multiLine and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center
		if props.zIndex then box.ZIndex = props.zIndex + 1 end

		box.Focused:Connect(function()
			borderStroke.Color = theme.color.focusBorder
		end)
		box.FocusLost:Connect(function(enterPressed)
			borderStroke.Color = props.border or theme.color.widgetBorder
			if props.onSubmit and enterPressed then
				props.onSubmit(box.Text)
			end
			if props.onFocusLost then
				props.onFocusLost(box.Text, enterPressed)
			end
		end)
		if props.onChange then
			box:GetPropertyChangedSignal("Text"):Connect(function()
				props.onChange(box.Text)
			end)
		end
		return wrap, box
	end

	function P.scroll(parent, props)
		props = props or {}
		local sf = Instance.new("ScrollingFrame", parent)
		sf.Name = props.name or "Scroll"
		sf.BorderSizePixel = 0
		sf.Size = props.size or UDim2.fromScale(1, 1)
		sf.Position = props.pos or UDim2.fromOffset(0, 0)
		sf.BackgroundTransparency = props.bg and 0 or 1
		if props.bg then sf.BackgroundColor3 = props.bg end
		sf.ScrollBarThickness = props.barThickness or 6
		sf.ScrollBarImageColor3 = theme.color.muted
		sf.CanvasSize = props.canvasSize or UDim2.fromOffset(0, 0)
		sf.AutomaticCanvasSize = props.autoCanvas or Enum.AutomaticSize.Y
		sf.ScrollingDirection = props.direction or Enum.ScrollingDirection.Y
		if props.zIndex then sf.ZIndex = props.zIndex end
		if props.order then sf.LayoutOrder = props.order end
		if props.visible ~= nil then sf.Visible = props.visible end
		return sf
	end

	-- ---------------------------------------------------------------------
	-- Composite primitives
	--
	-- These are the pieces every panel used to re-implement (with slightly
	-- different radii, paddings and colors).  Centralising them is what makes
	-- the workbench read as one product.
	-- ---------------------------------------------------------------------

	-- VS Code section caption: small, uppercase, muted.  Used for
	-- "EXPLORER", "OPEN EDITORS", "PROBLEMS" and friends.
	function P.sectionTitle(parent, props)
		props = props or {}
		local lbl = P.label(parent, {
			name = props.name or "SectionTitle",
			size = props.size or UDim2.new(1, 0, 0, props.height or METRICS.control.row),
			pos = props.pos,
			text = props.text or "",
			bold = props.bold,
			textSize = props.textSize or TYPE.section,
			color = props.color or theme.color.sectionTitle,
			alignX = props.alignX or Enum.TextXAlignment.Left,
			alignY = props.alignY or Enum.TextYAlignment.Center,
			truncate = props.truncate,
			zIndex = props.zIndex,
			order = props.order,
			visible = props.visible,
		})
		return lbl
	end

	-- Icon-only button used by every title bar and section header toolbar.
	-- The icon is drawn with the Frame-based codicon library so it stays
	-- monochrome and aligned with the surrounding text.
	function P.iconButton(parent, props)
		props = props or {}
		local size = props.size or UDim2.fromOffset(METRICS.control.toolbar, METRICS.control.toolbar)
		local btn = P.button(parent, {
			name = props.name or "IconButton",
			size = size,
			pos = props.pos,
			bg = props.bg,
			hoverBg = props.hoverBg or theme.color.toolbarHover,
			color = props.color or theme.color.iconForeground,
			text = "",
			order = props.order,
			zIndex = props.zIndex,
			visible = props.visible,
			radius = props.radius,
			onClick = props.onClick,
		})
		local iconSize = props.iconSize or METRICS.icon.md
		-- Centre the glyph on the button with an anchor, not an offset: a button
		-- sized with a scale (height = 1 of its row) has an offset of 0, and
		-- centring on the offset would push the icon off the button.
		local holder = P.frame(btn, {
			name = "IconHolder",
			size = UDim2.fromOffset(iconSize, iconSize),
			pos = UDim2.new(0.5, 0, 0.5, 0),
			anchor = Vector2.new(0.5, 0.5),
			zIndex = (props.zIndex or 1) + 1,
		})
		if props.icon then
			icons().codicon(holder, props.icon, iconSize, props.iconColor or props.color or theme.color.iconForeground, (props.zIndex or 1) + 1)
		end
		return btn, holder
	end

	-- Button with a monochrome codicon in front of its label.  This is the
	-- replacement for the emoji-prefixed buttons the workbench used to ship:
	-- every action now reads with the same icon system as the rest of the UI.
	function P.iconTextButton(parent, props)
		props = props or {}
		local size = props.size or UDim2.fromOffset(96, METRICS.control.button)
		local iconSize = props.iconSize or METRICS.icon.md
		local inset = props.iconInset or METRICS.space.xs
		local z = props.zIndex or 1
		local btn = P.button(parent, {
			name = props.name or "IconTextButton",
			size = size,
			pos = props.pos,
			bg = props.bg,
			hoverBg = props.hoverBg,
			color = props.color,
			text = "",
			order = props.order,
			zIndex = z,
			visible = props.visible,
			radius = props.radius,
			onClick = props.onClick,
		})
		local holder = P.frame(btn, {
			name = "IconHolder",
			size = UDim2.fromOffset(iconSize, iconSize),
			-- Anchor the glyph on the button's vertical midline so it stays
			-- centred whether the button's height comes from an offset or a
			-- scale (a scale-sized button reports an offset of 0).
			pos = UDim2.new(0, inset, 0.5, 0),
			anchor = Vector2.new(0, 0.5),
			zIndex = z + 1,
		})
		icons().codicon(holder, props.icon, iconSize,
			props.iconColor or props.color or theme.color.iconForeground, z + 1)
		local label = nil
		if props.text and props.text ~= "" then
			label = P.label(btn, {
				name = "ButtonLabel",
				size = UDim2.new(1, -(inset + iconSize + 6), 1, 0),
				pos = UDim2.fromOffset(inset + iconSize + 4, 0),
				text = props.text,
				bold = props.bold,
				textSize = props.textSize or TYPE.body,
				color = props.color or theme.color.foreground,
				alignX = props.alignX or Enum.TextXAlignment.Left,
				truncate = true,
				zIndex = z + 1,
			})
		end
		-- The caption label is returned so callers can retitle the button
		-- without touching the (deliberately empty) button text.
		return btn, holder, label
	end

	-- 1px hairline separator.
	function P.divider(parent, props)
		props = props or {}
		return P.frame(parent, {
			name = props.name or "Divider",
			size = props.size or UDim2.new(1, 0, 0, METRICS.border.thin),
			pos = props.pos,
			bg = props.bg or theme.color.border,
			zIndex = props.zIndex,
			order = props.order,
		})
	end

	-- Small rounded chip, used for tags, versions and filter pills.
	function P.chip(parent, props)
		props = props or {}
		local wrap = P.frame(parent, {
			name = props.name or "Chip",
			size = props.size or UDim2.fromOffset(64, 18),
			pos = props.pos,
			bg = props.bg or theme.color.chipBg,
			radius = METRICS.radius.sm,
			order = props.order,
			zIndex = props.zIndex,
			visible = props.visible,
		})
		P.pad(wrap, 0, 6, 0, 6)
		P.label(wrap, {
			size = UDim2.fromScale(1, 1),
			text = props.text or "",
			textSize = props.textSize or TYPE.caption,
			color = props.color or theme.color.foreground,
			alignX = Enum.TextXAlignment.Center,
			zIndex = (props.zIndex or 1) + 1,
		})
		return wrap
	end

	-- Solid count badge (SCM changes, validation issues, ...).
	function P.badge(parent, props)
		props = props or {}
		local wrap = P.frame(parent, {
			name = props.name or "Badge",
			size = props.size or UDim2.fromOffset(18, 18),
			pos = props.pos,
			bg = props.bg or theme.color.badgeBg,
			radius = METRICS.radius.pill,
			order = props.order,
			zIndex = props.zIndex,
			visible = props.visible,
		})
		P.label(wrap, {
			size = UDim2.fromScale(1, 1),
			text = props.text or "",
			bold = true,
			textSize = props.textSize or TYPE.caption,
			color = props.color or theme.color.badgeText,
			alignX = Enum.TextXAlignment.Center,
			zIndex = (props.zIndex or 1) + 1,
		})
		return wrap
	end

	-- A sidebar/list row with VS Code's hover and selection treatment.
	-- `selected` swaps in the active-selection color, matching the sidebar,
	-- quick pick and tree views.
	function P.listRow(parent, props)
		props = props or {}
		local row = P.button(parent, {
			name = props.name or "Row",
			size = props.size or UDim2.new(1, 0, 0, METRICS.control.row),
			pos = props.pos,
			bg = props.selected and theme.color.listActiveSelection or nil,
			hoverBg = theme.color.listHover,
			text = "",
			alignX = props.alignX or Enum.TextXAlignment.Left,
			order = props.order,
			zIndex = props.zIndex,
			visible = props.visible,
			onClick = props.onClick,
		})
		if props.selected then
			row.BackgroundTransparency = 0
		end
		return row
	end

	-- Marks a row/button as the current selection and keeps the hover state
	-- from overriding it.
	function P.setSelected(btn, selected)
		if not btn then return end
		if selected then
			btn.BackgroundColor3 = theme.color.listActiveSelection
			btn.BackgroundTransparency = 0
		else
			btn.BackgroundColor3 = theme.color.listHover
			btn.BackgroundTransparency = 1
		end
	end

	-- Collapsible tree section header: a disclosure chevron followed by an
	-- uppercase caption, exactly like VS Code's "OPEN EDITORS" / "WORKSPACE"
	-- rows.  `P.sectionHeaderParts` fills an existing container (typically a
	-- button that toggles the section) and returns the chevron holder and the
	-- caption so callers can update them.
	function P.sectionHeaderParts(container, props)
		props = props or {}
		local rowHeight = props.height or METRICS.control.row
		local iconSize = props.iconSize or METRICS.icon.sm
		local padLeft = props.padLeft or METRICS.space.xs
		local holder = P.frame(container, {
			name = "Chevron",
			size = UDim2.fromOffset(iconSize, iconSize),
			pos = UDim2.fromOffset(padLeft, math.floor((rowHeight - iconSize) * 0.5)),
			zIndex = (props.zIndex or 1) + 1,
		})
		icons().codicon(holder, props.expanded == false and "chevronRight" or "chevronDown",
			iconSize, props.chevronColor or theme.color.iconMuted, (props.zIndex or 1) + 1)
		local caption = P.label(container, {
			name = "Caption",
			size = UDim2.new(1, -(props.actionWidth or 0), 1, 0),
			pos = UDim2.fromOffset(padLeft + iconSize + METRICS.space.xs, 0),
			text = props.text or "",
			bold = props.bold,
			textSize = props.textSize or TYPE.section,
			color = props.color or theme.color.sectionTitle,
			truncate = true,
			zIndex = (props.zIndex or 1) + 1,
		})
		return holder, caption
	end

	-- A section header that lives inside a UIListLayout: the chevron and the
	-- caption share one ordered row so the row itself keeps its place.
	function P.disclosureHeader(parent, props)
		props = props or {}
		local row = P.frame(parent, {
			name = props.name or "DisclosureHeader",
			size = props.size or UDim2.new(1, 0, 0, props.height or METRICS.control.row),
			pos = props.pos,
			bg = props.bg,
			order = props.order,
			zIndex = props.zIndex,
		})
		local holder, caption = P.sectionHeaderParts(row, props)
		return row, holder, caption
	end

	-- A dropdown trigger: caption on the left, chevron on the right.
	function P.dropdownButton(parent, props)
		props = props or {}
		local size = props.size or UDim2.fromOffset(120, METRICS.control.button)
		local z = props.zIndex or 1
		local chevronSize = props.chevronSize or METRICS.icon.sm
		local padLeft = props.padLeft or METRICS.space.sm
		local btn = P.button(parent, {
			name = props.name or "DropdownButton",
			size = size,
			pos = props.pos,
			bg = props.bg,
			hoverBg = props.hoverBg,
			color = props.color,
			text = "",
			order = props.order,
			zIndex = z,
			radius = props.radius,
			onClick = props.onClick,
		})
		local caption = P.label(btn, {
			name = "ButtonLabel",
			size = UDim2.new(1, -(chevronSize + padLeft + 8), 1, 0),
			pos = UDim2.fromOffset(padLeft, 0),
			text = props.text or "",
			bold = props.bold,
			textSize = props.textSize or TYPE.body,
			color = props.color or theme.color.foreground,
			alignX = Enum.TextXAlignment.Left,
			truncate = true,
			zIndex = z + 1,
		})
		local holder = P.frame(btn, {
			name = "ChevronHolder",
			size = UDim2.fromOffset(chevronSize, chevronSize),
			pos = UDim2.new(1, -(chevronSize + 6), 0.5, -math.floor(chevronSize * 0.5)),
			zIndex = z + 1,
		})
		icons().codicon(holder, "chevronDown", chevronSize,
			props.chevronColor or theme.color.iconMuted, z + 1)
		return btn, caption
	end

	function P.sectionHeader(parent, props)
		props = props or {}
		local rowHeight = props.height or METRICS.control.row
		local row = P.frame(parent, {
			name = props.name or "SectionHeader",
			size = props.size or UDim2.new(1, 0, 0, rowHeight),
			pos = props.pos,
			bg = props.bg,
			order = props.order,
			zIndex = props.zIndex,
		})
		local holder, caption = P.sectionHeaderParts(row, props)
		return row, holder, caption
	end

	-- Panel header: a flat title strip with an optional action cluster on the
	-- right, matching VS Code's "viewlet header" and panel tabs.
	function P.panelHeader(parent, props)
		props = props or {}
		local header = P.frame(parent, {
			name = props.name or "PanelHeader",
			size = props.size or UDim2.new(1, 0, 0, METRICS.control.toolbar),
			pos = props.pos,
			bg = props.bg,
			zIndex = props.zIndex,
			order = props.order,
		})
		if props.text then
			P.sectionTitle(header, {
				size = UDim2.new(1, -(props.actionWidth or 0), 1, 0),
				pos = UDim2.fromOffset(props.padLeft or METRICS.space.md, 0),
				text = props.text,
				textSize = props.textSize or TYPE.section,
				color = props.color or theme.color.sectionTitle,
				zIndex = (props.zIndex or 1) + 1,
			})
		end
		return header
	end

	return P
end
