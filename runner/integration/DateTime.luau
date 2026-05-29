--!strict
-- integration/DateTime.luau
-- Mock Roblox DateTime API.

return {
	now = function(): any
		return setmetatable({
			unixTimestamp = os.time(),
			unixTimestampMillis = os.time() * 1000,
		}, {
			__index = function(self: any, key: string): any
				if key == "toIsoDate" then
					return function(_self: any): string
						return os.date("!%Y-%m-%dT%H:%M:%SZ", self.unixTimestamp) :: string
					end
				end
				if key == "formatUniversalTime" then
					return function(_self: any, fmt: string): string
						return os.date("!" .. fmt, self.unixTimestamp) :: string
					end
				end
				return nil
			end,
		})
	end,

	fromUnixTimestamp = function(ts: number): any
		return setmetatable({
			unixTimestamp = ts,
			unixTimestampMillis = ts * 1000,
		}, {
			__index = function(self: any, key: string): any
				if key == "toIsoDate" then
					return function(_self: any): string
						return os.date("!%Y-%m-%dT%H:%M:%SZ", self.unixTimestamp) :: string
					end
				end
				return nil
			end,
		})
	end,
}
