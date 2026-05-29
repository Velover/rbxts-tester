--!strict
-- integration/http_service.luau
-- Mock Roblox HttpService for lute runner
-- Depends on: @lute/net (native), @std/json

local json = require("@std/json")
local net: any = nil

local HttpService = {
	Name = "HttpService",
	ClassName = "HttpService",
}

function HttpService.init(deps: { net: any })
	return HttpService
end

function HttpService.JSONEncode(self: any, value: any): string
	return json.serialize(value)
end

function HttpService.JSONDecode(self: any, jsonStr: string): any
	return json.deserialize(jsonStr)
end

function HttpService.GetAsync(self: any, url: string, _noCache: boolean?, headers: { [string]: string }?): string
	local res = net.client.request(url, { method = "GET", headers = headers })
	if not res.ok then
		error(string.format("HttpService:GetAsync failed — %d %s", res.statusCode, res.statusMessage))
	end
	return res.body
end

function HttpService.PostAsync(
	self: any,
	url: string,
	data: string,
	contentType: string?,
	_compress: boolean?,
	headers: { [string]: string }?
): string
	local merged: { [string]: string } = { ["Content-Type"] = contentType or "application/json" }
	if headers then
		for k, v in headers do
			merged[k] = v
		end
	end
	local res = net.client.request(url, { method = "POST", headers = merged, body = data })
	if not res.ok then
		error(string.format("HttpService:PostAsync failed — %d %s", res.statusCode, res.statusMessage))
	end
	return res.body
end

function HttpService.RequestAsync(self: any, opts: any): any
	local res = net.client.request(opts.Url, {
		method = opts.Method or "GET",
		headers = opts.Headers,
		body = opts.Body,
	})
	return {
		Success = res.ok,
		StatusCode = res.statusCode,
		StatusMessage = res.statusMessage,
		Headers = res.headers,
		Body = res.body,
	}
end

function HttpService.GenerateGUID(self: any, wrapInCurlyBraces: boolean?): string
	math.randomseed(os.clock() * 1e9)
	local function hex(n: number): string
		local s = ""
		for _ = 1, n do
			s ..= string.format("%x", math.random(0, 15))
		end
		return s
	end
	local guid = hex(8) .. "-" .. hex(4) .. "-4" .. hex(3) .. "-" .. hex(4) .. "-" .. hex(12)
	return wrapInCurlyBraces and ("{" .. guid .. "}") or guid
end

return HttpService
