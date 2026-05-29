--!strict
-- cli.luau
-- CLI entry point for the roblox-ts test runner.
--
-- Usage:
--   lune run cli.luau <project-dir>
--   lune run cli.luau ./package
--   lune run cli.luau E:\Projects\luau\LuneScriptsExecution\package

local process = require("@lune/process")
local stdio = require("@lune/stdio")

local testRunner = require("./test-runner")

-- ── Parse args ──────────────────────────────────────────────────────────────

local args = process.args

if #args == 0 then
	stdio.write(stdio.color("red") .. "error: " .. stdio.color("reset"))
	print("missing project directory argument")
	print("")
	print("Usage:")
	print("  lune run cli.luau <project-dir>")
	print("")
	print("Examples:")
	print("  lune run cli.luau ./package")
	print("  lune run cli.luau ../my-roblox-ts-lib")
	process.exit(1)
end

local projectDir = args[1]

-- Resolve relative paths
if not projectDir:match("^[/\\]") and not projectDir:match("^%a:") then
	-- Relative to runner/ directory or cwd
	local fs = require("@lune/fs")
	if fs.isDir(projectDir) then
		-- ok as-is
	end
end

print(
	stdio.color("green")
		.. "╔══════════════════════════════════════════════════════╗"
		.. stdio.color("reset")
)
print(stdio.color("green") .. "║       roblox-ts Test Runner (Lune)                   ║" .. stdio.color("reset"))
print(
	stdio.color("green")
		.. "╚══════════════════════════════════════════════════════╝"
		.. stdio.color("reset")
)
print("")

-- ── Run tests ───────────────────────────────────────────────────────────────

local ok, result = pcall(testRunner.runTests, projectDir)

if not ok then
	stdio.write(stdio.color("red") .. "\n[cli] " .. stdio.color("reset"))
	print("Fatal error: " .. tostring(result))
	process.exit(1)
end

-- ── Exit code ───────────────────────────────────────────────────────────────

if result.failed > 0 then
	process.exit(1)
else
	process.exit(0)
end
