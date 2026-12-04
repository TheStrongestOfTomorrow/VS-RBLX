-- User-managed local AI recipes and technical notes, isolated from project and thread files.
-- When the Master Vault is enabled, the index lives only in the encrypted vault secret store.
return function(env)
	local util = env.require("runtime/util")
	local fsx = env.require("runtime/fsx")
	local cryptoVault = env.require("runtime/crypto_vault")
	local signal = env.require("runtime/signal")

	local FILE = "ai/recipes/index.json"
	local VAULT_KEY = "ai.recipes.index.v1"
	local MAX_RECIPES = 50
	local MAX_TITLE_BYTES = 120
	local MAX_BODY_BYTES = 5000
	local MAX_SOURCE_BYTES = 300
	local MAX_TAGS = 10
	local MAX_INDEX_BYTES = 512 * 1024
	local serial = 0

	local M = { changed = signal.new("ai.recipes.changed") }

	local function cleanText(value, limit)
		local text = tostring(value or "")
		if #text <= limit then return text end
		local cut = text:sub(1, limit)
		while #cut > 0 and not util.validUtf8(cut) do cut = cut:sub(1, -2) end
		return cut
	end

	local function cleanTags(tags)
		local out, seen = {}, {}
		if type(tags) ~= "table" then return out end
		for _, tag in ipairs(tags) do
			local value = util.trim(cleanText(tag, 40)):lower()
			if value ~= "" and not seen[value] and #out < MAX_TAGS then
				seen[value] = true
				out[#out + 1] = value
			end
		end
		return out
	end

	local function cleanRecipe(item)
		if type(item) ~= "table" then return nil end
		local id = cleanText(item.id or "", 96)
		local title = util.trim(cleanText(item.title or "", MAX_TITLE_BYTES))
		local body = cleanText(item.body or "", MAX_BODY_BYTES)
		if id == "" or title == "" or body == "" then return nil end
		return {
			id = id,
			title = title,
			body = body,
			source = util.trim(cleanText(item.source or "", MAX_SOURCE_BYTES)),
			tags = cleanTags(item.tags),
			createdAt = tonumber(item.createdAt) or os.time(),
			updatedAt = tonumber(item.updatedAt) or os.time(),
		}
	end

	local function readRaw()
		if cryptoVault.isEncrypted() then
			if not cryptoVault.isUnlocked() then return nil, "Master Vault is locked; unlock it to access encrypted AI recipes" end
			local raw = cryptoVault.getSecret(VAULT_KEY)
			if type(raw) == "string" and raw ~= "" then
				pcall(fsx.delete, FILE)
				return raw
			end
			-- One-way migration from any earlier plaintext recipe index into the unlocked vault.
			local legacy = fsx.read(FILE)
			if type(legacy) == "string" and legacy ~= "" then
				local saved, err = cryptoVault.setSecret(VAULT_KEY, legacy)
				if not saved then return nil, tostring(err or "Could not encrypt recipe index") end
				pcall(fsx.delete, FILE)
				return legacy
			end
			return nil
		end
		local raw = fsx.read(FILE)
		return type(raw) == "string" and raw or nil
	end

	local function decodeIndex(raw)
		local decoded = raw and util.jsonDecode(raw) or nil
		local out, seen = {}, {}
		if type(decoded) == "table" and type(decoded.recipes) == "table" then
			local start = math.max(1, #decoded.recipes - MAX_RECIPES + 1)
			for i = start, #decoded.recipes do
				local recipe = cleanRecipe(decoded.recipes[i])
				if recipe and not seen[recipe.id] then
					seen[recipe.id] = true
					out[#out + 1] = recipe
				end
			end
		end
		return out
	end

	local function loadIndex()
		local raw, err = readRaw()
		if err then return nil, err end
		return decodeIndex(raw)
	end

	local function saveIndex(recipes)
		local cleaned = {}
		for i = math.max(1, #recipes - MAX_RECIPES + 1), #recipes do
			local recipe = cleanRecipe(recipes[i])
			if recipe then cleaned[#cleaned + 1] = recipe end
		end
		local raw, encodeErr = util.jsonEncode({ version = 1, recipes = cleaned })
		if not raw then return false, tostring(encodeErr or "Could not encode AI recipe index") end
		if #raw > MAX_INDEX_BYTES then return false, "AI recipe index exceeds the 512 KiB storage limit" end
		local ok, err
		if cryptoVault.isEncrypted() then
			if not cryptoVault.isUnlocked() then return false, "Master Vault is locked; unlock it before saving AI recipes" end
			ok, err = cryptoVault.setSecret(VAULT_KEY, raw)
			if ok then pcall(fsx.delete, FILE) end
		else
			ok, err = fsx.write(FILE, raw)
		end
		if ok ~= true then return false, tostring(err or "Could not save AI recipe index") end
		M.changed:fire("saved")
		return true
	end

	function M.storageInfo()
		if cryptoVault.isEncrypted() then
			return { encrypted = true, unlocked = cryptoVault.isUnlocked(), location = "Master Vault" }
		end
		return { encrypted = false, unlocked = true, location = FILE }
	end

	function M.list()
		local recipes, err = loadIndex()
		if not recipes then return nil, err end
		table.sort(recipes, function(a, b)
			if a.updatedAt == b.updatedAt then return a.title:lower() < b.title:lower() end
			return a.updatedAt > b.updatedAt
		end)
		return recipes
	end

	function M.search(query)
		local recipes, err = M.list()
		if not recipes then return nil, err end
		local needle = util.trim(tostring(query or "")):lower()
		if needle == "" then return recipes end
		local out = {}
		for _, recipe in ipairs(recipes) do
			local haystack = (recipe.title .. "\n" .. recipe.body .. "\n" .. recipe.source .. "\n" .. table.concat(recipe.tags, " ")):lower()
			if haystack:find(needle, 1, true) then out[#out + 1] = recipe end
		end
		return out
	end

	function M.get(id)
		local recipes, err = loadIndex()
		if not recipes then return nil, err end
		for _, recipe in ipairs(recipes) do if recipe.id == tostring(id or "") then return recipe end end
		return nil, "Recipe not found"
	end

	function M.create(title, body, source, tags)
		local cleanTitle = util.trim(cleanText(title, MAX_TITLE_BYTES))
		local cleanBody = util.trim(cleanText(body, MAX_BODY_BYTES))
		if cleanTitle == "" then return nil, "Recipe title cannot be empty" end
		if cleanBody == "" then return nil, "Recipe content cannot be empty" end
		local recipes, err = loadIndex()
		if not recipes then return nil, err end
		if #recipes >= MAX_RECIPES then return nil, "The local library is full (50 recipes); remove one before adding another" end
		serial = serial + 1
		local now = os.time()
		local recipe = {
			id = "recipe-" .. tostring(now) .. "-" .. tostring(serial),
			title = cleanTitle,
			body = cleanBody,
			source = util.trim(cleanText(source, MAX_SOURCE_BYTES)),
			tags = cleanTags(tags),
			createdAt = now,
			updatedAt = now,
		}
		recipes[#recipes + 1] = recipe
		local saved, saveErr = saveIndex(recipes)
		if not saved then return nil, saveErr end
		return recipe.id
	end

	function M.update(id, patch)
		if type(patch) ~= "table" then return false, "Recipe update must be a table" end
		local recipes, err = loadIndex()
		if not recipes then return false, err end
		for _, recipe in ipairs(recipes) do
			if recipe.id == tostring(id or "") then
				local nextTitle = patch.title ~= nil and util.trim(cleanText(patch.title, MAX_TITLE_BYTES)) or recipe.title
				local nextBody = patch.body ~= nil and util.trim(cleanText(patch.body, MAX_BODY_BYTES)) or recipe.body
				if nextTitle == "" or nextBody == "" then return false, "Recipe title and content cannot be empty" end
				recipe.title = nextTitle
				recipe.body = nextBody
				if patch.source ~= nil then recipe.source = util.trim(cleanText(patch.source, MAX_SOURCE_BYTES)) end
				if patch.tags ~= nil then recipe.tags = cleanTags(patch.tags) end
				recipe.updatedAt = os.time()
				return saveIndex(recipes)
			end
		end
		return false, "Recipe not found"
	end

	function M.delete(id)
		local recipes, err = loadIndex()
		if not recipes then return false, err end
		for i, recipe in ipairs(recipes) do
			if recipe.id == tostring(id or "") then
				table.remove(recipes, i)
				return saveIndex(recipes)
			end
		end
		return false, "Recipe not found"
	end

	return M
end
