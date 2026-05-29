--!strict
-- integration/services.luau
-- Mock Roblox services for the Lune test runner.
-- Provides: HttpService, RunService, DateTime, task, tick, etc.

local net = require("@lune/net")
local serde = require("@lune/serde")
local taskLib = require("@lune/task")
local datetime = require("@lune/datetime")
local stdio = require("@lune/stdio")

-- ═══════════════════════════════════════════════════════════════════════════
-- HttpService
-- ═══════════════════════════════════════════════════════════════════════════

type RequestOptions = {
	Url: string,
	Method: string?,
	Headers: { [string]: string }?,
	Body: string?,
}

type ResponseInfo = {
	Success: boolean,
	StatusCode: number,
	StatusMessage: string,
	Headers: { [string]: string },
	Body: string,
}

local HttpService = {
	Name = "HttpService",
	ClassName = "HttpService",

	JSONEncode = function(_self: any, value: any, _humanReadable: boolean?): string
		return serde.encode("json", value)
	end,

	JSONDecode = function(_self: any, json: string): any
		if _G._mockJSONDecode then
			return _G._mockJSONDecode(json)
		end
		return serde.decode("json", json)
	end,

	GetAsync = function(_self: any, url: string, _noCache: boolean?, headers: { [string]: string }?): string
		-- Allow mock override via _G (shared across all module environments)
		if _G._mockGetAsync then
			return _G._mockGetAsync(url)
		end
		local res = net.request({ url = url, method = "GET", headers = headers })
		if not res.ok then
			error(string.format("HttpService:GetAsync failed — %d %s", res.statusCode, res.statusMessage))
		end
		return res.body
	end,

	PostAsync = function(
		_self: any,
		url: string,
		data: string,
		contentType: string?,
		_compress: boolean?,
		headers: { [string]: string }?
	): string
		local ct = contentType or "application/json"
		if ct == "ApplicationJson" then
			ct = "application/json"
		elseif ct == "TextPlain" then
			ct = "text/plain"
		end
		local mergedHeaders: { [string]: string } = { ["Content-Type"] = ct }
		if headers then
			for k, v in headers do
				mergedHeaders[k] = v
			end
		end
		local res = net.request({ url = url, method = "POST", headers = mergedHeaders, body = data })
		if not res.ok then
			error(string.format("HttpService:PostAsync failed — %d %s", res.statusCode, res.statusMessage))
		end
		return res.body
	end,

	RequestAsync = function(_self: any, options: RequestOptions): ResponseInfo
		local res = net.request({
			url = options.Url,
			method = options.Method or "GET",
			headers = options.Headers,
			body = options.Body,
		})
		return {
			Success = res.ok,
			StatusCode = res.statusCode,
			StatusMessage = res.statusMessage,
			Headers = res.headers,
			Body = res.body,
		}
	end,

	GenerateGUID = function(_self: any, _wrapInCurlyBraces: boolean?): string
		math.randomseed(os.clock() * 1e9)
		local function sub(s: string): string
			return string.gsub(s, "[xy]", function(c: string): string
				local v = (c == "x") and math.random(0, 15) or math.random(8, 11)
				return string.format("%x", v)
			end)
		end
		return sub("xxxxxxxx") .. "-" .. sub("xxxx") .. "-4xxx" .. "-yxxx" .. "-" .. sub("xxxxxxxxxxxx")
	end,
}

-- ═══════════════════════════════════════════════════════════════════════════
-- RunService
-- ═══════════════════════════════════════════════════════════════════════════

local RunService = {
	Name = "RunService",
	ClassName = "RunService",

	IsServer = function(_self: any): boolean
		return true
	end,
	IsClient = function(_self: any): boolean
		return false
	end,
	IsStudio = function(_self: any): boolean
		return false
	end,
	IsRunning = function(_self: any): boolean
		return true
	end,
	IsEdit = function(_self: any): boolean
		return false
	end,
}

-- ═══════════════════════════════════════════════════════════════════════════
-- DateTime (Roblox-like)
-- ═══════════════════════════════════════════════════════════════════════════

local DateTimeService = {
	now = function(): any
		return datetime.now()
	end,
	fromUnixTimestamp = function(ts: number): any
		return datetime.fromUnixTimestamp(ts)
	end,
	fromIsoDate = function(iso: string): any
		return datetime.fromIsoDate(iso)
	end,
	fromLocalTime = function(parts: any): any
		return datetime.fromLocalTime(parts)
	end,
	fromUniversalTime = function(parts: any): any
		return datetime.fromUniversalTime(parts)
	end,
}

-- ═══════════════════════════════════════════════════════════════════════════
-- Exports
-- ═══════════════════════════════════════════════════════════════════════════

return {
	HttpService = HttpService,
	RunService = RunService,
	DateTimeService = DateTimeService,

	-- task global (Roblox-like)
	task = {
		wait = function(n: number?): number
			return taskLib.wait(n :: any)
		end,
		spawn = function(fn: (...any) -> (), ...: any)
			taskLib.spawn(fn, ...)
		end,
		delay = function(t: number, fn: (...any) -> (), ...: any)
			taskLib.delay(t, fn, ...)
		end,
		defer = function(fn: (...any) -> (), ...: any)
			taskLib.defer(fn, ...)
		end,
		cancel = function(thread: thread)
			taskLib.cancel(thread)
		end,
	},

	-- tick() — Unix time in seconds
	tick = function(): number
		return datetime.now().unixTimestamp
	end,
}
