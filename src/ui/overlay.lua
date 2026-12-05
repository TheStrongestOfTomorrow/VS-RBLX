-- VS Code popups, dropdown menus, input prompts, modals, and bottom-right toast notifications.
return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local icons = env.require("ui/icons")
	local responsive = env.require("ui/responsive")
	local util = env.require("runtime/util")

	local M = {
		layer = nil,
		toastStack = nil,
		activeMenu = nil,
		activeModal = nil,
	}

	-- The toast stack has to stay inside the usable viewport: a fixed bottom-right
	-- offset pushed every notification off-screen on narrow phones.
	function M.layoutToasts()
		if not M.toastStack then return end
		local vp = responsive.usableRect(8)
		local w = math.min(320, math.max(160, vp.width - 16))
		local h = math.min(260, math.max(110, vp.height - 16))
		M.toastStack.Size = UDim2.fromOffset(w, h)
		M.toastStack.Position = UDim2.fromOffset(
			math.max(0, vp.x + vp.width - w - 4),
			math.max(0, vp.y + vp.height - h - 4)
		)
	end

	function M.mount(parentScreen)
		if M.layer then
			pcall(function() M.layer:Destroy() end)
		end
		M.layer = P.frame(parentScreen, {
			name = "OverlayLayer",
			size = UDim2.fromScale(1, 1),
			zIndex = 200,
		})
		M.toastStack = P.frame(M.layer, {
			name = "ToastStack",
			size = UDim2.fromOffset(320, 260),
			pos = UDim2.new(1, -332, 1, -296),
			zIndex = 260,
		})
		P.list(M.toastStack, Enum.FillDirection.Vertical, 6, Enum.HorizontalAlignment.Right, Enum.VerticalAlignment.Bottom)
		M.layoutToasts()
		if responsive.changed and not M.toastLayoutBound then
			M.toastLayoutBound = true
			responsive.changed:connect(function()
				M.layoutToasts()
			end)
		end
	end

	function M.closeMenu()
		if M.activeMenu then
			pcall(function() M.activeMenu:Destroy() end)
			M.activeMenu = nil
		end
	end

	function M.closeModal()
		if M.activeModal then
			pcall(function() M.activeModal:Destroy() end)
			M.activeModal = nil
		end
	end

	-- Dialog buttons have to fit their own label: fixed widths truncated long
	-- actions such as "Load & Open UAI" or "Import reviewed bundle".
	local function buttonWidth(label, minimum)
		local text = tostring(label or "")
		local estimated = #text * 7 + 24
		return math.max(minimum or 74, estimated)
	end

	-- Touch devices need taller dialog actions to stay comfortably tappable.
	local function actionHeight(defaultHeight)
		local touch = false
		local ok, result = pcall(function() return responsive.isTouchDevice() end)
		if ok then touch = result == true end
		return touch and math.max(defaultHeight or 26, 44) or (defaultHeight or 26)
	end

	local function clampModalDims(prefW, prefH)
		local vp = responsive.usableRect(6)
		-- Never enforce a minimum larger than the actual usable area; on short
		-- landscape screens the keyboard can leave less than a nominal dialog size.
		local w = math.min(prefW or 480, math.max(1, vp.width - 16))
		local h = math.min(prefH or 320, math.max(1, vp.height - 16))
		return w, h, vp
	end

	function M.openModal(name, width, height)
		M.closeModal()
		local parentTarget = M.layer
		local clampedW, clampedH, safeRect = clampModalDims(width or 480, height or 320)
		local centerX = safeRect.x + safeRect.width * 0.5
		local centerY = safeRect.y + safeRect.height * 0.5
		local backdrop = P.button(parentTarget, {
			name = "ModalBackdrop_" .. tostring(name or "Dialog"),
			size = UDim2.fromScale(1, 1),
			bg = Color3.fromRGB(0, 0, 0),
			transparency = 0.45,
			text = "",
			zIndex = 230,
			onClick = function() M.closeModal() end,
		})
		local card = P.frame(backdrop, {
			name = tostring(name or "ModalCard"),
			size = UDim2.fromOffset(clampedW, clampedH),
			pos = UDim2.fromOffset(centerX, centerY),
			anchor = Vector2.new(0.5, 0.5),
			bg = theme.color.sideBar,
			radius = theme.metrics.radius.lg,
			border = theme.color.border,
			clip = true,
			active = true,
			zIndex = 231,
		})
		M.activeModal = backdrop
		return card, backdrop
	end

	function M.dropdown(x, y, items, width)
		M.closeMenu()
		if not M.layer then return end

		local vp = responsive.usableRect(4)
		local backdrop = P.button(M.layer, {
			name = "MenuBackdrop",
			size = UDim2.fromScale(1, 1),
			text = "",
			zIndex = 210,
			onClick = function() M.closeMenu() end,
		})
		backdrop.BackgroundTransparency = 1

		local menuW = math.min(width or 220, math.max(160, vp.width - 12))
		local rawH = 8
		for _, it in ipairs(items) do
			rawH = rawH + (it.separator and 7 or 24)
		end
		local menuH = math.min(rawH, math.max(120, vp.height - 16))
		local safeX = util.clamp(math.floor(x or 8), 4, math.max(4, vp.x + vp.width - menuW - 4))
		local safeY = util.clamp(math.floor(y or 32), 4, math.max(4, vp.y + vp.height - menuH - 4))

		local card = P.scroll(backdrop, {
			name = "DropdownCard",
			size = UDim2.fromOffset(menuW, menuH),
			pos = UDim2.fromOffset(safeX, safeY),
			bg = theme.color.dropdownBg,
			transparency = 0,
			barThickness = 4,
			zIndex = 215,
		})
		P.corner(card, theme.metrics.radius.lg)
		P.stroke(card, theme.color.border, 1)
		P.pad(card, 4, 4, 4, 4)
		P.list(card, Enum.FillDirection.Vertical, 0)

		for idx, item in ipairs(items) do
			if item.separator then
				local sepWrap = P.frame(card, {
					size = UDim2.new(1, 0, 0, 7),
					order = idx,
					zIndex = 216,
				})
				P.frame(sepWrap, {
					size = UDim2.new(1, -8, 0, 1),
					pos = UDim2.fromOffset(4, 3),
					bg = theme.color.border,
					zIndex = 217,
				})
			else
				local row = P.button(card, {
					name = "MenuItem_" .. tostring(idx),
					size = UDim2.new(1, 0, 0, 24),
					hoverBg = theme.color.listHover,
					text = "",
					radius = theme.metrics.radius.xs,
					order = idx,
					zIndex = 216,
					onClick = function()
						M.closeMenu()
						if item.onClick then item.onClick() end
					end,
				})
				-- Menu entries carry a monochrome codicon instead of an emoji so
				-- the whole menu stays on one visual system.
				local labelInset = 10
				if item.icon then
					local holder = P.frame(row, {
						name = "IconHolder",
						size = UDim2.fromOffset(16, 16),
						pos = UDim2.fromOffset(8, 4),
						zIndex = 217,
					})
					icons.codicon(holder, item.icon, 16, item.iconColor or theme.color.iconForeground, 217)
					labelInset = 30
				end
				P.label(row, {
					size = UDim2.new(1, -(labelInset + 76), 1, 0),
					pos = UDim2.fromOffset(labelInset, 0),
					text = item.label or "",
					color = item.color or theme.color.foreground,
					textSize = theme.type.body,
					zIndex = 217,
				})
				if item.shortcut and item.shortcut ~= "" then
					P.label(row, {
						size = UDim2.fromOffset(72, 24),
						pos = UDim2.new(1, -74, 0, 0),
						text = item.shortcut,
						color = theme.color.muted,
						textSize = theme.type.caption,
						alignX = Enum.TextXAlignment.Right,
						zIndex = 217,
					})
				end
			end
		end

		M.activeMenu = backdrop
		return backdrop
	end

	function M.prompt(spec)
		M.closeModal()
		if not M.layer then return end

		local backdrop = P.button(M.layer, {
			name = "ModalBackdrop",
			size = UDim2.fromScale(1, 1),
			bg = Color3.fromRGB(0, 0, 0),
			transparency = 0.45,
			text = "",
			zIndex = 230,
			onClick = function() M.closeModal() end,
		})

		local promptW, promptH, safeRect = clampModalDims(spec.width or 420, spec.height or 146)
		local centerX = safeRect.x + safeRect.width * 0.5
		local centerY = safeRect.y + safeRect.height * 0.5
		local boxCard = P.frame(backdrop, {
			name = "PromptModal",
			size = UDim2.fromOffset(promptW, promptH),
			pos = UDim2.fromOffset(centerX, centerY),
			anchor = Vector2.new(0.5, 0.5),
			bg = theme.color.sideBar,
			radius = theme.metrics.radius.lg,
			border = theme.color.border,
			active = true,
			zIndex = 235,
		})
		P.pad(boxCard, 12, 14, 12, 14)

		P.label(boxCard, {
			size = UDim2.new(1, 0, 0, 20),
			text = spec.title or "Input",
			bold = true,
			textSize = theme.type.editor,
			color = theme.color.tabActiveText,
			zIndex = 236,
		})

		if spec.subtitle then
			P.label(boxCard, {
				size = UDim2.new(1, 0, 0, 18),
				pos = UDim2.fromOffset(0, 22),
				text = spec.subtitle,
				textSize = theme.type.small,
				color = theme.color.muted,
				zIndex = 236,
			})
		end

		local inputWrap, field = P.input(boxCard, {
			name = "PromptField",
			size = UDim2.new(1, 0, 0, 28),
			pos = UDim2.fromOffset(0, 48),
			value = spec.default or "",
			placeholder = spec.placeholder or "",
			mono = spec.mono == true,
			zIndex = 236,
			onSubmit = function(val)
				M.closeModal()
				if spec.onConfirm then spec.onConfirm(val) end
			end,
		})
		inputWrap.Active = true

		local actions = P.frame(boxCard, {
			size = UDim2.new(1, 0, 0, 28),
			pos = UDim2.new(0, 0, 1, -28),
			zIndex = 236,
		})
		P.list(actions, Enum.FillDirection.Horizontal, 8, Enum.HorizontalAlignment.Right)

		P.button(actions, {
			name = "CancelBtn",
			size = UDim2.fromOffset(74, 26),
			bg = theme.color.inputBg,
			hoverBg = theme.color.hover,
			text = "Cancel",
			radius = theme.metrics.radius.sm,
			order = 1,
			zIndex = 237,
			onClick = function() M.closeModal() end,
		})
		P.button(actions, {
			name = "ConfirmBtn",
			size = UDim2.fromOffset(92, 26),
			bg = theme.color.accent,
			hoverBg = theme.color.accentHover,
			color = Color3.fromRGB(255, 255, 255),
			bold = true,
			text = spec.confirmText or "Confirm",
			radius = theme.metrics.radius.sm,
			order = 2,
			zIndex = 237,
			onClick = function()
				local v = field.Text
				M.closeModal()
				if spec.onConfirm then spec.onConfirm(v) end
			end,
		})

		M.activeModal = backdrop
		task.defer(function()
			pcall(function() field:CaptureFocus() end)
		end)
		return backdrop, field
	end

	function M.confirm(spec)
		M.closeModal()
		if not M.layer then return end
		spec = spec or {}

		local backdrop = P.button(M.layer, {
			name = "ConfirmBackdrop",
			size = UDim2.fromScale(1, 1),
			bg = Color3.fromRGB(0, 0, 0),
			transparency = 0.45,
			text = "",
			zIndex = 230,
			onClick = function()
				M.closeModal()
				if spec.onCancel then spec.onCancel() end
			end,
		})

		local confW, confH = clampModalDims(spec.width or 430, spec.height or 152)
		local card = P.frame(backdrop, {
			name = "ConfirmModal",
			size = UDim2.fromOffset(confW, confH),
			pos = UDim2.new(0.5, 0, 0.44, 0),
			anchor = Vector2.new(0.5, 0.5),
			bg = theme.color.sideBar,
			radius = theme.metrics.radius.lg,
			border = theme.color.border,
			active = true,
			zIndex = 235,
		})
		P.pad(card, 14, 16, 14, 16)

		P.label(card, {
			name = "ConfirmTitle",
			size = UDim2.new(1, 0, 0, 22),
			text = spec.title or "Confirm Action",
			bold = true,
			textSize = theme.type.body,
			color = theme.color.tabActiveText,
			truncate = true,
			zIndex = 236,
		})

		P.label(card, {
			name = "ConfirmMessage",
			size = UDim2.new(1, 0, 0, 38),
			pos = UDim2.fromOffset(0, 26),
			text = spec.message or "",
			wrap = true,
			textSize = theme.type.small,
			color = theme.color.muted,
			alignY = Enum.TextYAlignment.Top,
			zIndex = 236,
		})

		local actions = P.frame(card, {
			name = "ConfirmActions",
			size = UDim2.new(1, 0, 0, actionHeight(28)),
			pos = UDim2.new(0, 0, 1, -actionHeight(28)),
			zIndex = 236,
		})
		P.list(actions, Enum.FillDirection.Horizontal, 8, Enum.HorizontalAlignment.Right)

		P.button(actions, {
			name = "ConfirmCancelBtn",
			size = UDim2.fromOffset(buttonWidth(spec.cancelText or "Cancel", 74), actionHeight(26)),
			bg = theme.color.inputBg,
			hoverBg = theme.color.hover,
			text = spec.cancelText or "Cancel",
			radius = theme.metrics.radius.sm,
			order = 1,
			zIndex = 237,
			onClick = function()
				M.closeModal()
				if spec.onCancel then spec.onCancel() end
			end,
		})

		if spec.secondaryText then
			P.button(actions, {
				name = "ConfirmSecondaryBtn",
				size = UDim2.fromOffset(buttonWidth(spec.secondaryText, 92), actionHeight(26)),
				bg = theme.color.inputBg,
				hoverBg = theme.color.bad,
				text = spec.secondaryText,
				radius = theme.metrics.radius.lg,
				order = 2,
				zIndex = 237,
				onClick = function()
					M.closeModal()
					if spec.onSecondary then spec.onSecondary() end
				end,
			})
		end

		P.button(actions, {
			name = "ConfirmPrimaryBtn",
			size = UDim2.fromOffset(buttonWidth(spec.primaryText or "Save", 96), actionHeight(26)),
			bg = theme.color.accent,
			hoverBg = theme.color.accentHover,
			color = Color3.fromRGB(255, 255, 255),
			bold = true,
			text = spec.primaryText or "Save",
			radius = theme.metrics.radius.sm,
			order = 3,
			zIndex = 237,
			onClick = function()
				M.closeModal()
				if spec.onPrimary then spec.onPrimary() end
			end,
		})

		M.activeModal = backdrop
		return backdrop, card
	end

	function M.toast(message, kind, durationSec)
		if not M.toastStack then return end
		M.layoutToasts()
		local stripeColor = theme.color.accent
		if kind == "good" then stripeColor = theme.color.good
		elseif kind == "warn" then stripeColor = theme.color.warn
		elseif kind == "bad" then stripeColor = theme.color.bad end

		local cardWidth = math.max(140, M.toastStack.Size.X.Offset - 10)
		local card = P.frame(M.toastStack, {
			name = "Toast",
			size = UDim2.fromOffset(cardWidth, 44),
			bg = theme.color.sideBar,
			radius = theme.metrics.radius.sm,
			border = theme.color.border,
			zIndex = 262,
		})
		P.frame(card, {
			size = UDim2.new(0, 4, 1, 0),
			bg = stripeColor,
			radius = theme.metrics.radius.xs,
			zIndex = 263,
		})
		P.label(card, {
			size = UDim2.new(1, -22, 1, -8),
			pos = UDim2.fromOffset(12, 4),
			text = tostring(message or ""),
			wrap = true,
			textSize = theme.type.small,
			color = theme.color.sideBarText,
			zIndex = 263,
		})

		task.delay(durationSec or 3.5, function()
			pcall(function() card:Destroy() end)
		end)
		return card
	end

	return M
end
