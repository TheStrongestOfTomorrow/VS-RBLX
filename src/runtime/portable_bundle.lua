-- Portable non-secret settings and declarative extension bundles with explicit review.
return function(env)
	local util = env.require("runtime/util")
	local fsx = env.require("runtime/fsx")
	local config = env.require("runtime/config")
	local extensionHub = env.require("runtime/extension_hub")

	local M = {}
	local function forbiddenKey(key)
		local lower = tostring(key):lower()
		return lower == "github.token" or lower == "token" or lower == "pat" or lower == "api_key"
			or lower == "apikey" or lower == "keys" or lower == "keypool" or lower:find("keypool", 1, true) ~= nil or lower == "secret" or lower == "secrets"
			or lower:match("^vault") ~= nil or lower:match("^ai%.key") ~= nil
	end

	local function copySafe(value, depth)
		depth = depth or 0
		if depth > 12 then return nil end
		if type(value) ~= "table" then
			if type(value) == "string" then return value:sub(1, 8192) end
			if type(value) == "number" or type(value) == "boolean" then return value end
			return nil
		end
		local out = {}
		for key, child in pairs(value) do
			if (type(key) == "string" or type(key) == "number") and not forbiddenKey(key) then
				local safe = copySafe(child, depth + 1)
				if safe ~= nil then out[key] = safe end
			end
		end
		return out
	end

	local function validPath(path)
		local value = tostring(path or ""):gsub("\\", "/")
		if #value > 240 or value:sub(1, 8) ~= "backups/" or value:find("..", 1, true)
			or value:find("//", 1, true) or not value:match("^[%w%._/%-]+%.json$") then
			return nil, "Portable bundle path must be a safe backups/*.json relative path"
		end
		return value
	end

	function M.create()
		local extensions = {}
		for _, manifest in pairs(extensionHub.installed or {}) do
			local clean = copySafe(manifest)
			if type(clean) == "table" then extensions[#extensions + 1] = clean end
		end
		local bundle = { format = "vsrblx-portable", version = 1, settings = copySafe(config.data or {}), extensions = extensions }
		local encoded, err = util.jsonEncode(bundle)
		if not encoded then return nil, tostring(err or "Could not encode portable bundle") end
		if #encoded > 1024 * 1024 then return nil, "Portable bundle exceeds 1 MiB" end
		return encoded
	end

	function M.export(path)
		local target, err = validPath(path)
		if not target then return false, err end
		if fsx.read(target) ~= nil then return false, "Destination exists; choose a new file name" end
		local raw, createErr = M.create()
		if not raw then return false, createErr end
		local ok, writeErr = fsx.write(target, raw)
		if ok ~= true then return false, tostring(writeErr or "Could not write portable bundle") end
		return true, target, #raw
	end

	function M.preview(raw)
		if type(raw) ~= "string" or #raw == 0 or #raw > 1024 * 1024 then return nil, "Bundle is empty or exceeds 1 MiB" end
		local decoded, err = util.jsonDecode(raw)
		if type(decoded) ~= "table" or decoded.format ~= "vsrblx-portable" or decoded.version ~= 1 then
			return nil, tostring(err or "Unsupported portable bundle format")
		end
		local settings = copySafe(decoded.settings or {})
		local cleanExtensions, rejected = {}, {}
		if type(decoded.extensions) == "table" then
			for i, item in pairs(decoded.extensions) do
				local safe = copySafe(item)
				local scan = safe and extensionHub.scanSubmission(safe)
				if scan and scan.ok and scan.manifest then cleanExtensions[#cleanExtensions + 1] = scan.manifest
				else rejected[#rejected + 1] = { index = i, reason = tostring(scan and scan.findings and scan.findings[1] or "Invalid extension manifest") } end
			end
		end
		local conflicts = {}
		for key, value in pairs(settings) do
			if util.jsonEncode((config.data or {})[key]) ~= util.jsonEncode(value) then conflicts[#conflicts + 1] = key end
		end
		local newExtensions, existingExtensions = {}, {}
		for _, manifest in ipairs(cleanExtensions) do
			if extensionHub.installed[manifest.id] then existingExtensions[#existingExtensions + 1] = manifest.id
			else newExtensions[#newExtensions + 1] = manifest end
		end
		return { settings = settings, settingConflicts = conflicts, extensions = newExtensions, existingExtensions = existingExtensions, rejectedExtensions = rejected }
	end

	function M.previewFile(path)
		local source, err = validPath(path)
		if not source then return nil, err end
		local raw = fsx.read(source)
		if type(raw) ~= "string" then return nil, "Portable bundle not found" end
		local plan, previewErr = M.preview(raw)
		if not plan then return nil, previewErr end
		plan.source = source
		return plan
	end

	function M.apply(plan, decisions)
		decisions = decisions or {}
		if type(plan) ~= "table" or decisions.confirm ~= true then return false, "Explicit import confirmation is required" end
		if type(plan.settings) ~= "table" then return false, "Invalid import preview" end
		local conflicts = {}
		for key, value in pairs(plan.settings) do
			if forbiddenKey(key) then
				-- Never import credential or vault controls, even if a caller altered the preview.
			elseif (config.data or {})[key] ~= nil and util.jsonEncode((config.data or {})[key]) ~= util.jsonEncode(value) then
				conflicts[#conflicts + 1] = key
			end
		end
		if #conflicts > 0 and decisions.overwriteSettings ~= true then return false, "Settings conflicts require explicit overwrite review", conflicts end
		for key, value in pairs(plan.settings) do
			if not forbiddenKey(key) then config.set(key, copySafe(value), { quiet = true }) end
		end
		config.saveNow()
		local installed = {}
		if decisions.installExtensions == true then
			for _, item in ipairs(type(plan.extensions) == "table" and plan.extensions or {}) do
				local safe = copySafe(item)
				local scan = safe and extensionHub.scanSubmission(safe)
				if scan and scan.ok and scan.manifest and not extensionHub.installed[scan.manifest.id] then
					local ok, result = extensionHub.install(scan.manifest)
					if ok then installed[#installed + 1] = scan.manifest.id end
				end
			end
		end
		return true, { installedExtensions = installed, skippedExtensions = #((plan.existingExtensions) or {}) }
	end

	return M
end
