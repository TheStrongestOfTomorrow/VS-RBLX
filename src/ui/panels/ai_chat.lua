-- VS Code-Style Integrated AI Secondary Sidebar (`src/ui/panels/ai_chat.lua`).
-- 100% original VS-RBLX UI modelled after VS Code's Secondary AI Chat & Diff Review panel.
-- Multi-provider (Smart Luau zero-key, OpenAI, Anthropic, OpenRouter, DeepSeek, Custom),
-- Vault-encrypted API keys, `#file` / `#problems` / `#remotes` context chips,
-- 3-mode Permission Gate (`Ask First` / `Auto` / `Read Only`), and 1-click Diff / Apply!
-- Agent loop & tool engineering inspired by Project UAI (MIT © CarlDV / Project-Ptolemy).
return function(env)
	local P = env.require("ui/primitives")
	local theme = env.require("ui/theme")
	local icons = env.require("ui/icons")
	local overlay = env.require("ui/overlay")
	local config = env.require("runtime/config")
	local codeStore = env.require("runtime/code_store")
	local codeDiff = env.require("runtime/code_diff")
	local clipboard = env.require("runtime/clipboard")
	local cryptoVault = env.require("runtime/crypto_vault")
	local commands = env.require("runtime/command_catalog")
	local providers = env.require("ai/providers")
	local util = env.require("runtime/util")
	local agentLoop = env.require("ai/agent_loop")
	local aiRecipes = env.require("ai/recipes")
	local uaiAdapter = env.require("ai/uai_adapter")

	local M = {}

	local function openApiKeyModal(onSaved)
		local p = providers.getProvider()
		local card = overlay.openModal("AiProviderKeyModal", 440, 288)
		P.pad(card, 12, 14, 12, 14)

		P.label(card, {
			size = UDim2.new(1, -28, 0, 20),
			text = "AI Provider & Endpoint Settings",
			bold = true,
			textSize = theme.type.body,
			color = theme.color.tabActiveText,
			zIndex = 232,
		})
		local apiCloseBtn = P.button(card, {
			size = UDim2.fromOffset(24, 22),
			pos = UDim2.new(1, -24, 0, 0),
			text = "",
			radius = theme.metrics.radius.xs,
			zIndex = 232,
			onClick = function() overlay.closeModal() end,
		})
		icons.codicon(apiCloseBtn, "close", 14, theme.color.sideBarText, 233)

		local vaultNote = cryptoVault.isEncrypted()
			and (cryptoVault.isUnlocked() and "Stored inside Zero-Knowledge Master Vault (`vault.enc`)." or "Master Vault is LOCKED — unlock it first to save keys.")
			or "Stored locally (enable Zero-Knowledge Vault encryption from the Title Bar anytime)."

		P.label(card, {
			size = UDim2.new(1, 0, 0, 18),
			pos = UDim2.fromOffset(0, 24),
			text = "Provider: " .. p.name .. "  ·  Model: " .. providers.activeModel(),
			textSize = theme.type.caption,
			color = theme.color.accent,
			truncate = true,
			zIndex = 232,
		})
		P.label(card, {
			size = UDim2.new(1, 0, 0, 18),
			pos = UDim2.fromOffset(0, 42),
			text = vaultNote,
			textSize = theme.type.tiny,
			color = theme.color.muted,
			truncate = true,
			zIndex = 232,
		})

		local _, keyBox = P.input(card, {
			name = "AiApiKeyInput",
			size = UDim2.new(1, 0, 0, 28),
			pos = UDim2.fromOffset(0, 68),
			mono = true,
			value = providers.getApiKey(p.id),
			placeholder = p.requiresKey
				and ("sk-... (" .. p.name .. " API Key)")
				or (p.id == "kilo" and "Optional Kilo key (not needed for :free models!)" or "Optional API key (not required for this mode)"),
			zIndex = 232,
		})

		local _, endpointBox = P.input(card, {
			name = "AiCustomEndpointInput",
			size = UDim2.new(1, -138, 0, 26),
			pos = UDim2.fromOffset(0, 104),
			mono = true,
			value = tostring(config.get("ai.customEndpoint", "http://127.0.0.1:11434/v1/chat/completions")),
			placeholder = "Custom OpenAI URL (when Custom selected)",
			zIndex = 232,
		})
		local _, modelBox = P.input(card, {
			name = "AiCustomModelInput",
			size = UDim2.fromOffset(132, 26),
			pos = UDim2.new(1, -132, 0, 104),
			mono = true,
			value = providers.activeModel(),
			placeholder = "Model ID",
			zIndex = 232,
		})

		local statusLbl = P.label(card, {
			size = UDim2.new(1, 0, 0, 18),
			pos = UDim2.fromOffset(0, 136),
			text = "",
			textSize = theme.type.caption,
			color = theme.color.bad,
			truncate = true,
			zIndex = 232,
		})

		local pool = providers.apiKeyPoolStatus(p.id)
		P.label(card, { size = UDim2.new(1, 0, 0, 16), pos = UDim2.fromOffset(0, 178), text = "Optional explicit key pool (up to 5); keys stay masked and rotate only after rate limits.", textSize = theme.type.micro, color = theme.color.muted, truncate = true, zIndex = 233 })
		P.button(card, { name = "AiKeyPoolManageBtn", size = UDim2.fromOffset(174, 24), pos = UDim2.fromOffset(0, 198), bg = theme.color.inputBg, text = pool.enabled and ("Manage pool · " .. tostring(pool.count) .. " keys") or "Set provider key pool...", textSize = theme.type.micro, radius = theme.metrics.radius.md, zIndex = 233, onClick = function()
			overlay.prompt({ title = "Provider key pool", placeholder = "key-one, key-two (max 5)", onConfirm = function(value)
				local keys = {}; for item in tostring(value or ""):gmatch("[^,]+") do keys[#keys + 1] = util.trim(item) end
				local ok, err = providers.setApiKeyPool(p.id, keys, true)
				if ok then overlay.toast("Provider key pool enabled; configured secrets stay hidden", "good", 3) else overlay.toast(tostring(err), "warn", 3) end
			end })
		end })
		P.button(card, { name = "AiKeyPoolDisableBtn", size = UDim2.fromOffset(92, 24), pos = UDim2.fromOffset(180, 198), bg = theme.color.sideBar, text = "Disable pool", textSize = theme.type.micro, radius = theme.metrics.radius.md, zIndex = 233, onClick = function() providers.setApiKeyPoolEnabled(false); overlay.toast("Provider key pool disabled", "info", 2) end })

		local btnRow = P.frame(card, {
			size = UDim2.new(1, 0, 0, 28),
			pos = UDim2.new(0, 0, 1, -28),
			zIndex = 232,
		})
		P.list(btnRow, Enum.FillDirection.Horizontal, 6, Enum.HorizontalAlignment.Right)

		if cryptoVault.isEncrypted() and not cryptoVault.isUnlocked() then
			local unlockBtn = P.iconTextButton(btnRow, {
				size = UDim2.fromOffset(118, 26),
				bg = theme.color.warn,
				color = Color3.fromRGB(20, 20, 20),
				iconColor = Color3.fromRGB(20, 20, 20),
				icon = "lock",
				bold = true,
				text = "Unlock Vault",
				textSize = theme.type.caption,
				radius = theme.metrics.radius.xs,
				order = 1,
				zIndex = 233,
				onClick = function()
					commands.run("vault.open")
				end,
			})
			unlockBtn.BackgroundTransparency = 0
		end

		local saveBtn = P.button(btnRow, {
			name = "AiSaveKeyBtn",
			size = UDim2.fromOffset(128, 26),
			bg = theme.color.accent,
			hoverBg = theme.color.accentHover,
			color = Color3.fromRGB(255, 255, 255),
			bold = true,
			text = "Save AI Settings",
			textSize = theme.type.caption,
			radius = theme.metrics.radius.lg,
			order = 2,
			zIndex = 233,
			onClick = function()
				config.set("ai.customEndpoint", endpointBox.Text, { quiet = true })
				config.set("ai.model", modelBox.Text, { immediate = true })
				if keyBox.Text ~= "" or not cryptoVault.isEncrypted() then
					local okK, errK = providers.setApiKey(p.id, keyBox.Text)
					if not okK then
						statusLbl.Text = tostring(errK)
						return
					end
				end
				overlay.closeModal()
				if onSaved then onSaved() end
				overlay.toast("Saved AI settings (" .. p.name .. " · " .. modelBox.Text .. ")", "good", 2.4)
			end,
		})
		saveBtn.BackgroundTransparency = 0
	end

	function M.new(parent, callbacks)
		callbacks = callbacks or {}
		local attachFile = true
		local attachProblems = false
		local attachRemotes = false
		local promptBox = nil
		local pendingRecipeContext = nil

		local root = P.frame(parent, {
			name = "AIChatSidebar",
			size = UDim2.fromScale(1, 1),
			bg = theme.color.sideBar,
			clip = true,
			visible = false,
			zIndex = 20,
		})
		local leftBorder = P.frame(root, {
			size = UDim2.new(0, 1, 1, 0),
			bg = theme.color.border,
			zIndex = 24,
		})

		-- Top VS Code Secondary Sidebar Header
		local header = P.frame(root, {
			name = "AIChatHeader",
			size = UDim2.new(1, -1, 0, 30),
			pos = UDim2.fromOffset(1, 0),
			bg = theme.color.sideBarHeader,
			zIndex = 21,
		})
		local threadBtn = P.button(header, {
			name = "AiThreadBtn",
			size = UDim2.new(1, -100, 1, 0),
			pos = UDim2.fromOffset(6, 0),
			alignX = Enum.TextXAlignment.Left,
			hoverBg = theme.color.hover,
			text = "",
			bold = true,
			textSize = theme.type.tiny,
			color = theme.color.tabActiveText,
			truncate = true,
			radius = theme.metrics.radius.md,
			zIndex = 22,
		})

		local hdrBtns = P.frame(header, {
			size = UDim2.fromOffset(90, 30),
			pos = UDim2.new(1, -92, 0, 0),
			zIndex = 22,
		})
		P.list(hdrBtns, Enum.FillDirection.Horizontal, 2, Enum.HorizontalAlignment.Right, Enum.VerticalAlignment.Center)

		local function refreshThreadLabel()
			local current = agentLoop.currentThread()
			threadBtn.Text = (current and current.title or "AI Chat")
		end

		local function showThreadResults(matches, x, y)
			local items = {}
			for _, thread in ipairs(matches) do
				local threadId = thread.id
				items[#items + 1] = {
					label = (thread.archived and "[archived] " or "") .. thread.title,
					shortcut = tostring(thread.messageCount) .. " msgs",
					onClick = function()
						local ok, err = agentLoop.switchThread(threadId)
						if not ok then overlay.toast(tostring(err), "warn", 2) end
						refreshThreadLabel()
					end,
				}
			end
			if #items == 0 then
				items[1] = { label = "No matching chats", onClick = function() end }
			end
			overlay.dropdown(x, y, items, 250)
		end

		local function openGoalManager()
			local card = overlay.openModal("AiThreadGoalsModal", 440, 420)
			P.pad(card, 10, 12, 10, 12)
			P.label(card, {
				name = "AiGoalsTitle",
				size = UDim2.new(1, 0, 0, 20),
				text = "THREAD GOALS & CONTEXT",
				bold = true,
				textSize = theme.type.small,
				color = theme.color.tabActiveText,
				zIndex = 232,
			})
			P.label(card, {
				size = UDim2.new(1, 0, 0, 18),
				pos = UDim2.fromOffset(0, 22),
				text = "Saved only in this chat; included as planning context.",
				textSize = theme.type.tiny,
				color = theme.color.muted,
				truncate = true,
				zIndex = 232,
			})
			local goalScroll = P.scroll(card, {
				name = "AiGoalsScroll",
				size = UDim2.new(1, 0, 1, -112),
				pos = UDim2.fromOffset(0, 44),
				bg = theme.color.editor,
				barThickness = 4,
				zIndex = 232,
			})
			P.pad(goalScroll, 4, 4, 4, 4)
			P.list(goalScroll, Enum.FillDirection.Vertical, 5)

			local function renderGoals()
				goalScroll:ClearAllChildren()
				P.pad(goalScroll, 4, 4, 4, 4)
				P.list(goalScroll, Enum.FillDirection.Vertical, 5)
				local goals = agentLoop.listGoals()
				if #goals == 0 then
					P.label(goalScroll, {
						size = UDim2.new(1, 0, 0, 36),
						text = "No goals yet. Add a goal with a concrete completion check.",
						textSize = theme.type.tiny,
						color = theme.color.muted,
						wrap = true,
						zIndex = 233,
					})
				end
				for index, goal in ipairs(goals) do
					local row = P.frame(goalScroll, {
						name = "AiGoal_" .. goal.id,
					size = UDim2.new(1, 0, 0, 74),
						bg = theme.color.inputBg,
					radius = theme.metrics.radius.lg,
						order = index,
						zIndex = 233,
					})
					P.label(row, {
						size = UDim2.new(1, -8, 0, 18),
						pos = UDim2.fromOffset(4, 2),
						text = "[" .. goal.status .. "] " .. goal.text,
						textSize = theme.type.tiny,
						color = goal.status == "blocked" and theme.color.bad or theme.color.tabActiveText,
						truncate = true,
						zIndex = 234,
					})
					P.label(row, {
						size = UDim2.new(1, -8, 0, 14),
						pos = UDim2.fromOffset(4, 20),
						text = goal.status == "blocked" and ("Blocker: " .. goal.blocker) or (goal.criteria ~= "" and ("Done when: " .. goal.criteria) or "No completion criteria set"),
						textSize = theme.type.micro,
						color = theme.color.muted,
						truncate = true,
						zIndex = 234,
					})
					local stateOrder = { todo = "in_progress", in_progress = "done", done = "todo", blocked = "in_progress" }
					P.button(row, {
						name = "AiGoalStatus_" .. goal.id,
						size = UDim2.fromOffset(88, 26),
						pos = UDim2.fromOffset(4, 44),
						bg = theme.color.sideBar,
						text = goal.status == "done" and "Reopen" or "Next status",
						textSize = theme.type.micro,
						radius = theme.metrics.radius.md,
						zIndex = 235,
						onClick = function()
							local ok, err = agentLoop.updateGoal(goal.id, stateOrder[goal.status])
							if not ok then overlay.toast(tostring(err), "warn", 2) end
							renderGoals()
						end,
					})
					P.button(row, {
						name = "AiGoalBlock_" .. goal.id,
						size = UDim2.fromOffset(68, 26),
						pos = UDim2.fromOffset(96, 44),
						bg = theme.color.sideBar,
						text = goal.status == "blocked" and "Unblock" or "Block...",
						textSize = theme.type.micro,
						radius = theme.metrics.radius.md,
						zIndex = 235,
						onClick = function()
							if goal.status == "blocked" then
								agentLoop.updateGoal(goal.id, "in_progress")
								renderGoals()
								return
							end
							overlay.prompt({
								title = "What is blocking this goal?",
								placeholder = "Describe the blocker",
								onConfirm = function(note)
									local ok, err = agentLoop.updateGoal(goal.id, "blocked", note)
									if not ok then overlay.toast(tostring(err), "warn", 2) end
									openGoalManager()
								end,
							})
						end,
					})
					P.button(row, {
						name = "AiGoalRemove_" .. goal.id,
						size = UDim2.fromOffset(58, 26),
						pos = UDim2.fromOffset(168, 44),
						bg = theme.color.sideBar,
						text = "Remove",
						textSize = theme.type.micro,
						radius = theme.metrics.radius.md,
						zIndex = 235,
						onClick = function()
							overlay.confirm({
								title = "Remove this goal?",
								message = goal.text,
								primaryText = "Remove",
								onPrimary = function()
									agentLoop.removeGoal(goal.id)
									openGoalManager()
								end,
							})
						end,
					})
				end
			end
			renderGoals()

			local actions = P.frame(card, {
				size = UDim2.new(1, 0, 0, 30),
				pos = UDim2.new(0, 0, 1, -30),
				zIndex = 235,
			})
			P.button(actions, {
				name = "AiGoalAddBtn",
				size = UDim2.fromOffset(86, 28),
				bg = theme.color.accent,
				text = "+ Goal",
				textSize = theme.type.tiny,
				radius = theme.metrics.radius.md,
				zIndex = 236,
				onClick = function()
					overlay.prompt({
						title = "Add a thread goal",
						placeholder = "Outcome to achieve",
						onConfirm = function(text)
							overlay.prompt({
								title = "Completion criteria (optional)",
								placeholder = "How will you verify it is done?",
								onConfirm = function(criteria)
									local id, err = agentLoop.addGoal(text, criteria)
									if not id then overlay.toast(tostring(err), "warn", 2) end
									openGoalManager()
								end,
							})
						end,
					})
				end,
			})
			P.button(actions, {
				name = "AiGoalSummaryBtn",
				size = UDim2.fromOffset(118, 28),
				pos = UDim2.fromOffset(90, 0),
				bg = theme.color.sideBar,
				text = "Context note...",
				textSize = theme.type.tiny,
				radius = theme.metrics.radius.md,
				zIndex = 236,
				onClick = function()
					overlay.prompt({
						title = "Set thread context note",
						default = agentLoop.getContextSummary(),
						placeholder = "Concise context to keep across this chat",
						onConfirm = function(value)
							local ok, err = agentLoop.setContextSummary(value)
							if not ok then overlay.toast(tostring(err), "warn", 2) end
							openGoalManager()
						end,
					})
				end,
			})
			P.button(actions, {
				name = "AiGoalCloseBtn",
				size = UDim2.fromOffset(54, 28),
				pos = UDim2.new(1, -54, 0, 0),
				bg = theme.color.sideBar,
				text = "Close",
				textSize = theme.type.tiny,
				radius = theme.metrics.radius.md,
				zIndex = 236,
				onClick = function() overlay.closeModal() end,
			})
		end

		local function updateRecipePlaceholder()
			if not promptBox then return end
			promptBox.PlaceholderText = pendingRecipeContext
				and ("Recipe attached for next request: " .. pendingRecipeContext.title)
				or "Ask AI to write, refactor, or inspect Roblox... (Ctrl+I for inline edit)"
		end

		local openRecipeManager
		local function editRecipe(recipe)
			local card = overlay.openModal("AiRecipeEditorModal", 460, 370)
			P.pad(card, 10, 12, 10, 12)
			P.label(card, {
				name = "AiRecipeEditorTitle",
				size = UDim2.new(1, 0, 0, 20),
				text = recipe and "EDIT LOCAL RECIPE / NOTE" or "NEW LOCAL RECIPE / NOTE",
				bold = true,
				textSize = theme.type.small,
				color = theme.color.tabActiveText,
				zIndex = 232,
			})
			local _, titleBox = P.input(card, {
				name = "AiRecipeTitleField",
				size = UDim2.new(1, 0, 0, 28),
				pos = UDim2.fromOffset(0, 26),
				value = recipe and recipe.title or "",
				placeholder = "Title",
				textSize = theme.type.caption,
				zIndex = 232,
			})
			local _, sourceBox = P.input(card, {
				name = "AiRecipeSourceField",
				size = UDim2.new(1, 0, 0, 26),
				pos = UDim2.fromOffset(0, 58),
				value = recipe and recipe.source or "",
				placeholder = "Source / provenance (optional)",
				textSize = theme.type.tiny,
				zIndex = 232,
			})
			local tagsText = recipe and table.concat(recipe.tags or {}, ", ") or ""
			local _, tagsBox = P.input(card, {
				name = "AiRecipeTagsField",
				size = UDim2.new(1, 0, 0, 26),
				pos = UDim2.fromOffset(0, 88),
				value = tagsText,
				placeholder = "Tags separated by commas",
				textSize = theme.type.tiny,
				zIndex = 232,
			})
			local _, bodyBox = P.input(card, {
				name = "AiRecipeBodyField",
				size = UDim2.new(1, 0, 1, -166),
				pos = UDim2.fromOffset(0, 118),
				value = recipe and recipe.body or "",
				placeholder = "Recipe or technical note (max 5,000 bytes)",
				multiLine = true,
				textSize = theme.type.tiny,
				zIndex = 232,
			})
			local actions = P.frame(card, {
				size = UDim2.new(1, 0, 0, 30),
				pos = UDim2.new(0, 0, 1, -30),
				zIndex = 233,
			})
			P.button(actions, {
				name = "AiRecipeSaveBtn",
				size = UDim2.fromOffset(76, 28),
				bg = theme.color.accent,
				text = "Save",
				textSize = theme.type.tiny,
				radius = theme.metrics.radius.md,
				zIndex = 234,
				onClick = function()
					local tags = {}
					for tag in tostring(tagsBox.Text or ""):gmatch("[^,]+") do tags[#tags + 1] = util.trim(tag) end
					local ok, err
					if recipe then
						ok, err = aiRecipes.update(recipe.id, {
							title = titleBox.Text,
							body = bodyBox.Text,
							source = sourceBox.Text,
							tags = tags,
						})
					else
						local id, createErr = aiRecipes.create(titleBox.Text, bodyBox.Text, sourceBox.Text, tags)
						ok, err = id ~= nil, createErr
					end
					if not ok then overlay.toast(tostring(err), "warn", 3) return end
					openRecipeManager()
				end,
			})
			P.button(actions, {
				name = "AiRecipeCancelBtn",
				size = UDim2.fromOffset(74, 28),
				pos = UDim2.new(1, -74, 0, 0),
				bg = theme.color.sideBar,
				text = "Cancel",
				textSize = theme.type.tiny,
				radius = theme.metrics.radius.md,
				zIndex = 234,
				onClick = function() openRecipeManager() end,
			})
		end

		openRecipeManager = function(query)
			local recipes, listErr = aiRecipes.search(query or "")
			if not recipes then
				overlay.toast(tostring(listErr), "warn", 4)
				return
			end
			local card = overlay.openModal("AiRecipesModal", 460, 420)
			P.pad(card, 10, 12, 10, 12)
			P.label(card, {
				name = "AiRecipesTitle",
				size = UDim2.new(1, 0, 0, 20),
				text = "LOCAL RECIPES & TECHNICAL NOTES",
				bold = true,
				textSize = theme.type.small,
				color = theme.color.tabActiveText,
				zIndex = 232,
			})
			local storage = aiRecipes.storageInfo()
			P.label(card, {
				size = UDim2.new(1, 0, 0, 18),
				pos = UDim2.fromOffset(0, 22),
				text = storage.encrypted and "Encrypted in Master Vault" or "Local executor storage · unencrypted",
				textSize = theme.type.tiny,
				color = storage.encrypted and theme.color.good or theme.color.warn,
				truncate = true,
				zIndex = 232,
			})
			local searchBtn = P.button(card, {
				name = "AiRecipeSearchBtn",
				size = UDim2.new(1, 0, 0, 24),
				pos = UDim2.fromOffset(0, 42),
				bg = theme.color.inputBg,
				text = query and ("Search: " .. query) or "Search titles, content, source & tags...",
				textSize = theme.type.tiny,
				alignX = Enum.TextXAlignment.Left,
				radius = theme.metrics.radius.md,
				zIndex = 233,
				onClick = function()
					overlay.prompt({
						title = "Search Local AI Recipes",
						default = query or "",
						placeholder = "Search title, note, source or tag",
						onConfirm = function(value) openRecipeManager(value) end,
					})
				end,
			})
			searchBtn.BackgroundTransparency = 0
			local list = P.scroll(card, {
				name = "AiRecipesScroll",
				size = UDim2.new(1, 0, 1, -116),
				pos = UDim2.fromOffset(0, 72),
				bg = theme.color.editor,
				barThickness = 4,
				zIndex = 232,
			})
			P.pad(list, 4, 4, 4, 4)
			P.list(list, Enum.FillDirection.Vertical, 5)
			if #recipes == 0 then
				P.label(list, {
					size = UDim2.new(1, 0, 0, 38),
					text = query and "No matching saved recipe." or "No saved recipes yet. Add notes you want available across AI threads.",
					wrap = true,
					textSize = theme.type.tiny,
					color = theme.color.muted,
					zIndex = 233,
				})
			end
			for index, recipe in ipairs(recipes) do
				local row = P.frame(list, {
					name = "AiRecipe_" .. recipe.id,
					size = UDim2.new(1, 0, 0, 82),
					bg = theme.color.inputBg,
					radius = theme.metrics.radius.lg,
					order = index,
					zIndex = 233,
				})
				P.label(row, {
					size = UDim2.new(1, -8, 0, 18),
					pos = UDim2.fromOffset(4, 2),
					text = recipe.title,
					textSize = theme.type.tiny,
					bold = true,
					color = theme.color.tabActiveText,
					truncate = true,
					zIndex = 234,
				})
				P.label(row, {
					size = UDim2.new(1, -8, 0, 14),
					pos = UDim2.fromOffset(4, 20),
					text = "Source: " .. (recipe.source ~= "" and recipe.source or "user-authored") .. (#recipe.tags > 0 and (" · " .. table.concat(recipe.tags, ", ")) or ""),
					textSize = theme.type.micro,
					color = theme.color.muted,
					truncate = true,
					zIndex = 234,
				})
				local attachText = pendingRecipeContext and pendingRecipeContext.id == recipe.id and "Queued" or "Use next"
				P.button(row, {
					name = "AiRecipeUseBtn_" .. recipe.id,
					size = UDim2.fromOffset(78, 26),
					pos = UDim2.fromOffset(4, 48),
					bg = theme.color.accent,
					text = attachText,
					textSize = theme.type.micro,
					radius = theme.metrics.radius.md,
					zIndex = 235,
					onClick = function()
						pendingRecipeContext = {
							id = recipe.id,
						title = recipe.title,
						source = recipe.source,
							body = recipe.body,
						}
						updateRecipePlaceholder()
						overlay.closeModal()
						overlay.toast("Recipe will be attached to your next AI request: " .. recipe.title, "info", 3)
					end,
				})
				P.button(row, {
					name = "AiRecipeEditBtn_" .. recipe.id,
					size = UDim2.fromOffset(56, 26),
					pos = UDim2.fromOffset(86, 48),
					bg = theme.color.sideBar,
					text = "Edit",
					textSize = theme.type.micro,
					radius = theme.metrics.radius.md,
					zIndex = 235,
					onClick = function() editRecipe(recipe) end,
				})
				P.button(row, {
					name = "AiRecipeDeleteBtn_" .. recipe.id,
					size = UDim2.fromOffset(62, 26),
					pos = UDim2.fromOffset(146, 48),
					bg = theme.color.sideBar,
					text = "Delete",
					textSize = theme.type.micro,
					radius = theme.metrics.radius.md,
					zIndex = 235,
					onClick = function()
						overlay.confirm({
							title = "Delete saved recipe?",
							message = recipe.title,
							primaryText = "Delete",
							onPrimary = function()
								local ok, err = aiRecipes.delete(recipe.id)
								if not ok then overlay.toast(tostring(err), "warn", 3) end
								openRecipeManager(query)
							end,
						})
					end,
				})
			end
			local actions = P.frame(card, {
				size = UDim2.new(1, 0, 0, 30),
				pos = UDim2.new(0, 0, 1, -30),
				zIndex = 234,
			})
			P.button(actions, {
				name = "AiRecipeAddBtn",
				size = UDim2.fromOffset(84, 28),
				bg = theme.color.accent,
				text = "+ Recipe",
				textSize = theme.type.tiny,
				radius = theme.metrics.radius.md,
				zIndex = 235,
				onClick = function() editRecipe(nil) end,
			})
			if pendingRecipeContext then
				P.button(actions, {
					name = "AiRecipeClearQueuedBtn",
					size = UDim2.fromOffset(94, 28),
					pos = UDim2.fromOffset(88, 0),
					bg = theme.color.sideBar,
					text = "Clear queued",
					textSize = theme.type.micro,
					radius = theme.metrics.radius.md,
					zIndex = 235,
					onClick = function()
						pendingRecipeContext = nil
						updateRecipePlaceholder()
						openRecipeManager(query)
					end,
				})
			end
			P.button(actions, {
				name = "AiRecipeCloseBtn",
				size = UDim2.fromOffset(54, 28),
				pos = UDim2.new(1, -54, 0, 0),
				bg = theme.color.sideBar,
				text = "Close",
				textSize = theme.type.tiny,
				radius = theme.metrics.radius.md,
				zIndex = 235,
				onClick = function() overlay.closeModal() end,
			})
		end

		local function openThreadMenu()
			local pos = threadBtn.AbsolutePosition
			local menuItems = {}
			for _, thread in ipairs(agentLoop.listThreads()) do
				local threadId = thread.id
				menuItems[#menuItems + 1] = {
					label = (thread.archived and "[archived] " or "") .. thread.title,
					shortcut = tostring(thread.messageCount),
					onClick = function()
						local ok, err = agentLoop.switchThread(threadId)
						if not ok then overlay.toast(tostring(err), "warn", 2) end
						refreshThreadLabel()
					end,
				}
			end
			menuItems[#menuItems + 1] = { separator = true }
			menuItems[#menuItems + 1] = {
				label = "Manage thread goals & context...",
				shortcut = tostring((agentLoop.currentThread() and agentLoop.currentThread().goalCount) or 0) .. " goals",
				onClick = openGoalManager,
			}
			menuItems[#menuItems + 1] = {
				label = "Saved recipes & notes...",
				onClick = function() openRecipeManager() end,
			}
			for _, queued in ipairs(agentLoop.queuedRequests()) do
				local queuedId = queued.id
				menuItems[#menuItems + 1] = { label = "Cancel queued: " .. queued.prompt:sub(1, 48), onClick = function() agentLoop.cancelQueued(queuedId); overlay.toast("Queued AI request cancelled", "info", 2) end }
			end
			if agentLoop.hasCheckpoint() then
				menuItems[#menuItems + 1] = {
					label = "Resume saved AI checkpoint...",
					onClick = function()
						task.spawn(function()
							local reply, err = agentLoop.resumeCheckpoint()
							if not reply and err then overlay.toast(tostring(err), "warn", 3) end
						end)
					end,
				}
				menuItems[#menuItems + 1] = {
					label = "Discard saved AI checkpoint",
					onClick = function()
						local ok, err = agentLoop.clearCheckpoint()
						if not ok then overlay.toast(tostring(err), "warn", 2) end
					end,
				}
			end
			menuItems[#menuItems + 1] = {
				label = "Search saved chats...",
				onClick = function()
					overlay.prompt({
						title = "Search AI Chats",
						placeholder = "Search titles and conversation text",
						onConfirm = function(query)
							local anchor = threadBtn.AbsolutePosition
							showThreadResults(agentLoop.searchThreads(query), anchor.X, anchor.Y + 30)
						end,
					})
				end,
			}
			menuItems[#menuItems + 1] = {
				label = "Rename current chat...",
				onClick = function()
					local current = agentLoop.currentThread()
					overlay.prompt({
						title = "Rename AI Chat",
						default = current and current.title or "",
						placeholder = "Chat title",
						onConfirm = function(title)
							local ok, err = agentLoop.renameThread(current and current.id, title)
						if not ok then overlay.toast(tostring(err), "warn", 2) end
						refreshThreadLabel()
					end,
					})
				end,
			}
			menuItems[#menuItems + 1] = {
				label = "Archive / restore current chat",
				onClick = function()
					local current = agentLoop.currentThread()
					local ok, err = agentLoop.archiveThread(current and current.id, current and current.archived ~= true)
					if not ok then overlay.toast(tostring(err), "warn", 2) end
					refreshThreadLabel()
				end,
			}
			menuItems[#menuItems + 1] = {
				label = "Export current chat as JSON",
				onClick = function()
					local current = agentLoop.currentThread()
					local path, err = agentLoop.exportThread(current and current.id)
					if path then overlay.toast("Exported chat to " .. path, "good", 3)
					else overlay.toast(tostring(err), "warn", 2) end
				end,
			}
			menuItems[#menuItems + 1] = {
				label = "Delete current chat...",
				onClick = function()
					local current = agentLoop.currentThread()
					overlay.confirm({
						title = "Delete this AI chat?",
						message = "This removes the saved conversation from local VS-RBLX storage.",
						primaryText = "Delete Chat",
						onPrimary = function()
							local ok, err = agentLoop.deleteThread(current and current.id)
						if not ok then overlay.toast(tostring(err), "warn", 2) end
						refreshThreadLabel()
					end,
					})
				end,
			}
			local pos = threadBtn.AbsolutePosition
			overlay.dropdown(pos.X, pos.Y + 30, menuItems, 250)
		end

		threadBtn.Activated:Connect(openThreadMenu)
		refreshThreadLabel()

		local keyBtn = P.button(hdrBtns, {
			name = "AiApiKeyBtn",
			size = UDim2.fromOffset(34, 22),
			bg = theme.color.inputBg,
			hoverBg = theme.color.listHover,
			text = "",
			radius = theme.metrics.radius.xs,
			order = 1,
			zIndex = 23,
		})
		keyBtn.BackgroundTransparency = 0
		local keyGlyph = P.frame(keyBtn, {
			name = "KeyGlyph",
			size = UDim2.fromOffset(14, 14),
			pos = UDim2.fromOffset(10, 4),
			zIndex = 24,
		})
		icons.codicon(keyGlyph, "key", 14, theme.color.iconForeground, 24)

		local newChatBtn = P.button(hdrBtns, {
			name = "AiNewChatBtn",
			size = UDim2.fromOffset(24, 22),
			hoverBg = theme.color.listHover,
			text = "",
			radius = theme.metrics.radius.xs,
			order = 2,
			zIndex = 23,
			onClick = function()
				local thread, err = agentLoop.createThread()
				if not thread then overlay.toast(tostring(err), "warn", 2) end
				refreshThreadLabel()
			end,
		})
		local newChatGlyph = P.frame(newChatBtn, {
			name = "NewChatGlyph",
			size = UDim2.fromOffset(14, 14),
			pos = UDim2.fromOffset(5, 4),
			zIndex = 24,
		})
		icons.codicon(newChatGlyph, "add", 14, theme.color.iconForeground, 24)

		local aiCloseBtn = P.button(hdrBtns, {
			name = "AiCloseSidebarBtn",
			size = UDim2.fromOffset(24, 22),
			hoverBg = theme.color.listHover,
			text = "",
			radius = theme.metrics.radius.xs,
			order = 3,
			zIndex = 23,
			onClick = function()
				if callbacks.onClose then callbacks.onClose() end
			end,
		})
		local aiCloseGlyph = P.frame(aiCloseBtn, {
			name = "CloseGlyph",
			size = UDim2.fromOffset(14, 14),
			pos = UDim2.fromOffset(5, 4),
			zIndex = 24,
		})
		icons.codicon(aiCloseGlyph, "close", 14, theme.color.iconForeground, 24)

		-- Provider & Model Selector Bar
		local providerBar = P.frame(root, {
			size = UDim2.new(1, -12, 0, 24),
			pos = UDim2.fromOffset(6, 33),
			zIndex = 21,
		})
		local providerBtn = P.button(providerBar, {
			name = "AiProviderBtn",
			size = UDim2.new(1, 0, 1, 0),
			bg = theme.color.inputBg,
			hoverBg = theme.color.hover,
			alignX = Enum.TextXAlignment.Left,
			mono = true,
			textSize = theme.type.tiny,
			color = theme.color.sideBarText,
			text = "",
			radius = theme.metrics.radius.lg,
			border = theme.color.inputBorder,
			zIndex = 22,
		})
		providerBtn.BackgroundTransparency = 0

		local providerLabel = P.label(providerBtn, {
			name = "ProviderLabel",
			size = UDim2.new(1, -34, 1, 0),
			pos = UDim2.fromOffset(8, 0),
			text = "",
			mono = true,
			textSize = theme.type.tiny,
			color = theme.color.sideBarText,
			alignX = Enum.TextXAlignment.Left,
			truncate = true,
			zIndex = 23,
		})
		local providerChevron = P.frame(providerBtn, {
			name = "ProviderChevron",
			size = UDim2.fromOffset(14, 14),
			pos = UDim2.new(1, -20, 0.5, -7),
			zIndex = 23,
		})
		icons.codicon(providerChevron, "chevronDown", 14, theme.color.iconMuted, 23)

		local function refreshProviderLabel()
			local p = providers.getProvider()
			providerLabel.Text = string.format("%s · %s", p.name, providers.activeModel())
		end

		providerBtn.MouseButton1Click:Connect(function()
			local items = {}
			for _, p in ipairs(providers.CATALOG) do
				for _, modName in ipairs(p.models) do
					local pid, mName, pLabel = p.id, modName, p.name
					local badge = p.freeBadge or (p.requiresKey and "API Key" or "Free")
					items[#items + 1] = {
						label = pLabel .. " — " .. mName,
						shortcut = badge,
						onClick = function()
							providers.setProvider(pid, mName)
							refreshProviderLabel()
						end,
					}
				end
			end
			items[#items + 1] = { separator = true }
			items[#items + 1] = {
				label = "Sync Live Kilo Code `:free` Models",
				shortcut = "No Key",
				onClick = function()
					local list, countOrErr = providers.refreshKiloFreeModels()
					if list then
						providers.setProvider("kilo", list[1])
						refreshProviderLabel()
						overlay.toast(string.format("Synced %d free Kilo Code models!", tonumber(countOrErr) or #list), "good", 2.5)
					else
						overlay.toast("Kilo model sync failed: " .. tostring(countOrErr), "bad", 3)
					end
				end,
			}
			items[#items + 1] = {
				label = "Discover OpenRouter models (public catalog)",
				shortcut = "No Key",
				onClick = function()
					local list, countOrErr = providers.refreshOpenRouterModels()
					if list then providers.setProvider("openrouter", list[1]); refreshProviderLabel(); overlay.toast("Discovered " .. tostring(countOrErr) .. " OpenRouter models", "good", 2.5)
					else overlay.toast(tostring(countOrErr), "warn", 3) end
				end,
			}
			items[#items + 1] = {
				label = "Configure API Key / Custom Endpoint...",
				onClick = function() openApiKeyModal(refreshProviderLabel) end,
			}
			local pos = providerBtn.AbsolutePosition
			overlay.dropdown(pos.X, pos.Y + 26, items, 290)
		end)
		keyBtn.MouseButton1Click:Connect(function()
			openApiKeyModal(refreshProviderLabel)
		end)

		-- Context Chips Strip (`#file`, `#problems`, `#remotes`, `Ctrl+I Inline`)
		local ctxRow = P.frame(root, {
			name = "AiContextStrip",
			size = UDim2.new(1, -12, 0, 22),
			pos = UDim2.fromOffset(6, 60),
			zIndex = 21,
		})
		P.list(ctxRow, Enum.FillDirection.Horizontal, 4, Enum.HorizontalAlignment.Left, Enum.VerticalAlignment.Center)

		local function makeCtxChip(name, label, initOn, onToggle)
			local btn = P.button(ctxRow, {
				name = name,
				size = UDim2.fromOffset(#label * 6 + 12, 20),
				bg = initOn and theme.color.accent or theme.color.inputBg,
				hoverBg = theme.color.hover,
				color = initOn and Color3.fromRGB(255, 255, 255) or theme.color.muted,
				bold = true,
				text = label,
				textSize = theme.type.tiny,
				radius = theme.metrics.radius.pill,
				zIndex = 22,
			})
			btn.BackgroundTransparency = 0
			btn.MouseButton1Click:Connect(function()
				local nextState = onToggle()
				btn.BackgroundColor3 = nextState and theme.color.accent or theme.color.inputBg
				btn.TextColor3 = nextState and Color3.fromRGB(255, 255, 255) or theme.color.muted
			end)
			return btn
		end

		makeCtxChip("AiCtxFileBtn", "#file", attachFile, function()
			attachFile = not attachFile
			return attachFile
		end)
		makeCtxChip("AiCtxProblemsBtn", "#problems", attachProblems, function()
			attachProblems = not attachProblems
			return attachProblems
		end)
		makeCtxChip("AiCtxRemotesBtn", "#remotes", attachRemotes, function()
			attachRemotes = not attachRemotes
			return attachRemotes
		end)
		local inlineOpenBtn = P.button(ctxRow, {
			name = "AiTriggerInlineBtn",
			size = UDim2.fromOffset(66, 20),
			bg = theme.color.inputBg,
			hoverBg = theme.color.hover,
			color = theme.color.tabActiveText,
			bold = true,
			text = "Ctrl+I",
			textSize = theme.type.tiny,
			radius = theme.metrics.radius.pill,
			zIndex = 22,
			onClick = function()
				commands.run("ai.inlineEdit")
			end,
		})
		inlineOpenBtn.BackgroundTransparency = 0

		-- Chat Transcript Scroll
		local transcript = P.scroll(root, {
			name = "AiTranscriptScroll",
			size = UDim2.new(1, -10, 1, -184),
			pos = UDim2.fromOffset(5, 86),
			zIndex = 21,
		})
		P.pad(transcript, 4, 4, 8, 4)
		P.list(transcript, Enum.FillDirection.Vertical, 6)

		-- Bottom Composer + Permission Chip + Project UAI Credit Footer
		local footer = P.frame(root, {
			name = "AiComposerFooter",
			size = UDim2.new(1, -10, 0, 94),
			pos = UDim2.new(0, 5, 1, -96),
			bg = theme.color.sideBar,
			zIndex = 22,
		})

		local inputWrap
		inputWrap, promptBox = P.input(footer, {
			name = "AiPromptInput",
			size = UDim2.new(1, 0, 0, 44),
			pos = UDim2.fromOffset(0, 0),
			multiLine = true,
			placeholder = "Ask AI to write, refactor, or inspect Roblox... (Ctrl+I for inline edit)",
			zIndex = 23,
		})
		inputWrap.Size = UDim2.new(1, 0, 0, 44)

		local permLabels = {
			ask_first = "Ask First",
			auto = "Auto Edit",
			read_only = "Read Only",
		}
		local permChip = P.button(footer, {
			name = "AiPermissionChip",
			size = UDim2.fromOffset(92, 22),
			pos = UDim2.fromOffset(0, 48),
			bg = theme.color.inputBg,
			hoverBg = theme.color.hover,
			bold = true,
			textSize = theme.type.tiny,
			color = theme.color.tabActiveText,
			text = permLabels[agentLoop.permissionMode()] or "Ask First",
			radius = theme.metrics.radius.lg,
			zIndex = 23,
			onClick = function()
				local m = agentLoop.cyclePermissionMode()
				overlay.toast("AI Permission Mode -> " .. (permLabels[m] or m), "info", 1.8)
			end,
		})
		permChip.BackgroundTransparency = 0

		local queueBtn = P.button(footer, {
			name = "AiQueuePromptBtn",
			size = UDim2.fromOffset(50, 22),
			pos = UDim2.new(1, -126, 0, 48),
			bg = theme.color.inputBg,
			hoverBg = theme.color.hover,
			text = "Queue",
			textSize = theme.type.micro,
			radius = theme.metrics.radius.lg,
			zIndex = 23,
		})
		local sendBtn = P.button(footer, {
			name = "AiSendBtn",
			size = UDim2.fromOffset(72, 22),
			pos = UDim2.new(1, -72, 0, 48),
			bg = theme.color.accent,
			hoverBg = theme.color.accentHover,
			color = Color3.fromRGB(255, 255, 255),
			bold = true,
			text = "Send",
			textSize = theme.type.caption,
			radius = theme.metrics.radius.lg,
			zIndex = 23,
		})
		sendBtn.BackgroundTransparency = 0

		-- Official Project UAI adapter: user-started, compatibility-checked, and updater-owned by UAI.
		P.button(footer, {
			name = "OpenProjectUaiBtn",
			size = UDim2.fromOffset(82, 18),
			pos = UDim2.fromOffset(0, 74),
			bg = theme.color.inputBg,
			hoverBg = theme.color.hover,
			color = theme.color.accent,
			bold = true,
			text = "Project UAI",
			textSize = theme.type.micro,
			radius = theme.metrics.radius.lg,
			zIndex = 24,
			onClick = function()
				local state = uaiAdapter.inspect()
				local function startUai()
					task.spawn(function()
						local ok, message, latest = uaiAdapter.open()
						if ok then overlay.toast(message, "good", 4)
						else overlay.toast(tostring(message) .. (latest and latest.version and (" · detected " .. latest.version) or ""), "warn", 5) end
					end)
				end
				if state.status == "not_running" then
					overlay.confirm({
						title = "Open official Project UAI?",
						message = "VS-RBLX will fetch UAI's current published loader only after you approve. UAI owns its updater; VS-RBLX will not pin, replace, or manage it. Both run in the same executor trust boundary and UAI may have executor-wide access. Complete UAI's own provider/vault/permission setup before using it.",
						primaryText = "Load & Open UAI",
						onPrimary = startUai,
					})
				elseif state.status == "compatible" then
					startUai()
				else
					overlay.toast(tostring(state.reason or "Project UAI integration is unavailable."), "warn", 5)
				end
			end,
		})

		-- Explicit open-source engineering attribution
		P.label(footer, {
			name = "AiAttributionLabel",
			size = UDim2.new(1, -88, 0, 18),
			pos = UDim2.fromOffset(88, 74),
			textSize = theme.type.micro,
			color = theme.color.muted,
			truncate = true,
			text = "Project UAI · MIT © CarlDV",
			zIndex = 23,
		})

		local function applyCodeToActiveEditor(code)
			local doc = codeStore.active("primary")
			if not doc then
				doc = codeStore.newUntitled(code, "luau")
			else
				codeStore.updateContent(doc.id, code)
			end
			overlay.toast("Applied AI code to " .. tostring(doc.title), "good", 2.2)
		end

		local function previewCodeDiff(code)
			local doc = codeStore.active("primary")
			if not doc then doc = codeStore.newUntitled("", "luau") end
			local name = doc.path or doc.title or "AI_Proposal.luau"
			local working = tostring(doc.content or "")
			local proposal = tostring(code or "")
			local card = overlay.openModal("AiHunkPreviewModal", 500, 440)
			P.pad(card, 10, 12, 10, 12)
			P.label(card, { name = "AiHunkPreviewTitle", size = UDim2.new(1, -28, 0, 20), text = "REVIEW AI PROPOSAL HUNKS · " .. tostring(name), bold = true, textSize = theme.type.tiny, color = theme.color.tabActiveText, truncate = true, zIndex = 232 })
			local aiCardClose = P.button(card, { size = UDim2.fromOffset(24, 22), pos = UDim2.new(1, -24, 0, 0), text = "", zIndex = 232, onClick = function() overlay.closeModal() end })
		icons.codicon(aiCardClose, "close", 14, theme.color.sideBarText, 233)
			P.label(card, { size = UDim2.new(1, 0, 0, 20), pos = UDim2.fromOffset(0, 22), text = "Apply each change independently; file edits require this explicit action.", textSize = theme.type.micro, color = theme.color.muted, truncate = true, zIndex = 232 })
			local list = P.scroll(card, { name = "AiHunkPreviewList", size = UDim2.new(1, 0, 1, -104), pos = UDim2.fromOffset(0, 46), bg = theme.color.editor, barThickness = 4, zIndex = 232 })
			P.pad(list, 4, 4, 4, 4)
			P.list(list, Enum.FillDirection.Vertical, 5)
			local renderHunks
			renderHunks = function()
				list:ClearAllChildren(); P.pad(list, 4, 4, 4, 4); P.list(list, Enum.FillDirection.Vertical, 5)
				local hunks = codeDiff.hunks(working, proposal)
				if #hunks == 0 then
					P.label(list, { name = "AiHunksComplete", size = UDim2.new(1, 0, 0, 36), text = "All proposal hunks are already applied.", textSize = theme.type.tiny, color = theme.color.good, zIndex = 233 })
					return
				end
				for index, hunk in ipairs(hunks) do
					local row = P.frame(list, { name = "AiProposalHunk_" .. index, size = UDim2.new(1, 0, 0, 72), bg = theme.color.inputBg, radius = theme.metrics.radius.lg, order = index, zIndex = 233 })
					local beforeText = #hunk.oldLines > 0 and ("- " .. table.concat(hunk.oldLines, "\n- ")) or "(insertion)"
					local afterText = #hunk.newLines > 0 and ("+ " .. table.concat(hunk.newLines, "\n+ ")) or "(deletion)"
					P.label(row, { size = UDim2.new(1, -82, 0, 30), pos = UDim2.fromOffset(5, 2), text = beforeText .. "\n" .. afterText, textSize = theme.type.micro, color = theme.color.sideBarText, wrap = true, truncate = true, zIndex = 234 })
					P.button(row, { name = "AiApplyHunkBtn_" .. index, size = UDim2.fromOffset(72, 26), pos = UDim2.new(1, -76, 0.5, -13), bg = theme.color.accent, text = "Apply hunk", textSize = theme.type.micro, radius = theme.metrics.radius.md, zIndex = 235, onClick = function()
						local live = codeStore.byId[doc.id]
						if not live or live.content ~= working then overlay.toast("Target changed since preview; reopen the diff before applying.", "warn", 3); return end
						local currentHunks = codeDiff.hunks(working, proposal)
						local updated, err = codeDiff.applyHunk(working, currentHunks[index])
						if not updated then overlay.toast(tostring(err), "warn", 3); return end
						working = updated
						codeStore.updateContent(doc.id, updated)
						renderHunks()
						overlay.toast("Applied proposal hunk " .. tostring(index), "good", 2)
					end })
				end
			end
			renderHunks()
			local actions = P.frame(card, { size = UDim2.new(1, 0, 0, 28), pos = UDim2.new(0, 0, 1, -28), zIndex = 234 })
			P.button(actions, { name = "AiApplyAllHunksBtn", size = UDim2.fromOffset(90, 26), bg = theme.color.accent, text = "Apply all", textSize = theme.type.micro, radius = theme.metrics.radius.md, zIndex = 235, onClick = function()
				local live = codeStore.byId[doc.id]
				if not live or live.content ~= working then overlay.toast("Target changed since preview; reopen the diff before applying.", "warn", 3); return end
				codeStore.updateContent(doc.id, proposal); working = proposal; renderHunks(); overlay.toast("Applied complete AI proposal", "good", 2)
			end })
			P.button(actions, { name = "AiOpenFullDiffBtn", size = UDim2.fromOffset(94, 26), pos = UDim2.fromOffset(96, 0), bg = theme.color.sideBar, text = "Full diff tab", textSize = theme.type.micro, radius = theme.metrics.radius.md, zIndex = 235, onClick = function() codeStore.openDiff(name, working, proposal) end })
			P.button(actions, { name = "AiHunkPreviewCloseBtn", size = UDim2.fromOffset(54, 26), pos = UDim2.new(1, -54, 0, 0), bg = theme.color.sideBar, text = "Close", textSize = theme.type.micro, radius = theme.metrics.radius.md, zIndex = 235, onClick = function() overlay.closeModal() end })
		end

		local function renderMessages()
			transcript:ClearAllChildren()
			P.pad(transcript, 4, 4, 8, 4)
			P.list(transcript, Enum.FillDirection.Vertical, 6)

			refreshThreadLabel()
			permChip.Text = permLabels[agentLoop.permissionMode()] or "Ask First"
			sendBtn.Text = agentLoop.busy and "Stop" or "Send"
			sendBtn.BackgroundColor3 = agentLoop.busy and theme.color.bad or theme.color.accent

			if #agentLoop.messages == 0 and not agentLoop.pendingApproval then
				local welcome = P.frame(transcript, {
					name = "AiWelcomeCard",
					size = UDim2.new(1, 0, 0, 146),
					bg = theme.color.inputBg,
					radius = theme.metrics.radius.xl,
					border = theme.color.border,
					order = 1,
					zIndex = 22,
				})
				P.pad(welcome, 8, 10, 8, 10)
				P.label(welcome, {
					size = UDim2.new(1, 0, 0, 18),
					bold = true,
					textSize = theme.type.small,
					color = theme.color.tabActiveText,
					text = "VS-RBLX Integrated AI Editor",
					zIndex = 23,
				})
				P.label(welcome, {
					size = UDim2.new(1, 0, 0, 62),
					pos = UDim2.fromOffset(0, 20),
					wrap = true,
					alignY = Enum.TextYAlignment.Top,
					textSize = theme.type.caption,
					color = theme.color.muted,
					text = "- Press Ctrl+I inside any file for inline code edits & diff preview.\n- Works immediately in Smart Luau mode, or use the API key button to connect OpenAI, Claude, DeepSeek, or OpenRouter.\n- Inspired by Project UAI's MIT agent architecture.",
					zIndex = 23,
				})
				-- The quick actions stack instead of sharing a row so a long
				-- caption never runs past the panel edge.
				local quickRow = P.frame(welcome, {
					size = UDim2.new(1, 0, 0, 44),
					pos = UDim2.new(0, 0, 1, -44),
					zIndex = 23,
				})
				P.list(quickRow, Enum.FillDirection.Vertical, 4)
				for idx, qPrompt in ipairs({ "Wrap active code in pcall", "Generate RemoteEvent snippet" }) do
					local qp = qPrompt
					local qb = P.button(quickRow, {
						size = UDim2.new(1, 0, 0, 20),
						bg = theme.color.editor,
						hoverBg = theme.color.hover,
						alignX = Enum.TextXAlignment.Left,
						text = "",
						textSize = theme.type.tiny,
						color = theme.color.accent,
						radius = theme.metrics.radius.lg,
						order = idx,
						zIndex = 24,
						onClick = function()
							task.spawn(function()
								agentLoop.send(qp, {
									attachActiveFile = attachFile,
									attachProblems = attachProblems,
									attachRemotes = attachRemotes,
								})
							end)
						end,
					})
					qb.BackgroundTransparency = 0
					qb.TextTruncate = Enum.TextTruncate.AtEnd
					local qPad = P.frame(qb, {
						size = UDim2.new(1, 0, 1, 0),
						pos = UDim2.fromOffset(8, 0),
						zIndex = 25,
					})
					qPad.BackgroundTransparency = 1
					P.label(qPad, {
						size = UDim2.new(1, -12, 1, 0),
						text = qp,
						textSize = theme.type.tiny,
						color = theme.color.accent,
						alignX = Enum.TextXAlignment.Left,
						truncate = true,
						zIndex = 25,
					})
				end
				return
			end

			for idx, msg in ipairs(agentLoop.messages) do
				if msg.role == "tool" then
					local pill = P.label(transcript, {
						name = "AiToolEvent_" .. tostring(idx),
						size = UDim2.new(1, 0, 0, 18),
						mono = true,
						textSize = theme.type.tiny,
						color = msg.ok and theme.color.good or theme.color.warn,
						text = "  " .. tostring(msg.text),
						truncate = true,
						order = idx,
						zIndex = 22,
					})
					pill.BackgroundTransparency = 1
				else
					local isUser = (msg.role == "user")
					local isErr = (msg.role == "error")
					local textLines = 1
					for _ in tostring(msg.text or ""):gmatch("\n") do textLines = textLines + 1 end
					local estH = math.min(240, math.max(38, textLines * 15 + math.floor(#tostring(msg.text or "") / 36) * 14 + 26))
					local hasCode = type(msg.codeBlock) == "string" and msg.codeBlock ~= ""
					local totalH = estH + (hasCode and 28 or 0)

					local card = P.frame(transcript, {
						name = "AiMsgCard_" .. tostring(idx),
						size = UDim2.new(1, 0, 0, totalH),
						bg = isUser and theme.color.editor or theme.color.inputBg,
						radius = theme.metrics.radius.xl,
						border = isErr and theme.color.bad or (isUser and theme.color.accent or theme.color.border),
						order = idx,
						zIndex = 22,
					})
					P.pad(card, 6, 8, 6, 8)

					P.label(card, {
						size = UDim2.new(1, 0, 0, 14),
						bold = true,
						textSize = theme.type.tiny,
						color = isUser and theme.color.accent or (isErr and theme.color.bad or theme.color.good),
						text = isUser and "YOU" or (isErr and "AI ERROR" or "VS-RBLX AI"),
						zIndex = 23,
					})

					P.label(card, {
						size = UDim2.new(1, 0, 0, estH - 22),
						pos = UDim2.fromOffset(0, 16),
						wrap = true,
						alignY = Enum.TextYAlignment.Top,
						mono = hasCode,
						textSize = theme.type.caption,
						color = theme.color.tabActiveText,
						text = tostring(msg.text or ""),
						zIndex = 23,
					})

					if hasCode then
						local codeStr = msg.codeBlock
						local actRow = P.frame(card, {
							size = UDim2.new(1, 0, 0, 22),
							pos = UDim2.new(0, 0, 1, -22),
							zIndex = 23,
						})
						P.list(actRow, Enum.FillDirection.Horizontal, 4)

						local applyBtn = P.button(actRow, {
							name = "AiApplyCodeBtn_" .. tostring(idx),
							size = UDim2.fromOffset(68, 20),
							bg = theme.color.accent,
							hoverBg = theme.color.accentHover,
							color = Color3.fromRGB(255, 255, 255),
							bold = true,
							text = "Apply",
							textSize = theme.type.tiny,
							radius = theme.metrics.radius.md,
							order = 1,
							zIndex = 24,
							onClick = function() applyCodeToActiveEditor(codeStr) end,
						})
						applyBtn.BackgroundTransparency = 0

						local diffBtn = P.iconTextButton(actRow, {
							name = "AiDiffCodeBtn_" .. tostring(idx),
							size = UDim2.fromOffset(66, 20),
							bg = theme.color.editor,
							hoverBg = theme.color.hover,
							icon = "diff",
							iconSize = 12,
							iconInset = 5,
							color = theme.color.sideBarText,
							text = "Diff",
							textSize = theme.type.tiny,
							radius = theme.metrics.radius.md,
							order = 2,
							zIndex = 24,
							onClick = function() previewCodeDiff(codeStr) end,
						})
						diffBtn.BackgroundTransparency = 0

						local copyBtn = P.button(actRow, {
							size = UDim2.fromOffset(58, 20),
							bg = theme.color.editor,
							hoverBg = theme.color.hover,
							text = "Copy",
							textSize = theme.type.tiny,
							color = theme.color.sideBarText,
							radius = theme.metrics.radius.md,
							order = 3,
							zIndex = 24,
							onClick = function()
								clipboard.copy(codeStr)
								overlay.toast("Copied AI code block to clipboard", "good", 1.8)
							end,
						})
						copyBtn.BackgroundTransparency = 0
					end
				end
			end

			-- Interactive Ask-First Permission Approval Card
			if agentLoop.pendingApproval then
				local pa = agentLoop.pendingApproval
				local appCard = P.frame(transcript, {
					name = "AiApprovalCard",
					size = UDim2.new(1, 0, 0, 74),
					bg = theme.color.editor,
					radius = theme.metrics.radius.xl,
					border = theme.color.warn,
					order = 999,
					zIndex = 23,
				})
				P.pad(appCard, 6, 8, 6, 8)
				P.label(appCard, {
					size = UDim2.new(1, 0, 0, 34),
					wrap = true,
					textSize = theme.type.caption,
					color = theme.color.warn,
					text = "Permission Requested: " .. tostring(pa.summary),
					zIndex = 24,
				})
				local bRow = P.frame(appCard, {
					size = UDim2.new(1, 0, 0, 22),
					pos = UDim2.new(0, 0, 1, -22),
					zIndex = 24,
				})
				P.list(bRow, Enum.FillDirection.Horizontal, 6, Enum.HorizontalAlignment.Right)
				local denyB = P.button(bRow, {
					name = "AiDenyToolBtn",
					size = UDim2.fromOffset(64, 20),
					bg = theme.color.inputBg,
					hoverBg = theme.color.bad,
					text = "Deny",
					textSize = theme.type.tiny,
					radius = theme.metrics.radius.md,
					order = 1,
					zIndex = 25,
					onClick = function()
						if pa.resolve then pa.resolve(false) end
					end,
				})
				denyB.BackgroundTransparency = 0
				local allowB = P.button(bRow, {
					name = "AiApproveToolBtn",
					size = UDim2.fromOffset(72, 20),
					bg = theme.color.good,
					color = Color3.fromRGB(16, 24, 20),
					bold = true,
					text = "Allow",
					textSize = theme.type.tiny,
					radius = theme.metrics.radius.md,
					order = 2,
					zIndex = 25,
					onClick = function()
						if pa.resolve then pa.resolve(true) end
					end,
				})
				allowB.BackgroundTransparency = 0
			end
		end

		local function requestOptions()
			local attachedRecipe = pendingRecipeContext
			pendingRecipeContext = nil
			updateRecipePlaceholder()
			return { attachActiveFile = attachFile, attachProblems = attachProblems, attachRemotes = attachRemotes, recipeContext = attachedRecipe }
		end
		local function submitPrompt()
			if agentLoop.busy then agentLoop.cancel(); return end
			local txt = promptBox.Text
			if txt == nil or txt:match("^%s*$") then return end
			promptBox.Text = ""
			local opts = requestOptions()
			task.spawn(function() agentLoop.send(txt, opts) end)
		end
		queueBtn.MouseButton1Click:Connect(function()
			local txt = promptBox.Text
			if txt == nil or txt:match("^%s*$") then overlay.toast("Enter a prompt to queue", "warn", 2); return end
			local id, err = agentLoop.queuePrompt(txt, requestOptions())
			if not id then overlay.toast(tostring(err), "warn", 2) else promptBox.Text = ""; overlay.toast("Queued AI request " .. id, "good", 2) end
		end)
		sendBtn.MouseButton1Click:Connect(submitPrompt)
		agentLoop.changed:connect(function(reason)
			if reason == "thread" or reason == "user" then refreshThreadLabel() end
			renderMessages()
		end)
		theme.changed:connect(function()
			root.BackgroundColor3 = theme.color.sideBar
			leftBorder.BackgroundColor3 = theme.color.border
			header.BackgroundColor3 = theme.color.sideBarHeader
			footer.BackgroundColor3 = theme.color.sideBar
			refreshProviderLabel()
			renderMessages()
		end)

		refreshProviderLabel()
		renderMessages()

		return {
			root = root,
			promptBox = promptBox,
			refresh = renderMessages,
			openKeyModal = function() openApiKeyModal(refreshProviderLabel) end,
			setTransparency = function(bgTrans)
				root.BackgroundTransparency = bgTrans
				header.BackgroundTransparency = bgTrans
				footer.BackgroundTransparency = bgTrans
			end,
		}
	end

	return M
end
