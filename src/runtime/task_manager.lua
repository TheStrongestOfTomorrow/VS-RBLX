-- Bounded named background-task registry with cooperative cancellation and owned cleanup.
return function(env)
	local signal = env.require("runtime/signal")
	local util = env.require("runtime/util")
	local M = { changed = signal.new("tasks.changed"), maxTasks = 16, maxResourcesPerTask = 32 }
	local records, nextId = {}, 0

	local function cleanup(record)
		if record.cleaned then return end
		record.cleaned = true
		for i = #record.cleanups, 1, -1 do
			local entry = record.cleanups[i]
			local ok, err = pcall(entry.fn)
			if not ok then record.cleanupErrors[#record.cleanupErrors + 1] = tostring(entry.label) .. ": " .. tostring(err) end
		end
		record.cleanups = {}
	end

	local function finish(record, ok, result)
		if record.finished then return end
		record.finished = true
		record.status = record.cancelled and "cancelled" or (ok and "completed" or "failed")
		record.result = tostring(result or ""):sub(1, 1000)
		cleanup(record)
		M.changed:fire(record.id)
	end

	function M.start(name, callback)
		local label = util.trim(tostring(name or "")):sub(1, 80)
		if label == "" then return nil, "Task name cannot be empty" end
		if type(callback) ~= "function" then return nil, "Task callback must be a function" end
		local active = 0
		for _, item in ipairs(records) do if item.status == "running" or item.status == "queued" then active = active + 1 end end
		if active >= M.maxTasks then return nil, "Named task limit reached" end
		nextId = nextId + 1
		local record = { id = "task-" .. tostring(os.time()) .. "-" .. tostring(nextId), name = label, status = "running", startedAt = os.time(), cancelled = false, finished = false, cleaned = false, cleanups = {}, cleanupErrors = {}, thread = nil }
		records[#records + 1] = record
		while #records > 40 do
			local removeAt
			for i, old in ipairs(records) do if old.finished then removeAt = i; break end end
			if not removeAt then break end
			table.remove(records, removeAt)
		end
		local context = {
			id = record.id,
			isCancelled = function() return record.cancelled end,
			own = function(a, b, c)
				local resourceName, cleanupFn
				if type(a) == "table" then resourceName, cleanupFn = b, c else resourceName, cleanupFn = a, b end
				if type(resourceName) == "function" and cleanupFn == nil then cleanupFn = resourceName; resourceName = "resource" end
				if record.finished or record.cancelled then return false, "Task is no longer accepting owned resources" end
				if type(cleanupFn) ~= "function" then return false, "Cleanup callback required" end
				if #record.cleanups >= M.maxResourcesPerTask then return false, "Owned-resource limit reached" end
				record.cleanups[#record.cleanups + 1] = { label = tostring(resourceName or "resource"):sub(1, 80), fn = cleanupFn }
				return true
			end,
			checkpoint = function() return not record.cancelled end,
			wait = function(a, b)
				local duration = type(a) == "table" and b or a
				if record.cancelled then return false end
				task.wait(util.clamp(tonumber(duration) or 0.016, 0, 30))
				return not record.cancelled
			end,
		}
		M.changed:fire(record.id)
		record.thread = task.spawn(function()
			local ok, result = pcall(callback, context)
			finish(record, ok, result)
		end)
		return record.id
	end

	function M.stop(id)
		for _, record in ipairs(records) do
			if record.id == tostring(id or "") and not record.finished then
				record.cancelled = true
				if record.thread then pcall(task.cancel, record.thread) end
				finish(record, false, "Stopped by user")
				return true
			end
		end
		return false, "Running task not found"
	end

	function M.stopAll()
		local count = 0
		for _, record in ipairs(records) do if not record.finished then M.stop(record.id); count = count + 1 end end
		return count
	end

	function M.list(limit)
		local out = {}
		local start = math.max(1, #records - math.floor(util.clamp(tonumber(limit) or 20, 1, 20)) + 1)
		for i = #records, start, -1 do
			local r = records[i]
			out[#out + 1] = { id = r.id, name = r.name, status = r.status, startedAt = r.startedAt, resourceCount = #r.cleanups, cleanupErrors = #r.cleanupErrors, result = r.result }
		end
		return out
	end

	function M.inspectResources(limit)
		local out = {}
		local cap = math.floor(util.clamp(tonumber(limit) or 64, 1, 64))
		for _, r in ipairs(records) do
			for _, entry in ipairs(r.cleanups) do
				if #out >= cap then return out, true end
				out[#out + 1] = { taskId = r.id, taskName = r.name, resource = entry.label, status = r.status }
			end
		end
		return out, false
	end

	return M
end
