-- Authentic Visual Studio Code Color Themes & Typography Tokens for VS-RBLX.
return function(env)
	local config = env.require("runtime/config")
	local signal = env.require("runtime/signal")
	local util = env.require("runtime/util")

	local M = {
		changed = signal.new("theme.changed"),
		activeId = "dark_plus",
	}

	local function hex(h)
		return Color3.fromHex(h)
	end

	local PALETTES = {
		dark_plus = {
			name = "Dark+ (Default Dark)",
			isLight = false,
			titleBar = hex("#3c3c3c"),
			titleBarText = hex("#cccccc"),
			activityBar = hex("#333333"),
			activityIcon = hex("#858585"),
			activityIconActive = hex("#ffffff"),
			activityIndicator = hex("#007acc"),
			sideBar = hex("#252526"),
			sideBarHeader = hex("#2d2d2d"),
			sideBarText = hex("#cccccc"),
			editor = hex("#1e1e1e"),
			editorText = hex("#d4d4d4"),
			editorGutter = hex("#1e1e1e"),
			lineNumber = hex("#858585"),
			lineNumberActive = hex("#c6c6c6"),
			activeLine = hex("#282828"),
			selection = hex("#264f78"),
			findMatch = hex("#515c6a"),
			tabBar = hex("#252526"),
			tabInactive = hex("#2d2d2d"),
			tabInactiveText = hex("#969696"),
			tabActive = hex("#1e1e1e"),
			tabActiveText = hex("#ffffff"),
			tabActiveTop = hex("#007acc"),
			breadcrumbBg = hex("#1e1e1e"),
			panelBg = hex("#1e1e1e"),
			panelHeader = hex("#252526"),
			statusBar = hex("#007acc"),
			statusBarRemote = hex("#16825d"),
			statusBarText = hex("#ffffff"),
			inputBg = hex("#3c3c3c"),
			inputBorder = hex("#474747"),
			inputFocus = hex("#007fd4"),
			dropdownBg = hex("#252526"),
			hover = hex("#2a2d2e"),
			listActive = hex("#04395e"),
			border = hex("#3b3b3b"),
			accent = hex("#007acc"),
			accentHover = hex("#1177bb"),
			muted = hex("#858585"),
			good = hex("#73c991"),
			warn = hex("#cca700"),
			bad = hex("#f14c4c"),
			diffAddBg = hex("#233a27"),
			diffRemoveBg = hex("#442326"),
			syntax = {
				keyword = "#569cd6",
				builtin = "#4ec9b0",
				type = "#4ec9b0",
				string = "#ce9178",
				number = "#b5cea8",
				comment = "#6a9955",
				call = "#dcdcaa",
				property = "#9cdcfe",
				tag = "#569cd6",
				decorator = "#c586c0",
			},
		},
		one_dark = {
			name = "One Dark Pro",
			isLight = false,
			titleBar = hex("#21252b"),
			titleBarText = hex("#abb2bf"),
			activityBar = hex("#282c34"),
			activityIcon = hex("#6b717d"),
			activityIconActive = hex("#d7dae0"),
			activityIndicator = hex("#528bff"),
			sideBar = hex("#21252b"),
			sideBarHeader = hex("#282c34"),
			sideBarText = hex("#abb2bf"),
			editor = hex("#282c34"),
			editorText = hex("#abb2bf"),
			editorGutter = hex("#282c34"),
			lineNumber = hex("#495162"),
			lineNumberActive = hex("#abb2bf"),
			activeLine = hex("#2c313c"),
			selection = hex("#3e4451"),
			findMatch = hex("#42557b"),
			tabBar = hex("#21252b"),
			tabInactive = hex("#21252b"),
			tabInactiveText = hex("#6b717d"),
			tabActive = hex("#282c34"),
			tabActiveText = hex("#d7dae0"),
			tabActiveTop = hex("#528bff"),
			breadcrumbBg = hex("#282c34"),
			panelBg = hex("#21252b"),
			panelHeader = hex("#282c34"),
			statusBar = hex("#21252b"),
			statusBarRemote = hex("#528bff"),
			statusBarText = hex("#9da5b4"),
			inputBg = hex("#1d1f23"),
			inputBorder = hex("#3a3f4b"),
			inputFocus = hex("#528bff"),
			dropdownBg = hex("#21252b"),
			hover = hex("#2c313a"),
			listActive = hex("#2c313a"),
			border = hex("#181a1f"),
			accent = hex("#528bff"),
			accentHover = hex("#6796ff"),
			muted = hex("#6b717d"),
			good = hex("#98c379"),
			warn = hex("#e5c07b"),
			bad = hex("#e06c75"),
			diffAddBg = hex("#24382b"),
			diffRemoveBg = hex("#3f262a"),
			syntax = {
				keyword = "#c678dd",
				builtin = "#56b6c2",
				type = "#e5c07b",
				string = "#98c379",
				number = "#d19a66",
				comment = "#5c6370",
				call = "#61afef",
				property = "#e06c75",
				tag = "#e06c75",
				decorator = "#e5c07b",
			},
		},
		github_dark = {
			name = "GitHub Dark Default",
			isLight = false,
			titleBar = hex("#010409"),
			titleBarText = hex("#e6edf3"),
			activityBar = hex("#0d1117"),
			activityIcon = hex("#7d8590"),
			activityIconActive = hex("#e6edf3"),
			activityIndicator = hex("#f78166"),
			sideBar = hex("#010409"),
			sideBarHeader = hex("#0d1117"),
			sideBarText = hex("#c9d1d9"),
			editor = hex("#0d1117"),
			editorText = hex("#e6edf3"),
			editorGutter = hex("#0d1117"),
			lineNumber = hex("#6e7681"),
			lineNumberActive = hex("#e6edf3"),
			activeLine = hex("#161b22"),
			selection = hex("#1f6feb"),
			findMatch = hex("#3b2e00"),
			tabBar = hex("#010409"),
			tabInactive = hex("#010409"),
			tabInactiveText = hex("#7d8590"),
			tabActive = hex("#0d1117"),
			tabActiveText = hex("#e6edf3"),
			tabActiveTop = hex("#f78166"),
			breadcrumbBg = hex("#0d1117"),
			panelBg = hex("#010409"),
			panelHeader = hex("#0d1117"),
			statusBar = hex("#010409"),
			statusBarRemote = hex("#238636"),
			statusBarText = hex("#c9d1d9"),
			inputBg = hex("#0d1117"),
			inputBorder = hex("#30363d"),
			inputFocus = hex("#1f6feb"),
			dropdownBg = hex("#161b22"),
			hover = hex("#161b22"),
			listActive = hex("#1f2937"),
			border = hex("#30363d"),
			accent = hex("#2f81f7"),
			accentHover = hex("#388bfd"),
			muted = hex("#7d8590"),
			good = hex("#3fb950"),
			warn = hex("#d29922"),
			bad = hex("#f85149"),
			diffAddBg = hex("#122d1f"),
			diffRemoveBg = hex("#35191d"),
			syntax = {
				keyword = "#ff7b72",
				builtin = "#79c0ff",
				type = "#ffa657",
				string = "#a5d6ff",
				number = "#79c0ff",
				comment = "#8b949e",
				call = "#d2a8ff",
				property = "#79c0ff",
				tag = "#7ee787",
				decorator = "#ffa657",
			},
		},
		monokai = {
			name = "Monokai Classic",
			isLight = false,
			titleBar = hex("#1e1f1c"),
			titleBarText = hex("#cccccc"),
			activityBar = hex("#272822"),
			activityIcon = hex("#75715e"),
			activityIconActive = hex("#f8f8f2"),
			activityIndicator = hex("#a6e22e"),
			sideBar = hex("#1e1f1c"),
			sideBarHeader = hex("#272822"),
			sideBarText = hex("#f8f8f2"),
			editor = hex("#272822"),
			editorText = hex("#f8f8f2"),
			editorGutter = hex("#272822"),
			lineNumber = hex("#90908a"),
			lineNumberActive = hex("#f8f8f2"),
			activeLine = hex("#3e3d32"),
			selection = hex("#49483e"),
			findMatch = hex("#665c33"),
			tabBar = hex("#1e1f1c"),
			tabInactive = hex("#1e1f1c"),
			tabInactiveText = hex("#88846f"),
			tabActive = hex("#272822"),
			tabActiveText = hex("#f8f8f2"),
			tabActiveTop = hex("#a6e22e"),
			breadcrumbBg = hex("#272822"),
			panelBg = hex("#1e1f1c"),
			panelHeader = hex("#272822"),
			statusBar = hex("#414339"),
			statusBarRemote = hex("#75715e"),
			statusBarText = hex("#f8f8f2"),
			inputBg = hex("#3e3d32"),
			inputBorder = hex("#555549"),
			inputFocus = hex("#a6e22e"),
			dropdownBg = hex("#1e1f1c"),
			hover = hex("#3e3d32"),
			listActive = hex("#49483e"),
			border = hex("#34352f"),
			accent = hex("#a6e22e"),
			accentHover = hex("#b6f23e"),
			muted = hex("#75715e"),
			good = hex("#a6e22e"),
			warn = hex("#e6db74"),
			bad = hex("#f92672"),
			diffAddBg = hex("#2b3b24"),
			diffRemoveBg = hex("#42232c"),
			syntax = {
				keyword = "#f92672",
				builtin = "#66d9ef",
				type = "#66d9ef",
				string = "#e6db74",
				number = "#ae81ff",
				comment = "#75715e",
				call = "#a6e22e",
				property = "#fd971f",
				tag = "#f92672",
				decorator = "#ae81ff",
			},
		},
		dracula = {
			name = "Dracula Official",
			isLight = false,
			titleBar = hex("#21222c"),
			titleBarText = hex("#f8f8f2"),
			activityBar = hex("#282a36"),
			activityIcon = hex("#6272a4"),
			activityIconActive = hex("#f8f8f2"),
			activityIndicator = hex("#ff79c6"),
			sideBar = hex("#21222c"),
			sideBarHeader = hex("#282a36"),
			sideBarText = hex("#f8f8f2"),
			editor = hex("#282a36"),
			editorText = hex("#f8f8f2"),
			editorGutter = hex("#282a36"),
			lineNumber = hex("#6272a4"),
			lineNumberActive = hex("#f8f8f2"),
			activeLine = hex("#343746"),
			selection = hex("#44475a"),
			findMatch = hex("#5a5278"),
			tabBar = hex("#191a21"),
			tabInactive = hex("#21222c"),
			tabInactiveText = hex("#6272a4"),
			tabActive = hex("#282a36"),
			tabActiveText = hex("#f8f8f2"),
			tabActiveTop = hex("#ff79c6"),
			breadcrumbBg = hex("#282a36"),
			panelBg = hex("#21222c"),
			panelHeader = hex("#282a36"),
			statusBar = hex("#191a21"),
			statusBarRemote = hex("#bd93f9"),
			statusBarText = hex("#f8f8f2"),
			inputBg = hex("#282a36"),
			inputBorder = hex("#44475a"),
			inputFocus = hex("#bd93f9"),
			dropdownBg = hex("#21222c"),
			hover = hex("#343746"),
			listActive = hex("#44475a"),
			border = hex("#44475a"),
			accent = hex("#bd93f9"),
			accentHover = hex("#cfa9ff"),
			muted = hex("#6272a4"),
			good = hex("#50fa7b"),
			warn = hex("#f1fa8c"),
			bad = hex("#ff5555"),
			diffAddBg = hex("#213d2e"),
			diffRemoveBg = hex("#46242b"),
			syntax = {
				keyword = "#ff79c6",
				builtin = "#8be9fd",
				type = "#8be9fd",
				string = "#f1fa8c",
				number = "#bd93f9",
				comment = "#6272a4",
				call = "#50fa7b",
				property = "#ffb86c",
				tag = "#ff79c6",
				decorator = "#50fa7b",
			},
		},
		catppuccin = {
			name = "Catppuccin Mocha",
			isLight = false,
			titleBar = hex("#11111b"),
			titleBarText = hex("#cdd6f4"),
			activityBar = hex("#181825"),
			activityIcon = hex("#6c7086"),
			activityIconActive = hex("#cba6f7"),
			activityIndicator = hex("#cba6f7"),
			sideBar = hex("#181825"),
			sideBarHeader = hex("#1e1e2e"),
			sideBarText = hex("#cdd6f4"),
			editor = hex("#1e1e2e"),
			editorText = hex("#cdd6f4"),
			editorGutter = hex("#1e1e2e"),
			lineNumber = hex("#6c7086"),
			lineNumberActive = hex("#cba6f7"),
			activeLine = hex("#2a2b3d"),
			selection = hex("#45475a"),
			findMatch = hex("#585b70"),
			tabBar = hex("#11111b"),
			tabInactive = hex("#181825"),
			tabInactiveText = hex("#6c7086"),
			tabActive = hex("#1e1e2e"),
			tabActiveText = hex("#cdd6f4"),
			tabActiveTop = hex("#cba6f7"),
			breadcrumbBg = hex("#1e1e2e"),
			panelBg = hex("#181825"),
			panelHeader = hex("#1e1e2e"),
			statusBar = hex("#11111b"),
			statusBarRemote = hex("#89b4fa"),
			statusBarText = hex("#cdd6f4"),
			inputBg = hex("#313244"),
			inputBorder = hex("#45475a"),
			inputFocus = hex("#89b4fa"),
			dropdownBg = hex("#181825"),
			hover = hex("#313244"),
			listActive = hex("#313244"),
			border = hex("#313244"),
			accent = hex("#89b4fa"),
			accentHover = hex("#b4befe"),
			muted = hex("#6c7086"),
			good = hex("#a6e3a1"),
			warn = hex("#f9e2af"),
			bad = hex("#f38ba8"),
			diffAddBg = hex("#24392e"),
			diffRemoveBg = hex("#3e2430"),
			syntax = {
				keyword = "#cba6f7",
				builtin = "#89dceb",
				type = "#f9e2af",
				string = "#a6e3a1",
				number = "#fab387",
				comment = "#6c7086",
				call = "#89b4fa",
				property = "#f5c2e7",
				tag = "#f38ba8",
				decorator = "#f9e2af",
			},
		},
		solarized_dark = {
			name = "Solarized Dark",
			isLight = false,
			titleBar = hex("#00212b"),
			titleBarText = hex("#93a1a1"),
			activityBar = hex("#002b36"),
			activityIcon = hex("#586e75"),
			activityIconActive = hex("#fdf6e3"),
			activityIndicator = hex("#268bd2"),
			sideBar = hex("#00212b"),
			sideBarHeader = hex("#073642"),
			sideBarText = hex("#93a1a1"),
			editor = hex("#002b36"),
			editorText = hex("#839496"),
			editorGutter = hex("#002b36"),
			lineNumber = hex("#586e75"),
			lineNumberActive = hex("#93a1a1"),
			activeLine = hex("#073642"),
			selection = hex("#073642"),
			findMatch = hex("#1c4c59"),
			tabBar = hex("#00212b"),
			tabInactive = hex("#00212b"),
			tabInactiveText = hex("#586e75"),
			tabActive = hex("#002b36"),
			tabActiveText = hex("#fdf6e3"),
			tabActiveTop = hex("#268bd2"),
			breadcrumbBg = hex("#002b36"),
			panelBg = hex("#00212b"),
			panelHeader = hex("#073642"),
			statusBar = hex("#00212b"),
			statusBarRemote = hex("#2aa198"),
			statusBarText = hex("#93a1a1"),
			inputBg = hex("#073642"),
			inputBorder = hex("#586e75"),
			inputFocus = hex("#268bd2"),
			dropdownBg = hex("#00212b"),
			hover = hex("#073642"),
			listActive = hex("#073642"),
			border = hex("#073642"),
			accent = hex("#268bd2"),
			accentHover = hex("#2aa198"),
			muted = hex("#586e75"),
			good = hex("#859900"),
			warn = hex("#b58900"),
			bad = hex("#dc322f"),
			diffAddBg = hex("#0d3d33"),
			diffRemoveBg = hex("#3d1f26"),
			syntax = {
				keyword = "#859900",
				builtin = "#268bd2",
				type = "#b58900",
				string = "#2aa198",
				number = "#d33682",
				comment = "#586e75",
				call = "#268bd2",
				property = "#93a1a1",
				tag = "#268bd2",
				decorator = "#cb4b16",
			},
		},
		light_plus = {
			name = "Light+ (Default Light)",
			isLight = true,
			titleBar = hex("#dddddd"),
			titleBarText = hex("#333333"),
			activityBar = hex("#2c2c2c"),
			activityIcon = hex("#858585"),
			activityIconActive = hex("#ffffff"),
			activityIndicator = hex("#007acc"),
			sideBar = hex("#f3f3f3"),
			sideBarHeader = hex("#eaeaea"),
			sideBarText = hex("#383838"),
			editor = hex("#ffffff"),
			editorText = hex("#1f1f1f"),
			editorGutter = hex("#ffffff"),
			lineNumber = hex("#237893"),
			lineNumberActive = hex("#0b216f"),
			activeLine = hex("#f5f5f5"),
			selection = hex("#add6ff"),
			findMatch = hex("#f8dfa5"),
			tabBar = hex("#f3f3f3"),
			tabInactive = hex("#ececec"),
			tabInactiveText = hex("#616161"),
			tabActive = hex("#ffffff"),
			tabActiveText = hex("#1f1f1f"),
			tabActiveTop = hex("#007acc"),
			breadcrumbBg = hex("#ffffff"),
			panelBg = hex("#f8f8f8"),
			panelHeader = hex("#ececec"),
			statusBar = hex("#007acc"),
			statusBarRemote = hex("#16825d"),
			statusBarText = hex("#ffffff"),
			inputBg = hex("#ffffff"),
			inputBorder = hex("#cecece"),
			inputFocus = hex("#007acc"),
			dropdownBg = hex("#f3f3f3"),
			hover = hex("#e8e8e8"),
			listActive = hex("#d6ebff"),
			border = hex("#e0e0e0"),
			accent = hex("#007acc"),
			accentHover = hex("#005a9e"),
			muted = hex("#6e6e6e"),
			good = hex("#1a7f37"),
			warn = hex("#9a6700"),
			bad = hex("#cf222e"),
			diffAddBg = hex("#dafbe1"),
			diffRemoveBg = hex("#ffebe9"),
			syntax = {
				keyword = "#0000ff",
				builtin = "#267f99",
				type = "#267f99",
				string = "#a31515",
				number = "#098658",
				comment = "#008000",
				call = "#795e26",
				property = "#001080",
				tag = "#800000",
				decorator = "#af00db",
			},
		},
	}

	M.palettes = PALETTES
	M.color = {}
	M.syntax = {}

	local function resolveFont(candidates, fallback)
		for _, name in ipairs(candidates) do
			local ok, f = pcall(function() return Enum.Font[name] end)
			if ok and f then return f end
		end
		return fallback
	end

	-- Font stack: prefer Roblox's neutral grotesque faces and only fall back to the
	-- rounded Gotham family last.  Gotham's geometric, friendly letterforms are what
	-- made older clients (no BuilderSans) read as a toy UI instead of VS Code.
	M.font = {
		ui = resolveFont({ "BuilderSans", "SourceSans", "NotoSans", "Gotham" }, Enum.Font.SourceSans),
		uiMedium = resolveFont({ "BuilderSansMedium", "SourceSansSemibold", "NotoSansSemibold", "GothamMedium" }, Enum.Font.SourceSans),
		uiBold = resolveFont({ "BuilderSansBold", "SourceSansBold", "NotoSansBold", "GothamBold" }, Enum.Font.SourceSans),
		mono = resolveFont({ "RobotoMono", "Code", "Ubuntu" }, Enum.Font.Code),
	}

	M.sizes = {
		titleBar = 32,
		activityBar = 48,
		tabBar = 35,
		breadcrumbs = 22,
		statusBar = 22,
		editorFont = 14,
		editorLineHeight = 20,
		uiFont = 13,
		smallFont = 11,
	}

	-- ---------------------------------------------------------------------
	-- Design tokens
	--
	-- Vanilla VS Code is a *flat*, dense, typographically restrained UI.  The
	-- numbers below encode that: a single 4px spacing grid, near-square
	-- corners, one 13px body size and a small set of semantic sizes.  Every
	-- panel derives its geometry from these tokens instead of hard-coding
	-- values, which is what keeps the workbench coherent.
	-- ---------------------------------------------------------------------
	M.metrics = {
		-- 4px spacing grid (VS Code's rhythm).
		space = {
			none = 0,
			xxs = 2,
			xs = 4,
			sm = 6,
			md = 8,
			lg = 12,
			xl = 16,
			xxl = 24,
		},
		-- VS Code is almost entirely square.  Only overlays and pills round.
		radius = {
			none = 0,
			xs = 1,
			sm = 2,
			md = 3,
			lg = 4,
			xl = 5,
			xxl = 6,
			pill = 999,
		},
		-- Hairlines everywhere; focus rings are a single crisp pixel.
		border = {
			thin = 1,
			focus = 1,
		},
		-- Icon box sizes used by the codicon library.
		icon = {
			xs = 12,
			sm = 14,
			md = 16,
			lg = 20,
			xl = 24,
		},
		-- Control heights (mouse) and the finger-sized touch variants.
		control = {
			row = 22,
			rowTouch = 44,
			button = 22,
			buttonTouch = 44,
			input = 24,
			inputTouch = 44,
			toolbar = 22,
		},
		-- Sidebar / tree indentation step.
		indent = 8,
	}

	-- Typographic scale.  `section` is the uppercase 11px label VS Code uses
	-- for "EXPLORER", "OPEN EDITORS", "PROBLEMS" and friends.
	M.type = {
		micro = 9,
		tiny = 10,
		display = 22,
		caption = 11,
		section = 11,
		small = 12,
		body = 13,
		title = 15,
		tab = 13,
		breadcrumb = 12,
		status = 12,
		editor = 14,
	}

	local THEME_ORDER = {
		"dark_plus",
		"one_dark",
		"github_dark",
		"monokai",
		"dracula",
		"catppuccin",
		"solarized_dark",
		"light_plus",
	}

	local CUSTOM_ORDER = {}

	function M.registerCustomTheme(themeId, spec)
		if type(themeId) ~= "string" or themeId == "" or type(spec) ~= "table" then return false end
		local basePal = (spec.isLight == true) and PALETTES.light_plus or PALETTES.dark_plus
		local built = {
			name = tostring(spec.name or spec.label or themeId),
			isLight = spec.isLight == true,
			isCustom = true,
			syntax = {},
		}
		for k, v in pairs(basePal) do
			if k ~= "syntax" and k ~= "name" and k ~= "isLight" then
				built[k] = v
			end
		end
		for k, v in pairs(basePal.syntax) do
			built.syntax[k] = v
		end
		if type(spec.colors) == "table" then
			for k, hexStr in pairs(spec.colors) do
				if type(hexStr) == "string" and hexStr:match("^#%x%x%x%x%x%x$") and built[k] ~= nil then
					built[k] = hex(hexStr)
				end
			end
		end
		if type(spec.syntax) == "table" then
			for k, hexStr in pairs(spec.syntax) do
				if type(hexStr) == "string" and hexStr:match("^#%x%x%x%x%x%x$") and built.syntax[k] ~= nil then
					built.syntax[k] = hexStr
				end
			end
		end
		PALETTES[themeId] = built
		local found = false
		for _, id in ipairs(CUSTOM_ORDER) do
			if id == themeId then found = true; break end
		end
		if not found then CUSTOM_ORDER[#CUSTOM_ORDER + 1] = themeId end
		return true
	end

	function M.unregisterCustomTheme(themeId)
		if not PALETTES[themeId] or not PALETTES[themeId].isCustom then return false end
		PALETTES[themeId] = nil
		for i = #CUSTOM_ORDER, 1, -1 do
			if CUSTOM_ORDER[i] == themeId then table.remove(CUSTOM_ORDER, i) end
		end
		if M.activeId == themeId then
			M.apply("dark_plus")
		end
		return true
	end

	function M.list()
		local out = {}
		for _, id in ipairs(THEME_ORDER) do
			local p = PALETTES[id]
			if p then
				out[#out + 1] = { id = id, label = p.name, isLight = p.isLight }
			end
		end
		for _, id in ipairs(CUSTOM_ORDER) do
			local p = PALETTES[id]
			if p then
				out[#out + 1] = { id = id, label = p.name, isLight = p.isLight, isCustom = true }
			end
		end
		return out
	end

	function M.apply(explicitId)
		if type(explicitId) == "string" and PALETTES[explicitId] then
			if config.get("workbench.colorTheme", "dark_plus") ~= explicitId then
				config.set("workbench.colorTheme", explicitId)
				return true
			end
		end
		local id = tostring(config.get("workbench.colorTheme", "dark_plus") or "dark_plus")
		local pal = PALETTES[id] or PALETTES.dark_plus
		M.activeId = PALETTES[id] and id or "dark_plus"
		for k, v in pairs(pal) do
			if k ~= "syntax" then
				M.color[k] = v
			end
		end
		for k, v in pairs(pal.syntax) do
			M.syntax[k] = v
		end
		-- Derived VS Code semantic tokens.  These are derived instead of authored so
		-- every palette inherits the same flat, square-edged VS Code surface rules.
		M.color.focusBorder = M.color.inputFocus
		M.color.panelBorder = M.color.border
		M.color.widgetBorder = M.color.inputBorder
		M.color.chipBg = M.color.hover
		M.color.badgeBg = M.color.accent
		M.color.badgeText = M.color.statusBarText
		M.color.overlayBackdrop = Color3.new(0, 0, 0)
		M.color.overlayBackdropTransparency = 0.45
		M.color.toastBg = M.color.panelBg
		M.color.toastBorder = M.color.border
		M.color.toastShadow = M.color.border

		-- Additional VS Code workbench roles, derived from the palette so custom
		-- themes inherit them without having to author each one.
		M.color.foreground = M.color.editorText
		M.color.description = M.color.muted
		M.color.disabled = M.color.isLight and Color3.fromHex("#8b8b8b") or Color3.fromHex("#5a5a5a")
		M.color.listHover = M.color.hover
		M.color.listActiveSelection = M.color.listActive
		M.color.listInactiveSelection = M.color.sideBarHeader
		M.color.widgetBg = M.color.dropdownBg
		M.color.widgetShadow = Color3.new(0, 0, 0)
		M.color.buttonBg = M.color.accent
		M.color.buttonHoverBg = M.color.accentHover
		M.color.buttonSecondaryBg = M.color.inputBg
		M.color.buttonSecondaryHoverBg = M.color.hover
		M.color.inputPlaceholder = M.color.muted
		M.color.pickerGroupBorder = M.color.border
		M.color.treeIndentGuide = M.color.border
		M.color.link = M.color.isLight and Color3.fromHex("#005fb8") or Color3.fromHex("#3794ff")
		M.color.linkHover = M.color.isLight and Color3.fromHex("#0258a8") or Color3.fromHex("#4daafc")
		M.color.preformat = M.color.isLight and Color3.fromHex("#7a00b3") or Color3.fromHex("#d7ba7d")
		M.color.errorForeground = M.color.bad
		M.color.iconForeground = M.color.sideBarText
		M.color.iconMuted = M.color.muted
		M.color.sidebarTitle = M.color.sideBarText
		M.color.sectionTitle = M.color.sideBarText
		M.color.toolbarHover = M.color.hover
		M.color.toolbarActive = M.color.accent
		M.color.splitHorizontal = M.color.border
		local fontSz = util.clamp(tonumber(config.get("editor.fontSize", 14)) or 14, 11, 24)
		M.sizes.editorFont = fontSz
		M.sizes.editorLineHeight = math.floor(fontSz * 1.42 + 0.5)
		return PALETTES[id] ~= nil
	end

	M.apply()
	config.changed:connect(function(key)
		if key == "*" or key == "workbench.colorTheme" or key == "editor.fontSize" then
			M.apply()
			M.changed:fire(M.activeId)
		end
	end)

	return M
end
