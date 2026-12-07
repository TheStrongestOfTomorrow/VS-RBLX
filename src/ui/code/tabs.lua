-- VS Code Multi-Tab Editor Bar (`src/ui/code/tabs.lua`):
-- Seti file badges, dirty dots (`●`) with hover `✕`, pin state, unsaved close prompt,
-- Language-Gated `◫ Preview` (`Open Preview to the Side` — shown ONLY on previewable
-- languages, omitted on non-preview languages), Run (`▶`), Save, Split, and `40px` Touch Mode.
return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local icons = env.require("ui/icons")
	local overlay = env.require("ui/overlay")
	local languages = env.require("runtime/languages")
	local codeStore = env.require("runtime/code_store")
	local commands = env.require("runtime/command_catalog")
	local clipboard = env.require("runtime/clipboard")

	local M = {}

	function M.new(parent, paneName)
		local pane = paneName or "primary"
		local h = theme.sizes.tabBar
		local mobileMode = false
		local touchDesktopMode = false

		local root = P.frame(parent, {
			name = "TabBar_" .. pane,
			size = UDim2.new(1, 0, 0, h),
			bg = theme.color.tabBar,
			zIndex = 20,
		})
		local bottomBorder = P.frame(root, {
			size = UDim2.new(1, 0, 0, 1),
			pos = UDim2.new(0, 0, 1, -1),
			bg = theme.color.border,
			zIndex = 21,
		})

		local tabsScroll = P.scroll(root, {
			name = "TabsScroll",
			size = UDim2.new(1, -244, 1, -1),
			direction = Enum.ScrollingDirection.X,
			autoCanvas = Enum.AutomaticSize.X,
			barThickness = 3,
			zIndex = 21,
		})
		P.list(tabsScroll, Enum.FillDirection.Horizontal, 1)

		local actionsBar = P.frame(root, {
			name = "EditorActions",
			size = UDim2.fromOffset(240, h - 1),
			pos = UDim2.new(1, -242, 0, 0),
			zIndex = 22,
		})
		P.list(actionsBar, Enum.FillDirection.Horizontal, 2, Enum.HorizontalAlignment.Right, Enum.VerticalAlignment.Center)

		-- Multi-Tab Overflow Controls (`‹`, `›`, `+`, and `▾ N` Open Tabs Switcher!)
		local scrollLeftBtn = P.button(actionsBar, {
			name = "ScrollTabsLeftBtn",
			size = UDim2.fromOffset(20, 24),
			text = "",
			color = theme.color.muted,
			radius = theme.metrics.radius.lg,
			order = -4,
			zIndex = 23,
			onClick = function()
				local cx = tabsScroll.CanvasPosition.X
				tabsScroll.CanvasPosition = Vector2.new(math.max(0, cx - 150), 0)
			end,
		})
		local scrollLeftGlyph = P.frame(scrollLeftBtn, {
			name = "ChevronHolder",
			size = UDim2.fromOffset(14, 14),
			pos = UDim2.fromOffset(3, 5),
			zIndex = 24,
		})
		icons.codicon(scrollLeftGlyph, "chevronLeft", 14, theme.color.iconMuted, 24)

		local scrollRightBtn = P.button(actionsBar, {
			name = "ScrollTabsRightBtn",
			size = UDim2.fromOffset(20, 24),
			text = "",
			color = theme.color.muted,
			radius = theme.metrics.radius.lg,
			order = -3,
			zIndex = 23,
			onClick = function()
				local cx = tabsScroll.CanvasPosition.X
				tabsScroll.CanvasPosition = Vector2.new(cx + 150, 0)
			end,
		})
		local scrollRightGlyph = P.frame(scrollRightBtn, {
			name = "ChevronHolder",
			size = UDim2.fromOffset(14, 14),
			pos = UDim2.fromOffset(3, 5),
			zIndex = 24,
		})
		icons.codicon(scrollRightGlyph, "chevronRight", 14, theme.color.iconMuted, 24)

		local newTabBtn = P.button(actionsBar, {
			name = "NewTabBtn",
			size = UDim2.fromOffset(22, 24),
			text = "+",
			bold = true,
			textSize = theme.type.body,
			color = theme.color.tabActiveText,
			radius = theme.metrics.radius.lg,
			order = -2,
			zIndex = 23,
			onClick = function()
				commands.run("file.newUntitled")
			end,
		})

		local allTabsBtn = P.button(actionsBar, {
			name = "AllOpenTabsBtn",
			size = UDim2.fromOffset(36, 24),
			bg = theme.color.inputBg,
			hoverBg = theme.color.listHover,
			text = "",
			mono = true,
			bold = true,
			textSize = theme.type.tiny,
			color = theme.color.tabActiveText,
			radius = theme.metrics.radius.xs,
			order = -1,
			zIndex = 23,
			onClick = function()
				local items = {
					{ label = "New Untitled Tab", shortcut = "Ctrl+N", onClick = function() commands.run("file.newUntitled") end },
					{ separator = true },
				}
				local curActive = codeStore.active(pane)
				local curId = curActive and curActive.id or nil
				for idx, d in ipairs(codeStore.tabs) do
					local prefix = (d.id == curId) and "> " or "   "
					local dirtySuffix = d.dirty and " *" or ""
					items[#items + 1] = {
						label = string.format("%s%d. %s%s", prefix, idx, d.title, dirtySuffix),
						shortcut = d.langId or "",
						onClick = function()
							codeStore.activate(d.id, pane)
						end,
					}
				end
				items[#items + 1] = { separator = true }
				items[#items + 1] = { label = "Close Saved Tabs", onClick = function() codeStore.closeSaved() end }
				items[#items + 1] = { label = "Close All Clean Tabs", onClick = function() codeStore.closeAll() end }
				local p = actionsBar.AbsolutePosition
				overlay.dropdown(p.X, p.Y + h, items, 240)
			end,
		})
		allTabsBtn.BackgroundTransparency = 0.25
		local allTabsChevron = P.frame(allTabsBtn, {
			name = "AllTabsChevron",
			size = UDim2.fromOffset(12, 12),
			pos = UDim2.fromOffset(4, 6),
			zIndex = 24,
		})
		icons.codicon(allTabsChevron, "chevronDown", 12, theme.color.tabActiveText, 24)
		local allTabsCount = P.label(allTabsBtn, {
			name = "AllTabsCount",
			size = UDim2.fromOffset(16, 24),
			pos = UDim2.fromOffset(18, 0),
			text = "1",
			mono = true,
			bold = true,
			textSize = theme.type.tiny,
			color = theme.color.tabActiveText,
			zIndex = 24,
		})

		-- Language-gated Live Split Preview button (strictly hidden on non-previewable languages!)
		local previewBtn, previewGlyph, previewLabel = P.iconTextButton(actionsBar, {
			name = "OpenPreviewBtn_" .. pane,
			size = UDim2.fromOffset(78, 26),
			bg = theme.color.accent,
			hoverBg = theme.color.accentHover,
			color = Color3.fromRGB(255, 255, 255),
			iconColor = Color3.fromRGB(255, 255, 255),
			icon = "split",
			iconSize = 14,
			iconInset = 6,
			bold = true,
			text = "Preview",
			textSize = theme.type.caption,
			radius = theme.metrics.radius.xs,
			visible = false,
			order = 1,
			zIndex = 23,
			onClick = function()
				commands.run("preview.openToSide")
			end,
		})
		previewBtn.BackgroundTransparency = 0

		local runBtn = P.button(actionsBar, {
			name = "RunTabBtn",
			size = UDim2.fromOffset(28, 26),
			text = "",
			bold = true,
			color = theme.color.good,
			radius = theme.metrics.radius.xs,
			order = 2,
			zIndex = 23,
			onClick = function() commands.run("run.active") end,
		})
		local runGlyph = P.frame(runBtn, {
			name = "RunGlyph",
			size = UDim2.fromOffset(14, 14),
			pos = UDim2.fromOffset(7, 6),
			zIndex = 24,
		})
		icons.codicon(runGlyph, "run", 14, theme.color.good, 24)

		local saveBtn = P.button(actionsBar, {
			name = "SaveTabBtn",
			size = UDim2.fromOffset(34, 26),
			text = "",
			textSize = theme.type.caption,
			color = theme.color.sideBarText,
			radius = theme.metrics.radius.xs,
			order = 3,
			zIndex = 23,
			onClick = function() commands.run("file.save") end,
		})
		local saveGlyph = P.frame(saveBtn, {
			name = "SaveGlyph",
			size = UDim2.fromOffset(14, 14),
			pos = UDim2.fromOffset(10, 6),
			zIndex = 24,
		})
		icons.codicon(saveGlyph, "saveAll", 14, theme.color.sideBarText, 24)

		local splitBtn = P.button(actionsBar, {
			name = "SplitPaneBtn",
			size = UDim2.fromOffset(26, 26),
			text = "",
			textSize = theme.type.editor,
			color = theme.color.sideBarText,
			radius = theme.metrics.radius.xs,
			order = 4,
			zIndex = 23,
			onClick = function() codeStore.toggleSplit() end,
		})
		local splitGlyph = P.frame(splitBtn, {
			name = "SplitGlyph",
			size = UDim2.fromOffset(15, 15),
			pos = UDim2.fromOffset(6, 6),
			zIndex = 24,
		})
		icons.codicon(splitGlyph, "split", 15, theme.color.sideBarText, 24)

		local currentBarW = 800

		local function rebuild()
			local touchTargets = mobileMode or touchDesktopMode
			root.Size = UDim2.new(1, 0, 0, h)
			local compact = currentBarW < 520
			local totalTabs = #codeStore.tabs
			allTabsCount.Text = tostring(totalTabs)

			-- Show `‹ ›` scroll arrows when 3+ tabs are open and width allows
			local showArrows = (totalTabs >= 3) and (not compact)
			scrollLeftBtn.Visible = showArrows
			scrollRightBtn.Visible = showArrows
			saveBtn.Visible = not compact
			splitBtn.Visible = not compact
			previewBtn.Size = UDim2.fromOffset(compact and 40 or 72, touchTargets and 44 or 26)
			previewLabel.Visible = not compact

			local activeDoc = codeStore.active(pane)
			local activeId = activeDoc and activeDoc.id or nil
			local canPrev = (pane == "primary") and (activeDoc ~= nil) and languages.isPreviewable(activeDoc)
			previewBtn.Visible = canPrev

			-- Touch layouts enlarge every editor action so the bar stays tappable.
			local btnH = touchTargets and 44 or 26
			newTabBtn.Size = UDim2.fromOffset(touchTargets and 44 or 22, btnH)
			allTabsBtn.Size = UDim2.fromOffset(touchTargets and 44 or 36, btnH)
			scrollLeftBtn.Size = UDim2.fromOffset(touchTargets and 44 or 20, btnH)
			scrollRightBtn.Size = UDim2.fromOffset(touchTargets and 44 or 20, btnH)
			previewBtn.Size = UDim2.fromOffset(touchTargets and 72 or (compact and 40 or 72), btnH)
			previewLabel.Visible = not compact
			runBtn.Size = UDim2.fromOffset(touchTargets and 44 or 30, btnH)
			saveBtn.Size = UDim2.fromOffset(touchTargets and 46 or 36, btnH)
			splitBtn.Size = UDim2.fromOffset(touchTargets and 44 or 28, btnH)

			local actW
			if touchTargets then
				actW = 0
				for _, child in ipairs(actionsBar:GetChildren()) do
					if child:IsA("GuiButton") and child.Visible then
						actW = actW + child.Size.X.Offset + 2
					end
				end
				actW = math.min(actW, math.max(140, currentBarW - 90))
			else
				actW = compact and 136 or (showArrows and 254 or 210)
			end
			actionsBar.Size = UDim2.fromOffset(actW, h - 1)
			actionsBar.Position = UDim2.new(1, -(actW + 2), 0, 0)
			local actionW = touchTargets and (actW + 6) or (canPrev and 180 or 108)
			tabsScroll.Size = UDim2.new(1, -actionW, 1, -1)

			tabsScroll:ClearAllChildren()
			P.list(tabsScroll, Enum.FillDirection.Horizontal, 1)

			for idx, doc in ipairs(codeStore.tabs) do
				local isCurrent = (doc.id == activeId)
				local minTabW = touchTargets and 140 or 116
				local tabW = math.max(minTabW, math.min(216, #doc.title * 7 + (doc.pinned and 72 or 62)))
				local tabBtn = P.button(tabsScroll, {
					name = "Tab_" .. doc.title,
					size = UDim2.fromOffset(tabW, h - 1),
					bg = isCurrent and theme.color.tabActive or theme.color.tabInactive,
					hoverBg = isCurrent and theme.color.tabActive or theme.color.hover,
					text = "",
					order = idx,
					zIndex = 22,
					activeState = function() return isCurrent end,
					onClick = function()
						codeStore.activate(doc.id, pane)
					end,
				})
				tabBtn.BackgroundTransparency = root.BackgroundTransparency

				if isCurrent then
					P.frame(tabBtn, {
						name = "ActiveTopAccent",
						size = UDim2.new(1, 0, 0, touchTargets and 3 or 2),
						bg = theme.color.tabActiveTop,
						zIndex = 24,
					})
				end

				P.frame(tabBtn, {
					size = UDim2.new(0, 1, 1, 0),
					pos = UDim2.new(1, -1, 0, 0),
					bg = theme.color.border,
					zIndex = 23,
				})

				local badge = icons.fileBadge(tabBtn, doc.path ~= "" and doc.path or doc.langId, false, 23)
				badge.Position = UDim2.fromOffset(8, math.floor((h - 14) / 2))

				local titleX = 31
				if doc.pinned then
					local pinIc = icons.codicon(tabBtn, "pin", 13, theme.color.accent, 23)
					pinIc.Position = UDim2.fromOffset(29, math.floor((h - 13) / 2))
					titleX = 44
				end

				local closeSize = touchTargets and 30 or 20
				local closeH = touchTargets and (h - 1) or closeSize
				P.label(tabBtn, {
					size = UDim2.new(1, -(titleX + closeSize + 8), 1, 0),
					pos = UDim2.fromOffset(titleX, 0),
					text = doc.title,
					textSize = touchTargets and 13 or 12,
					color = isCurrent and theme.color.tabActiveText or theme.color.tabInactiveText,
					truncate = true,
					zIndex = 23,
				})

				-- VS Code shows a filled dot for unsaved work and swaps it for
				-- an X on hover; pinned tabs keep their pin glyph instead.
				local closeOrDot = P.button(tabBtn, {
					name = "CloseTabBtn",
					size = UDim2.fromOffset(closeSize, closeH),
					pos = UDim2.new(1, -(closeSize + 4), 0.5, -math.floor(closeH * 0.5)),
					text = "",
					color = doc.dirty and theme.color.tabActiveText or theme.color.muted,
					radius = theme.metrics.radius.xs,
					zIndex = 24,
					onClick = function()
						if doc.pinned then
							codeStore.togglePin(doc.id)
						else
							codeStore.requestClose(doc.id)
						end
					end,
				})
				closeOrDot.Active = true

				local glyphHolder = P.frame(closeOrDot, {
					name = "CloseGlyphHolder",
					size = UDim2.fromOffset(14, 14),
					pos = UDim2.fromOffset(math.floor((closeSize - 14) * 0.5), math.floor((closeH - 14) * 0.5)),
					zIndex = 25,
				})

				local function drawDirtyDot()
					glyphHolder:ClearAllChildren()
					P.frame(glyphHolder, {
						name = "DirtyDot",
						size = UDim2.fromOffset(9, 9),
						pos = UDim2.fromOffset(3, 3),
						bg = theme.color.tabActiveText,
						radius = theme.metrics.radius.xl,
						zIndex = 25,
					})
				end

				local function drawCloseGlyph()
					glyphHolder:ClearAllChildren()
					icons.codicon(glyphHolder, "close", 13, theme.color.tabActiveText, 25)
				end

				local function drawPinnedGlyph()
					glyphHolder:ClearAllChildren()
					icons.codicon(glyphHolder, "pin", 13, theme.color.tabActiveText, 25)
				end

				if doc.dirty then
					drawDirtyDot()
				elseif doc.pinned then
					drawPinnedGlyph()
				else
					drawCloseGlyph()
				end

				if doc.dirty and not doc.pinned then
					closeOrDot.MouseEnter:Connect(drawCloseGlyph)
					closeOrDot.MouseLeave:Connect(drawDirtyDot)
				end

				tabBtn.MouseButton2Click:Connect(function()
					local p = tabBtn.AbsolutePosition
					local menu = {
						{ label = doc.pinned and "Unpin Tab" or "Pin Tab", onClick = function() codeStore.togglePin(doc.id) end },
						{ label = "Save to Local Disk", shortcut = "Ctrl+S", onClick = function() codeStore.save(doc.id) end },
					}
					if languages.isPreviewable(doc) then
						menu[#menu + 1] = {
							label = "Open Preview to the Side",
							onClick = function()
								codeStore.activate(doc.id, "primary")
								commands.run("preview.openToSide")
							end,
						}
					end
					if doc.path and doc.path ~= "" then
						menu[#menu + 1] = {
							label = "Copy Relative Path",
							onClick = function()
								clipboard.copy(doc.path)
								overlay.toast("Copied: " .. doc.path, "info", 1.8)
							end,
						}
						if not doc.untitled then
							menu[#menu + 1] = {
								label = "Split Editor Right",
								onClick = function() codeStore.openFile(doc.path, { pane = "secondary" }) end,
							}
						end
					end
					menu[#menu + 1] = { separator = true }
					menu[#menu + 1] = { label = "Close", shortcut = "Ctrl+W", onClick = function() codeStore.requestClose(doc.id) end }
					menu[#menu + 1] = { label = "Close Others", onClick = function() codeStore.closeOthers(doc.id) end }
					menu[#menu + 1] = { label = "Close to the Right", onClick = function() codeStore.closeToRight(doc.id) end }
					menu[#menu + 1] = { label = "Close Saved", onClick = function() codeStore.closeSaved() end }
					menu[#menu + 1] = { label = "Close All Clean Tabs", onClick = function() codeStore.closeAll() end }
					overlay.dropdown(p.X, p.Y + h, menu, 210)
				end)
			end
		end

		codeStore.changed:connect(rebuild)
		theme.changed:connect(function()
			root.BackgroundColor3 = theme.color.tabBar
			bottomBorder.BackgroundColor3 = theme.color.border
			previewBtn.BackgroundColor3 = theme.color.accent
			splitBtn.TextColor3 = theme.color.sideBarText
			rebuild()
		end)

		rebuild()
		return {
			root = root,
			previewButton = previewBtn,
			allTabsButton = allTabsBtn,
			refresh = rebuild,
			reflow = function(barW)
				currentBarW = tonumber(barW) or currentBarW
				rebuild()
			end,
			height = function() return h end,
			setMobileMode = function(flag)
				mobileMode = flag == true
				h = (mobileMode or touchDesktopMode) and 45 or theme.sizes.tabBar
				rebuild()
			end,
			setTouchDesktopMode = function(flag)
				touchDesktopMode = flag == true and not mobileMode
				h = (mobileMode or touchDesktopMode) and 45 or theme.sizes.tabBar
				rebuild()
			end,
			setTransparency = function(bgTrans)
				root.BackgroundTransparency = bgTrans
				rebuild()
			end,
		}
	end

	return M
end
