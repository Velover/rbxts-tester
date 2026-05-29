--!strict
-- integration/task_library.luau
-- Roblox-compatible task library, DateTime, and tick() shims for lute runner
-- Depends on: @lute/task (native)

local taskLib: any = nil

local exports = {}

function exports.init(deps: { task: any })
	taskLib = deps.task
	return exports
end

-- ── Roblox task global ────────────────────────────────────────────────────

function exports.taskWait(n: number?): number
	return taskLib.wait(n or 0)
end

function exports.taskSpawn(fn: (...any) -> (), ...: any)
	taskLib.spawn(fn, ...)
end

function exports.taskDelay(t: number, fn: (...any) -> (), ...: any)
	taskLib.delay(t, fn, ...)
end

function exports.taskDefer(fn: (...any) -> (), ...: any)
	taskLib.defer(fn, ...)
end

function exports.taskCancel(thread: thread)
	coroutine.close(thread)
end

-- ── Roblox-style bare task shims (top-level wait/spawn/delay) ─────────────

exports.wait = exports.taskWait
exports.spawn = exports.taskSpawn
exports.delay = exports.taskDelay

-- ── DateTime mock ─────────────────────────────────────────────────────────

function exports.dateTimeNow(): any
	local t = os.time()
	return {
		unixTimestamp = t,
		unixTimestampMillis = t * 1000,
		toIsoDate = function(self: any): string
			return os.date("!%Y-%m-%dT%H:%M:%SZ", self.unixTimestamp)
		end,
	}
end

function exports.dateTimeFromUnix(ts: number): any
	return {
		unixTimestamp = ts,
		unixTimestampMillis = ts * 1000,
		toIsoDate = function(self: any): string
			return os.date("!%Y-%m-%dT%H:%M:%SZ", self.unixTimestamp)
		end,
	}
end

-- ── tick() — returns unix time as a number ────────────────────────────────

function exports.tick(): number
	return os.time()
end

return exports
