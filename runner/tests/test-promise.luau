--!strict
-- test-promise.luau
-- Tests for the bundled Promise library (used by roblox-ts RuntimeLib)

local instanceLib = require("../integration/instance")
local servicesLib = require("../integration/services")

local Instance = instanceLib.Instance
local buildTree = instanceLib.buildTree
local customRequire = instanceLib.customRequire
local setEnv = instanceLib.setEnv
local sharedG = instanceLib.sharedG

-- Set up minimal environment for Promise loading
setEnv("game", {
	Name = "Game",
	ClassName = "DataModel",
	GetService = function(_self: any, name: string)
		if name == "RunService" then
			return servicesLib.RunService
		end
		return Instance.new(name, name)
	end,
})
setEnv("task", servicesLib.task)

-- Load Promise from bundled integration
local runnerDir = (require("@lune/process") :: any).cwd
local integrationPath = runnerDir .. "/integration"
local includeTree = buildTree(integrationPath, "include")
local promiseScript = includeTree:FindFirstChild("Promise")
if not promiseScript then
	error("Promise.lua not found in " .. integrationPath)
end

local Promise = customRequire(promiseScript)

-- ═══════════════════════════════════════════════════════════════
-- Test helpers
-- ═══════════════════════════════════════════════════════════════

local passed = 0
local failed = 0

local function test(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if ok then
		print("  ✓ " .. name)
		passed += 1
	else
		warn("  ✗ " .. name .. ": " .. tostring(err))
		failed += 1
	end
end

local function expect(value: any)
	return {
		toBe = function(expected: any)
			if value ~= expected then
				error("Expected " .. tostring(expected) .. " but got " .. tostring(value), 3)
			end
		end,
		toBeNil = function()
			if value ~= nil then
				error("Expected nil but got " .. tostring(value), 3)
			end
		end,
		toBeTruthy = function()
			if not value then
				error("Expected truthy but got " .. tostring(value), 3)
			end
		end,
		toBeType = function(t: string)
			if type(value) ~= t then
				error("Expected type '" .. t .. "' but got '" .. type(value) .. "'", 3)
			end
		end,
	}
end

-- Simulate task.wait for Promise resolution
local function waitForPromises()
	-- Run the task scheduler to flush pending callbacks
	for _ = 1, 10 do
		(servicesLib.task :: any).wait(0)
	end
end

print("\n[promise-tests] Running Promise tests...\n")

-- ═══════════════════════════════════════════════════════════════
-- Basic construction
-- ═══════════════════════════════════════════════════════════════

test("Promise is a table", function()
	expect(type(Promise)).toBe("table")
end)

test("Promise.new creates a promise", function()
	local p = Promise.new(function(resolve)
		resolve("hello")
	end)
	expect(type(p)).toBe("table")
end)

test("Promise.is identifies promises", function()
	local p = Promise.new(function(resolve)
		resolve("test")
	end)
	expect(Promise.is(p)).toBe(true)
	expect(Promise.is("not a promise")).toBe(false)
	expect(Promise.is(42)).toBe(false)
	expect(Promise.is(nil)).toBe(false)
end)

-- ═══════════════════════════════════════════════════════════════
-- Resolve / Reject
-- ═══════════════════════════════════════════════════════════════

test("Promise.resolve creates resolved promise", function()
	local captured = nil
	local p = Promise.resolve(42)
	p:andThen(function(value)
		captured = value
	end)
	waitForPromises()
	expect(captured).toBe(42)
end)

test("Promise.reject creates rejected promise", function()
	local captured = nil
	local p = Promise.reject("error")
	p:catch(function(err)
		captured = tostring(err)
	end)
	waitForPromises()
	expect(captured).toBe("error")
end)

test("Promise.new: resolve callback", function()
	local captured = nil
	local p = Promise.new(function(resolve)
		resolve("world")
	end)
	p:andThen(function(value)
		captured = value
	end)
	waitForPromises()
	expect(captured).toBe("world")
end)

test("Promise.new: reject callback", function()
	local captured = nil
	local p = Promise.new(function(_, reject)
		reject("boom")
	end)
	p:catch(function(err)
		captured = tostring(err)
	end)
	waitForPromises()
	expect(captured).toBe("boom")
end)

-- ═══════════════════════════════════════════════════════════════
-- Chaining
-- ═══════════════════════════════════════════════════════════════

test("Promise chaining with andThen", function()
	local result = nil
	Promise.resolve(5)
		:andThen(function(value)
			return value * 2
		end)
		:andThen(function(value)
			result = value
		end)
	waitForPromises()
	expect(result).toBe(10)
end)

test("Promise: catch handles rejection in chain", function()
	local captured = nil
	Promise.resolve(1)
		:andThen(function()
			error("fail in chain")
		end)
		:catch(function(err)
			captured = tostring(err)
		end)
	waitForPromises()
	expect(captured ~= nil).toBe(true)
end)

-- ═══════════════════════════════════════════════════════════════
-- finally
-- ═══════════════════════════════════════════════════════════════

test("Promise: finally callback runs on resolve", function()
	local finallyRan = false
	Promise.resolve("done"):finally(function()
		finallyRan = true
	end)
	waitForPromises()
	expect(finallyRan).toBe(true)
end)

test("Promise: finally callback runs on reject", function()
	local finallyRan = false
	Promise.reject("err"):finally(function()
		finallyRan = true
	end)
	waitForPromises()
	expect(finallyRan).toBe(true)
end)

-- ═══════════════════════════════════════════════════════════════
-- Promise.all
-- ═══════════════════════════════════════════════════════════════

test("Promise.all resolves when all resolve", function()
	local captured = nil
	local p1 = Promise.resolve(1)
	local p2 = Promise.resolve(2)
	local p3 = Promise.resolve(3)
	Promise.all({ p1, p2, p3 }):andThen(function(values)
		captured = values
	end)
	waitForPromises()
	expect(captured ~= nil).toBe(true)
	if captured then
		expect(#(captured :: { any })).toBe(3)
	end
end)

-- ═══════════════════════════════════════════════════════════════
-- Status
-- ═══════════════════════════════════════════════════════════════

test("Promise: resolved promise has correct status", function()
	local p = Promise.resolve(42)
	local status = p:andThen(function()
		return nil
	end):getStatus()
	-- Status should be Started or Resolved
	expect(type(status)).toBe("string")
end)

-- ═══════════════════════════════════════════════════════════════
-- Summary
-- ═══════════════════════════════════════════════════════════════

print("\n" .. string.rep("─", 60))
print(string.format("[promise-tests] %d passed, %d failed out of %d", passed, failed, passed + failed))

if failed > 0 then
	error("Some Promise tests failed!")
end
