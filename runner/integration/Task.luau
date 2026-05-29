--!strict
-- integration/Task.luau
-- Roblox-compatible task library shim over @lute/task.

local taskLib = require("@lute/task")

return {
	-- Full task table (for task.wait, task.spawn, etc.)
	table = {
		wait = function(n: number?): number
			return taskLib.wait(n)
		end,
		spawn = function(fn: (...any) -> (), ...: any)
			return taskLib.spawn(fn, ...)
		end,
		delay = function(t: number, fn: (...any) -> (), ...: any)
			taskLib.delay(t, fn, ...)
			return nil :: any
		end,
		defer = function(fn: (...any) -> (), ...: any)
			taskLib.defer(fn, ...)
			return nil :: any
		end,
	},

	-- Bare globals (Roblox top-level compatibility: wait(), spawn(), delay())
	wait = function(n: number?): number
		return taskLib.wait(n)
	end,
	spawn = function(fn: (...any) -> (), ...: any)
		return taskLib.spawn(fn, ...)
	end,
	delay = function(t: number, fn: (...any) -> (), ...: any)
		taskLib.delay(t, fn, ...)
		return nil :: any
	end,
}
