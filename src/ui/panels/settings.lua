-- Upgraded Interactive VS Code Settings Sidebar Viewlet (`Ctrl+,`):
-- Category Filter Pills, Dropdown Option Menus, Live Hotkey Capture,
-- `Open settings.json` raw JSON editor sync, and `Reset Defaults`.
return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local overlay = env.require("ui/overlay")
	local config = env.require("runtime/config")
	local catalog = env.require("runtime/settings_catalog")
	local commands = env.require("runtime/command_catalog")
	local portableBundle = env.require("runtime/portable_bundle")

	local M = {}

	function M.new(parent)
		local activeCategory = "All"

		local root = P.frame(parent, {
			name = "SettingsViewlet",
			size = UDim2.fromScale(1, 1),
			visible = false,
			zIndex = 21,
		})
		P.pad(root, 6, 10, 6, 10)

		local headerRow = P.frame(root, {
			size = UDim2.new(1, 0, 0, 24),
			zIndex = 22,
		})
		P.sectionTitle(headerRow, {
			size = UDim2.new(1, -134, 1, 0),
			text = "SETTINGS",
			bold = true,
			textSize = theme.type.caption,
			color = theme.color.muted,
			zIndex = 23,
		})

		P.button(headerRow, {
			name = "OpenSettingsJsonBtn",
			size = UDim2.fromOffset(68, 22),
			pos = UDim2.new(1, -130, 0, 1),
			bg = theme.color.inputBg,
			hoverBg = theme.color.hover,
			text = "{ } JSON",
			mono = true,
			bold = true,
			textSize = theme.type.tiny,
			radius = theme.metrics.radius.sm,
			zIndex = 23,
			onClick = function()
				commands.run("preferences.openSettingsJson")
			end,
		})

		P.button(headerRow, {
			name = "ResetSettingsBtn",
			size = UDim2.fromOffset(56, 22),
			pos = UDim2.new(1, -60, 0, 1),
			bg = theme.color.inputBg,
			hoverBg = theme.color.hover,
			text = "Reset",
			textSize = theme.type.tiny,
			color = theme.color.sideBarText,
			radius = theme.metrics.radius.sm,
			zIndex = 23,
			onClick = function()
				config.reset()
				overlay.toast("Settings restored to defaults", "info", 2.2)
			end,
		})

		P.button(root, {
			name = "PortableBundleBtn",
			size = UDim2.new(1, 0, 0, 24),
			pos = UDim2.fromOffset(0, 28),
			bg = theme.color.inputBg,
			text = "Export / Import Settings & Extensions",
			textSize = theme.type.tiny,
			radius = theme.metrics.radius.md,
			zIndex = 23,
			onClick = function()
				overlay.prompt({ title = "Portable Bundle File", default = "backups/vsrblx-portable.json", placeholder = "backups/name.json", onConfirm = function(path)
					local preview, err = portableBundle.previewFile(path)
					if not preview then
						local ok, exportPath, bytes = portableBundle.export(path)
						if ok then overlay.toast("Exported non-secret portable bundle: " .. exportPath .. " (" .. tostring(bytes) .. " bytes)", "good", 4)
						else overlay.toast(tostring(err or exportPath), "warn", 4) end
						return
					end
					local conflictCount = #preview.settingConflicts
					local title = string.format("Import %d setting group(s), %d new extension(s)?", (function() local n = 0 for _ in pairs(preview.settings) do n = n + 1 end return n end)(), #preview.extensions)
					local message = string.format("Source: %s · %d settings conflicts · %d existing extensions skipped · %d rejected extension(s). Secrets and Vault controls are excluded.", path, conflictCount, #preview.existingExtensions, #preview.rejectedExtensions)
					local function apply(overwrite)
						local applied, result = portableBundle.apply(preview, { confirm = true, overwriteSettings = overwrite, installExtensions = true })
						if applied then overlay.toast("Imported settings and " .. tostring(#result.installedExtensions) .. " verified extension(s)", "good", 4)
						else overlay.toast(tostring(result), "warn", 4) end
					end
					overlay.confirm({ title = title, message = message, primaryText = "Import reviewed bundle", onPrimary = function()
						if conflictCount > 0 then overlay.confirm({ title = "Overwrite conflicting settings?", message = table.concat(preview.settingConflicts, ", "), primaryText = "Overwrite conflicts", onPrimary = function() apply(true) end })
						else apply(false) end
					end })
				end })
			end,
		})

		local _, filterBox = P.input(root, {
			name = "SettingsFilterInput",
			size = UDim2.new(1, 0, 0, 26),
			pos = UDim2.fromOffset(0, 56),
			placeholder = "Search settings (theme, font, git, roblox, keymap)...",
			zIndex = 22,
		})

		-- Category filter bar
		local catScroll = P.scroll(root, {
			name = "SettingsCategoryBar",
			size = UDim2.new(1, 0, 0, 24),
			pos = UDim2.fromOffset(0, 86),
			canvasX = true,
			zIndex = 22,
		})
		catScroll.AutomaticCanvasSize = Enum.AutomaticSize.X
		catScroll.CanvasSize = UDim2.fromOffset(0, 0)
		catScroll.ScrollBarThickness = 2
		P.list(catScroll, Enum.FillDirection.Horizontal, 4, Enum.HorizontalAlignment.Left, Enum.VerticalAlignment.Center)

		local scroll = P.scroll(root, {
			name = "SettingsScroll",
			size = UDim2.new(1, 0, 1, -116),
			pos = UDim2.fromOffset(0, 114),
			zIndex = 22,
		})
		P.list(scroll, Enum.FillDirection.Vertical, 6)

		local rebuild

		-- The Settings viewlet lives in the narrow activity-bar sidebar, so the
		-- card layout has to adapt: below ~320px the title gets its own row and
		-- the description wraps instead of being clipped.
		local FALLBACK_HOST_WIDTH = 240
		local NARROW_BREAKPOINT = 320
		local function hostWidth()
			local w = root.AbsoluteSize.X
			if type(w) ~= "number" or w < 1 then w = FALLBACK_HOST_WIDTH end
			return w
		end
		local function isNarrow()
			return hostWidth() < NARROW_BREAKPOINT
		end
		local lastNarrow

		local function rebuildCategories()
			catScroll:ClearAllChildren()
			P.list(catScroll, Enum.FillDirection.Horizontal, 4, Enum.HorizontalAlignment.Left, Enum.VerticalAlignment.Center)
			for idx, cat in ipairs(catalog.categories()) do
				local isSel = (cat == activeCategory)
				local pill = P.button(catScroll, {
					name = "SettingsCat_" .. cat,
					size = UDim2.fromOffset(#cat * 6 + 16, 20),
					bg = isSel and theme.color.accent or theme.color.inputBg,
					hoverBg = theme.color.hover,
					color = isSel and Color3.fromRGB(255, 255, 255) or theme.color.sideBarText,
					bold = isSel,
					text = cat,
					textSize = theme.type.tiny,
					radius = theme.metrics.radius.pill,
					order = idx,
					zIndex = 23,
					activeState = function() return cat == activeCategory end,
					onClick = function()
						activeCategory = cat
						rebuildCategories()
						if rebuild then rebuild() end
					end,
				})
				pill.BackgroundTransparency = 0
			end
		end

		local function optionLabelFor(item, val)
			if item.options then
				for _, opt in ipairs(item.options) do
					if opt.value == val then
						return opt.label or tostring(val)
					end
				end
			end
			return tostring(val)
		end

		rebuild = function()
			scroll:ClearAllChildren()
			P.list(scroll, Enum.FillDirection.Vertical, 6)
			local list = catalog.search(filterBox.Text, activeCategory)
			local narrow = isNarrow()
			lastNarrow = narrow
			-- VS Code layout: the control sits on the title row, the
			-- description runs underneath across the full card width.
			-- VS Code shows the bare setting name; the category lives in the
			-- muted line underneath so the title keeps its room.
			local cardH = narrow and 104 or 70
			local titleScale = 1
			local titleOffset = narrow and -16 or -112
			local descH = narrow and 40 or 16
			local descY = narrow and 22 or 30
			local descWrap = narrow
			local controlY = narrow and 74 or 2
			for idx, item in ipairs(list) do
				local card = P.frame(scroll, {
					size = UDim2.new(1, 0, 0, cardH),
					bg = theme.color.inputBg,
					radius = theme.metrics.radius.lg,
					order = idx,
					zIndex = 23,
				})
				P.pad(card, 6, 8, 6, 8)
				P.label(card, {
					size = UDim2.new(titleScale, titleOffset, 0, 18),
					bold = true,
					textSize = theme.type.body,
					color = theme.color.tabActiveText,
					text = item.title or item.key,
					truncate = true,
					zIndex = 24,
				})
				P.label(card, {
					size = UDim2.new(1, -16, 0, descH),
					pos = UDim2.fromOffset(0, descY),
					textSize = theme.type.caption,
					color = theme.color.muted,
					text = (item.category and (item.category .. "  ·  ") or "") .. (item.description or ""),
					truncate = not descWrap,
					wrap = descWrap,
					alignY = descWrap and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center,
					zIndex = 24,
				})

				local curVal = config.get(item.key)
				if item.kind == "boolean" then
					local onBtn = P.button(card, {
						name = "Toggle_" .. item.key,
						size = UDim2.fromOffset(74, 24),
						pos = UDim2.new(1, -86, 0, controlY),
						bg = curVal and theme.color.accent or theme.color.sideBar,
						color = Color3.fromRGB(255, 255, 255),
						bold = true,
						text = curVal and "ON" or "OFF",
						textSize = theme.type.caption,
						radius = theme.metrics.radius.sm,
						zIndex = 24,
						onClick = function()
							config.set(item.key, not curVal)
						end,
					})
					onBtn.BackgroundTransparency = 0
				elseif item.kind == "number" then
					P.button(card, {
						size = UDim2.fromOffset(24, 24),
						pos = UDim2.new(1, -90, 0, controlY),
						bg = theme.color.sideBar,
						text = "-",
						radius = theme.metrics.radius.md,
						zIndex = 24,
						onClick = function()
							local nextN = math.max(item.min or 1, (tonumber(curVal) or 14) - (item.step or 1))
							config.set(item.key, nextN)
						end,
					})
					P.label(card, {
						size = UDim2.fromOffset(28, 24),
						pos = UDim2.new(1, -64, 0, controlY),
						mono = true,
						textSize = theme.type.caption,
						alignX = Enum.TextXAlignment.Center,
						text = tostring(curVal),
						zIndex = 24,
					})
					P.button(card, {
						size = UDim2.fromOffset(24, 24),
						pos = UDim2.new(1, -36, 0, controlY),
						bg = theme.color.sideBar,
						text = "+",
						radius = theme.metrics.radius.md,
						zIndex = 24,
						onClick = function()
							local nextN = math.min(item.max or 99, (tonumber(curVal) or 14) + (item.step or 1))
							config.set(item.key, nextN)
						end,
					})
				elseif item.kind == "select" and item.options then
					local ddBtn = P.dropdownButton(card, {
						name = "Select_" .. item.key,
						size = UDim2.fromOffset(104, 24),
						pos = UDim2.new(1, -104, 0, controlY),
						bg = theme.color.sideBar,
						hoverBg = theme.color.hover,
						color = theme.color.tabActiveText,
						chevronColor = theme.color.iconMuted,
						textSize = theme.type.tiny,
						text = tostring(curVal),
						radius = theme.metrics.radius.sm,
						zIndex = 24,
					})
					ddBtn.BackgroundTransparency = 0
					ddBtn.Activated:Connect(function()
						local menu = {}
						for _, opt in ipairs(item.options) do
							local optVal = opt.value
							menu[#menu + 1] = {
								label = optionLabelFor(item, optVal),
								onClick = function()
									config.set(item.key, optVal)
								end,
							}
						end
						if item.key == "keybindings.toggleKey" then
							menu[#menu + 1] = { separator = true }
							menu[#menu + 1] = {
								label = "Capture Any Key...",
								onClick = function()
									commands.run("workbench.changeToggleKey")
								end,
							}
						end
						local p = ddBtn.AbsolutePosition
						overlay.dropdown(math.max(12, p.X - 110), p.Y + 26, menu, 210)
					end)
				end
			end
		end

		filterBox:GetPropertyChangedSignal("Text"):Connect(rebuild)
		config.changed:connect(rebuild)
		-- Re-lay the cards out when the sidebar is resized so the narrow
		-- (stacked) and wide (title + inline control) layouts stay correct.
		root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			if lastNarrow == nil or lastNarrow ~= isNarrow() then rebuild() end
		end)
		theme.changed:connect(function()
			rebuildCategories()
			rebuild()
		end)

		rebuildCategories()
		rebuild()
		return {
			root = root,
			refresh = rebuild,
			setCategory = function(cat)
				activeCategory = cat or "All"
				rebuildCategories()
				rebuild()
			end,
		}
	end

	return M
end
