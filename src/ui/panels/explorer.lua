-- VS Code Explorer Sidebar Viewlet:
-- Open Editors, Local Disk File Tree (`writefile`/`readfile`), and Live Roblox DataModel
-- Explorer (3D/GUI Eyedropper Picker, Copy Luau Path, Property Inspector & Script Decompiler).
return function(env)
	local P = env.require("ui/primitives")
	local responsive = env.require("ui/responsive")
	local theme = env.require("ui/theme")
	local icons = env.require("ui/icons")
	local explorerTreeMod = env.require("ui/code/explorer")
	local workspaceFs = env.require("runtime/workspace_fs")
	local codeStore = env.require("runtime/code_store")
	local clipboard = env.require("runtime/clipboard")
	local robloxExplorer = env.require("runtime/roblox_explorer")
	local commands = env.require("runtime/command_catalog")
	local decompiler = env.require("tools/decompiler")
	local fsSync = env.require("tools/fs_sync")
	local overlay = env.require("ui/overlay")

	local M = {}

	function M.new(parent)
		local root = P.frame(parent, {
			name = "ExplorerViewlet",
			size = UDim2.fromScale(1, 1),
			zIndex = 21,
		})

		-- Touch devices get taller rows and toolbar buttons so the workspace
		-- drawer stays usable with a finger.
		local touchTargets = false
		pcall(function() touchTargets = responsive.isTouchDevice() == true end)
		local ROW_H = touchTargets and 34 or 22
		local TITLE_H = touchTargets and 40 or 30
		local TOOL_H = touchTargets and 34 or 22
		local TOOL_W = touchTargets and 32 or 24

		local titleRow = P.frame(root, {
			size = UDim2.new(1, 0, 0, TITLE_H),
			zIndex = 22,
		})
		P.sectionTitle(titleRow, {
			name = "ExplorerTitle",
			size = UDim2.new(1, -134, 1, 0),
			pos = UDim2.fromOffset(12, 0),
			text = "EXPLORER",
			bold = true,
			textSize = theme.type.section,
			color = theme.color.sidebarTitle,
			zIndex = 23,
		})

		local toolRow = P.frame(titleRow, {
			size = UDim2.fromOffset(touchTargets and 172 or 128, TOOL_H),
			pos = UDim2.new(1, touchTargets and -176 or -132, 0, touchTargets and 3 or 2),
			zIndex = 23,
		})
		P.list(toolRow, Enum.FillDirection.Horizontal, 2, Enum.HorizontalAlignment.Right, Enum.VerticalAlignment.Center)

		local fileTree = nil
		local toolBtns = {}

		local function makeToolBtn(name, iconName, order, onClick)
			local btn = P.button(toolRow, {
				name = name,
				size = UDim2.fromOffset(TOOL_W, TOOL_H),
				hoverBg = theme.color.toolbarHover,
				text = "",
				order = order,
				zIndex = 24,
				onClick = onClick,
			})
			toolBtns[#toolBtns + 1] = { btn = btn, icon = iconName }
			return btn
		end

		local function redrawToolbarIcons()
			for _, spec in ipairs(toolBtns) do
				spec.btn:ClearAllChildren()
				local ic = icons.codicon(spec.btn, spec.icon, 16, theme.color.iconForeground, 25)
				ic.Position = UDim2.fromOffset(touchTargets and 8 or 4, touchTargets and 9 or 3)
			end
		end

		makeToolBtn("NewFileBtn", "newFile", 1, function()
			if fileTree then fileTree.promptNewFile("") end
		end)
		makeToolBtn("NewFolderBtn", "newFolder", 2, function()
			if fileTree then fileTree.promptNewFolder("") end
		end)
		makeToolBtn("ReloadDiskBtn", "refresh", 3, function()
			fsSync.reloadFromDisk()
			overlay.toast("Synced with local disk", "good", 2)
		end)
		makeToolBtn("SaveAllBtn", "saveAll", 4, function()
			local n = codeStore.saveAll()
			overlay.toast(string.format("Saved %d file(s) to disk", n), "good", 2)
		end)
		local bundleBtn = P.button(toolRow, {
			name = "BundleProjectBtn",
			size = UDim2.fromOffset(TOOL_W, TOOL_H),
			hoverBg = theme.color.toolbarHover,
			text = "",
			order = 5,
			zIndex = 24,
			onClick = function()
				commands.run("workspace.bundle")
			end,
		})
		toolBtns[#toolBtns + 1] = { btn = bundleBtn, icon = "package" }
		redrawToolbarIcons()

		local scroll = P.scroll(root, {
			name = "ExplorerScroll",
			size = UDim2.new(1, 0, 1, -TITLE_H),
			pos = UDim2.fromOffset(0, TITLE_H),
			zIndex = 22,
		})
		P.list(scroll, Enum.FillDirection.Vertical, 2)

		-- Section 1: Open Editors
		local openExpanded = true
		local openHeader = P.button(scroll, {
			name = "OpenEditorsHeader",
			size = UDim2.new(1, 0, 0, ROW_H),
			bg = theme.color.sideBarHeader,
			hoverBg = theme.color.listHover,
			text = "",
			order = 1,
			zIndex = 23,
		})
		local openChevron, openCaption = P.sectionHeaderParts(openHeader, {
			text = "OPEN EDITORS",
			expanded = true,
			height = ROW_H,
			bold = true,
			color = theme.color.sectionTitle,
			zIndex = 24,
		})

		local openList = P.frame(scroll, {
			name = "OpenEditorsList",
			size = UDim2.new(1, 0, 0, 0),
			order = 2,
			zIndex = 23,
		})
		openList.AutomaticSize = Enum.AutomaticSize.Y
		P.list(openList, Enum.FillDirection.Vertical, 1)

		-- Section 2: Local Disk Folder
		local wsHeader = P.frame(scroll, {
			size = UDim2.new(1, 0, 0, ROW_H),
			bg = theme.color.sideBarHeader,
			order = 3,
			zIndex = 23,
		})
		local wsChevron, wsCaption = P.sectionHeaderParts(wsHeader, {
			text = "WORKSPACE: " .. workspaceFs.activeName:upper(),
			expanded = true,
			height = ROW_H,
			bold = true,
			color = theme.color.sectionTitle,
			zIndex = 24,
		})

		local treeWrap = P.frame(scroll, {
			size = UDim2.new(1, 0, 0, 0),
			order = 4,
			zIndex = 23,
		})
		treeWrap.AutomaticSize = Enum.AutomaticSize.Y
		fileTree = explorerTreeMod.new(treeWrap)

		-- Section 3: Roblox Game DataModel Explorer + Eyedropper
		local gameExpanded = false
		local gameHeader = P.frame(scroll, {
			size = UDim2.new(1, 0, 0, ROW_H),
			bg = theme.color.sideBarHeader,
			order = 5,
			zIndex = 23,
		})
		local gameBtn = P.button(gameHeader, {
			name = "GameTreeToggle",
			size = UDim2.new(1, -58, 1, 0),
			hoverBg = theme.color.listHover,
			alignX = Enum.TextXAlignment.Left,
			text = "",
			zIndex = 24,
		})
		local gameChevron, gameCaption = P.sectionHeaderParts(gameBtn, {
			text = "ROBLOX DATAMODEL",
			expanded = false,
			height = ROW_H,
			bold = true,
			color = theme.color.sectionTitle,
			zIndex = 25,
		})
		local pickBtn = P.button(gameHeader, {
			name = "DataModelEyedropperBtn",
			size = UDim2.fromOffset(touchTargets and 58 or 52, touchTargets and 30 or 18),
			pos = UDim2.new(1, touchTargets and -62 or -56, 0, touchTargets and 2 or 2),
			hoverBg = theme.color.listHover,
			text = "",
			zIndex = 25,
			onClick = function()
				commands.run("roblox.pickInstance")
			end,
		})
		local pickGlyph = P.frame(pickBtn, {
			name = "PickGlyph",
			size = UDim2.fromOffset(14, 14),
			pos = UDim2.fromOffset(4, touchTargets and 8 or 2),
			zIndex = 26,
		})
		icons.codicon(pickGlyph, "target", 14, theme.color.iconForeground, 26)
		P.label(pickBtn, {
			name = "PickLabel",
			size = UDim2.fromOffset(34, touchTargets and 30 or 18),
			pos = UDim2.fromOffset(20, 0),
			text = "Pick",
			textSize = theme.type.caption,
			color = theme.color.iconForeground,
			zIndex = 26,
		})

		local gameContainer = P.frame(scroll, {
			size = UDim2.new(1, 0, 0, 0),
			visible = false,
			order = 6,
			zIndex = 23,
		})
		gameContainer.AutomaticSize = Enum.AutomaticSize.Y
		P.list(gameContainer, Enum.FillDirection.Vertical, 1)

		local function openInstanceInspector(inst)
			local props = robloxExplorer.inspectProperties(inst) or {}
			local luauPath = robloxExplorer.luauPathOf(inst)
			local clsName = tostring(inst.ClassName or "Instance")
			local isRemote = (clsName == "RemoteEvent" or clsName == "RemoteFunction" or clsName == "UnreliableRemoteEvent" or clsName == "BindableEvent" or clsName == "BindableFunction")

			local card = overlay.openModal("ExplorerPropTweakerModal", 440, 310)
			P.pad(card, 12, 14, 12, 14)

			P.label(card, {
				size = UDim2.new(1, -28, 0, 20),
				bold = true,
				textSize = theme.type.body,
				color = theme.color.tabActiveText,
				text = "Live Property Tweaker — " .. tostring(inst.Name) .. " (" .. clsName .. ")",
				truncate = true,
				zIndex = 232,
			})
			local tweakerClose = P.button(card, {
				size = UDim2.fromOffset(24, 22),
				pos = UDim2.new(1, -24, 0, 0),
				text = "",
				radius = theme.metrics.radius.xs,
				zIndex = 232,
				onClick = function() overlay.closeModal() end,
			})
			icons.codicon(tweakerClose, "close", 14, theme.color.sideBarText, 233)

			P.label(card, {
				size = UDim2.new(1, 0, 0, 16),
				pos = UDim2.fromOffset(0, 22),
				mono = true,
				textSize = theme.type.tiny,
				color = theme.color.accent,
				text = luauPath,
				truncate = true,
				zIndex = 232,
			})

			local propScroll = P.scroll(card, {
				name = "PropTweakerScroll",
				size = UDim2.new(1, 0, 1, -76),
				pos = UDim2.fromOffset(0, 42),
				bg = theme.color.editor,
				zIndex = 232,
			})
			P.pad(propScroll, 6, 6, 6, 6)
			P.list(propScroll, Enum.FillDirection.Vertical, 4)

			for idx, kv in ipairs(props) do
				local pName = tostring(kv.name or kv.key or "")
				local pVal = tostring(kv.value or "")
				local readOnly = (pName == "ClassName" or pName == "Children" or pName == "LuauPath")

				local row = P.frame(propScroll, {
					size = UDim2.new(1, 0, 0, 26),
					order = idx,
					zIndex = 233,
				})
				P.label(row, {
					size = UDim2.fromOffset(118, 26),
					mono = true,
					textSize = theme.type.caption,
					color = theme.color.sideBarText,
					text = pName,
					truncate = true,
					zIndex = 234,
				})
				if readOnly then
					P.label(row, {
						size = UDim2.new(1, -124, 1, 0),
						pos = UDim2.fromOffset(122, 0),
						mono = true,
						textSize = theme.type.caption,
						color = theme.color.muted,
						text = pVal,
						truncate = true,
						zIndex = 234,
					})
				else
					local _, vBox = P.input(row, {
						name = "PropInput_" .. pName,
						size = UDim2.new(1, -178, 0, 24),
						pos = UDim2.fromOffset(122, 1),
						mono = true,
						value = pVal,
						zIndex = 234,
					})
					local setBtn = P.button(row, {
						name = "PropApply_" .. pName,
						size = UDim2.fromOffset(50, 24),
						pos = UDim2.new(1, -50, 0, 1),
						bg = theme.color.inputBg,
						hoverBg = theme.color.accent,
						text = "Apply",
						textSize = theme.type.tiny,
						radius = theme.metrics.radius.md,
						zIndex = 234,
						onClick = function()
							local okS, msg = robloxExplorer.setPropertyLive(inst, pName, vBox.Text)
							if okS then
								vBox.Text = tostring(msg)
								overlay.toast("Updated " .. pName .. " = " .. tostring(msg), "good", 1.8)
							else
								overlay.toast("Set failed: " .. tostring(msg), "bad", 2.5)
							end
						end,
					})
					setBtn.BackgroundTransparency = 0
				end
			end

			local foot = P.frame(card, {
				size = UDim2.new(1, 0, 0, 26),
				pos = UDim2.new(0, 0, 1, -26),
				zIndex = 232,
			})
			P.list(foot, Enum.FillDirection.Horizontal, 6, Enum.HorizontalAlignment.Right)

			if isRemote then
				local remBtn = P.button(foot, {
					name = "PropGenRemoteBtn",
					size = UDim2.fromOffset(148, 24),
					bg = theme.color.good,
					color = Color3.fromRGB(16, 24, 20),
					bold = true,
					text = "Generate Remote Luau",
					textSize = theme.type.tiny,
					radius = theme.metrics.radius.lg,
					order = 1,
					zIndex = 233,
					onClick = function()
						local snip = robloxExplorer.generateRemoteSnippet(inst)
						overlay.closeModal()
						local doc = codeStore.newUntitled(snip, "luau")
						doc.title = tostring(inst.Name) .. "_Remote.luau"
						codeStore.changed:fire({ reason = "remoteSnippet", id = doc.id })
					end,
				})
				remBtn.BackgroundTransparency = 0
			end

			local snapBtn = P.button(foot, {
				name = "PropOpenSnapshotTabBtn",
				size = UDim2.fromOffset(132, 24),
				bg = theme.color.accent,
				hoverBg = theme.color.accentHover,
				color = Color3.fromRGB(255, 255, 255),
				bold = true,
				text = "Open in Editor Tab",
				textSize = theme.type.tiny,
				radius = theme.metrics.radius.lg,
				order = 2,
				zIndex = 233,
				onClick = function()
					overlay.closeModal()
					local lines = {
						"-- Roblox Instance Inspector",
						"local target = " .. luauPath,
						"local properties = {",
					}
					for _, kv in ipairs(props) do
						lines[#lines + 1] = string.format("\t[%q] = %q,", tostring(kv.name or kv.key), tostring(kv.value))
					end
					lines[#lines + 1] = "}"
					local doc = codeStore.newUntitled(table.concat(lines, "\n"), "luau")
					doc.title = "Inspect: " .. tostring(inst.Name)
					codeStore.changed:fire({ reason = "inspect", id = doc.id })
				end,
			})
			snapBtn.BackgroundTransparency = 0
		end

		local expandedInstances = {}
		local function renderGameTree()
			gameContainer:ClearAllChildren()
			if not gameExpanded then return end
			P.list(gameContainer, Enum.FillDirection.Vertical, 1)
			local ord = 0

			local function walkInst(inst, _labelName, depth)
				if depth > 5 or ord > 80 then return end
				for _, ch in ipairs(robloxExplorer.childrenOf(inst, 40)) do
					ord = ord + 1
					local row = P.frame(gameContainer, {
						size = UDim2.new(1, 0, 0, ROW_H),
						order = ord,
						zIndex = 24,
					})
					local mainBtn = P.button(row, {
						size = UDim2.new(1, -42, 1, 0),
						hoverBg = theme.color.listHover,
						alignX = Enum.TextXAlignment.Left,
						text = "",
						zIndex = 25,
						onClick = function()
							if ch.isScript then
								decompiler.openInstanceScript(ch.instance, true)
								overlay.toast("Decompiled & saved " .. ch.name .. " to disk", "good", 2.5)
							elseif ch.hasChildren then
								expandedInstances[ch.instance] = not expandedInstances[ch.instance]
								renderGameTree()
							else
								openInstanceInspector(ch.instance)
							end
						end,
					})
					local indentPx = 8 + depth * 12
					local glyph = P.frame(mainBtn, {
						name = "Glyph",
						size = UDim2.fromOffset(14, 14),
						pos = UDim2.fromOffset(indentPx, math.floor((ROW_H - 14) * 0.5)),
						zIndex = 26,
					})
					if ch.isScript then
						icons.codicon(glyph, "terminal", 14, theme.color.accent, 26)
					elseif ch.hasChildren then
						icons.codicon(glyph, expandedInstances[ch.instance] and "chevronDown" or "chevronRight", 14, theme.color.iconMuted, 26)
					else
						icons.codicon(glyph, "package", 14, theme.color.iconMuted, 26)
					end
					P.label(mainBtn, {
						size = UDim2.new(1, -(indentPx + 52), 1, 0),
						pos = UDim2.fromOffset(indentPx + 18, 0),
						text = ch.name .. " (" .. ch.className .. ")",
						textSize = theme.type.body,
						color = ch.isScript and theme.color.accent or theme.color.sideBarText,
						truncate = true,
						zIndex = 26,
					})

					-- Copy Luau Path
					local copyBtn = P.button(row, {
						name = "CopyPath_" .. ch.name,
						size = UDim2.fromOffset(touchTargets and 24 or 18, touchTargets and 24 or 18),
						pos = UDim2.new(1, touchTargets and -46 or -40, 0, touchTargets and 5 or 1),
						text = "",
						zIndex = 26,
						onClick = function()
							local lp = robloxExplorer.luauPathOf(ch.instance)
							clipboard.copy(lp)
							overlay.toast("Copied Luau path: " .. lp, "good", 2.2)
						end,
					})
					icons.codicon(copyBtn, "clipboard", 14, theme.color.iconMuted, 27)

					-- Inspect Properties
					local inspectBtn = P.button(row, {
						name = "InspectInst_" .. ch.name,
						size = UDim2.fromOffset(touchTargets and 24 or 18, touchTargets and 24 or 18),
						pos = UDim2.new(1, touchTargets and -26 or -20, 0, touchTargets and 5 or 1),
						text = "",
						zIndex = 26,
						onClick = function()
							openInstanceInspector(ch.instance)
						end,
					})
					icons.codicon(inspectBtn, "goToDef", 14, theme.color.iconMuted, 27)

					if expandedInstances[ch.instance] then
						walkInst(ch.instance, ch.name, depth + 1)
					end
				end
			end

			for _, rootSvc in ipairs(robloxExplorer.rootServices()) do
				ord = ord + 1
				local svcInst = rootSvc.instance
				local svcBtn = P.button(gameContainer, {
					size = UDim2.new(1, 0, 0, ROW_H),
					hoverBg = theme.color.listHover,
					alignX = Enum.TextXAlignment.Left,
					text = "",
					order = ord,
					zIndex = 24,
					onClick = function()
						expandedInstances[svcInst] = not expandedInstances[svcInst]
						renderGameTree()
					end,
				})
				local svcGlyph = P.frame(svcBtn, {
					name = "Glyph",
					size = UDim2.fromOffset(14, 14),
					pos = UDim2.fromOffset(8, math.floor((ROW_H - 14) * 0.5)),
					zIndex = 25,
				})
				icons.codicon(svcGlyph, expandedInstances[svcInst] and "chevronDown" or "chevronRight", 14, theme.color.iconMuted, 25)
				P.label(svcBtn, {
					size = UDim2.new(1, -40, 1, 0),
					pos = UDim2.fromOffset(26, 0),
					text = rootSvc.name,
					bold = true,
					textSize = theme.type.body,
					color = theme.color.sideBarText,
					truncate = true,
					zIndex = 25,
				})
				if expandedInstances[svcInst] then
					walkInst(svcInst, rootSvc.name, 2)
				end
			end
		end

		gameBtn.Activated:Connect(function()
			gameExpanded = not gameExpanded
			gameChevron:ClearAllChildren()
			icons.codicon(gameChevron, gameExpanded and "chevronDown" or "chevronRight", 14, theme.color.iconMuted, 26)
			gameContainer.Visible = gameExpanded
			renderGameTree()
		end)

		local function renderOpenEditors()
			openList:ClearAllChildren()
			openList.Visible = openExpanded
			openCaption.Text = string.format("OPEN EDITORS (%d)", #codeStore.tabs)
			openChevron:ClearAllChildren()
			icons.codicon(openChevron, openExpanded and "chevronDown" or "chevronRight", 14, theme.color.iconMuted, 25)
			if not openExpanded then return end

			P.list(openList, Enum.FillDirection.Vertical, 1)
			local activeDoc = codeStore.active()
			for idx, tab in ipairs(codeStore.tabs) do
				local isCur = activeDoc and activeDoc.id == tab.id
				local row = P.button(openList, {
					name = "OpenEditor_" .. tab.title,
					size = UDim2.new(1, 0, 0, ROW_H),
					bg = isCur and theme.color.listActiveSelection or nil,
					hoverBg = theme.color.listHover,
					text = "",
					order = idx,
					zIndex = 24,
					activeState = function() return isCur end,
					onClick = function() codeStore.activate(tab.id) end,
				})
				local openEditorClose = P.button(row, {
					name = "CloseOpenEditorBtn",
					size = UDim2.fromOffset(touchTargets and 24 or 16, touchTargets and 24 or 16),
					pos = UDim2.fromOffset(6, touchTargets and 5 or 2),
					text = "",
					color = tab.dirty and theme.color.tabActiveText or theme.color.muted,
					radius = theme.metrics.radius.sm,
					zIndex = 25,
					onClick = function() codeStore.requestClose(tab.id) end,
				})
				local openEditorGlyph = P.frame(openEditorClose, {
					name = "CloseGlyphHolder",
					size = UDim2.fromOffset(12, 12),
					pos = UDim2.fromOffset(
						math.floor(((touchTargets and 24 or 16) - 12) * 0.5),
						math.floor(((touchTargets and 24 or 16) - 12) * 0.5)),
					zIndex = 26,
				})
				if tab.dirty then
					P.frame(openEditorGlyph, {
						name = "DirtyDot",
						size = UDim2.fromOffset(8, 8),
						pos = UDim2.fromOffset(2, 2),
						bg = theme.color.tabActiveText,
						radius = theme.metrics.radius.xl,
						zIndex = 26,
					})
				else
					icons.codicon(openEditorGlyph, "close", 12, theme.color.muted, 26)
				end
				local badge = icons.fileBadge(row, tab.path ~= "" and tab.path or tab.langId, false, 25)
				badge.Position = UDim2.fromOffset(24, touchTargets and 9 or 3)
				P.label(row, {
					size = UDim2.new(1, -50, 1, 0),
					pos = UDim2.fromOffset(46, 0),
					text = tab.title,
					textSize = theme.type.body,
					color = isCur and theme.color.tabActiveText or theme.color.sideBarText,
					truncate = true,
					zIndex = 25,
				})
			end
		end

		openHeader.Activated:Connect(function()
			openExpanded = not openExpanded
			renderOpenEditors()
		end)

		codeStore.changed:connect(renderOpenEditors)
		workspaceFs.changed:connect(function()
			wsCaption.Text = "WORKSPACE: " .. workspaceFs.activeName:upper()
		end)
		theme.changed:connect(function()
			openHeader.BackgroundColor3 = theme.color.sideBarHeader
			wsHeader.BackgroundColor3 = theme.color.sideBarHeader
			gameHeader.BackgroundColor3 = theme.color.sideBarHeader
			redrawToolbarIcons()
			renderOpenEditors()
			if gameExpanded then renderGameTree() end
		end)

		renderOpenEditors()
		return {
			root = root,
			fileTree = fileTree,
		}
	end

	return M
end
