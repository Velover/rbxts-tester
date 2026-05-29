--!strict
-- scripts/hello.luau
-- Smoke test for all runner globals:
--   game, script, _G, print, warn, require,
--   HttpService (JSONEncode/JSONDecode), RunService,
--   tick, task, DateTime, Lune

-- ── script / game ─────────────────────────────────────────────────────────
print("Hello from script:", script.Name)
print("script.ClassName:", script.ClassName)
print("script.Parent:", script.Parent and (script.Parent :: any).Name or "(nil)")

-- ── game:GetService ────────────────────────────────────────────────────────
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

print("ReplicatedStorage:", ReplicatedStorage.Name)
print("Players:", Players.Name)
print("game.Workspace:", game.Workspace.Name)

-- ── HttpService: JSONEncode / JSONDecode ───────────────────────────────────
local encoded = HttpService:JSONEncode({ name = "Lune", version = "0.10", cool = true })
print("JSONEncode:", encoded)

local decoded = HttpService:JSONDecode(encoded)
print("JSONDecode name:", decoded.name)

-- ── HttpService: GenerateGUID ──────────────────────────────────────────────
local guid = HttpService:GenerateGUID(false)
print("GUID:", guid)

-- ── RunService ─────────────────────────────────────────────────────────────
print("IsServer:", RunService:IsServer()) -- true
print("IsClient:", RunService:IsClient()) -- false
print("IsStudio:", RunService:IsStudio()) -- false

-- ── tick() ─────────────────────────────────────────────────────────────────
local t = tick()
print("tick():", t)

-- ── task ───────────────────────────────────────────────────────────────────
local done = false
task.delay(0.05, function()
	done = true
end)
task.wait(0.1)
print("task.delay fired:", done) -- true

-- ── DateTime ───────────────────────────────────────────────────────────────
local now = DateTime.now()
print("DateTime.now() unix:", now.unixTimestamp)
print("DateTime.now() iso:", now:toIsoDate())

-- ── shared _G ─────────────────────────────────────────────────────────────
_G.counter = (_G.counter or 0) + 1
print("_G.counter:", _G.counter)

-- ── Lune escape hatch ─────────────────────────────────────────────────────
-- For test scripts that intentionally need Lune internals (e.g. file assertions)
local result = Lune.serde.encode("json", { hello = "world" })
print("Lune.serde.encode:", result)

-- ── warn ───────────────────────────────────────────────────────────────────
warn("All globals verified — nothing is broken!")

print("Done!")
