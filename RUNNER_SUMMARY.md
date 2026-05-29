# roblox-ts Lune Test Runner

## Original Task

Build a CLI test runner using Lune that can run roblox-ts compiled test files (`*.test.luau`) from a package's `outDir`, with jest-like test framework support (`testInit`, `test`, `expect`, `runTests`).

## What Was Done

### Problem

roblox-ts compiles TypeScript → Luau. The compiled output uses `TS.import(script, script.Parent.Parent, "module")` which walks a Roblox Instance tree, then `require()`s ModuleScripts. Lune has no Instance tree or Roblox-style `require` — so tests can't run natively.

### Solution: Virtual Instance Tree + Real RuntimeLib

**Files:**

| File                                | Purpose                                                                                              |
| ----------------------------------- | ---------------------------------------------------------------------------------------------------- |
| `runner/cli.luau`                   | CLI entry point — `lune run cli.luau <project-dir>`                                                  |
| `runner/test-runner.luau`           | Reads `tsconfig.json` → `outDir` + `typeRoots`, discovers tests, builds virtual tree, runs all tests |
| `runner/integration/instance.luau`  | Virtual Instance tree (`Folder`, `ModuleScript`) + `customRequire` + `loadRuntimeLib`                |
| `runner/integration/services.luau`  | Mock Roblox services: `HttpService`, `RunService`, `DateTime`, `task`, `tick`                        |
| `runner/integration/RuntimeLib.lua` | Bundled roblox-ts runtime — provides `TS.import`, `TS.getModule`, `TS.instanceof`, etc.              |
| `runner/integration/Promise.lua`    | Bundled Promise library (used by RuntimeLib)                                                         |

### Key Technical Decisions

1. **Uses the real `RuntimeLib.lua`** — loaded via `customRequire` with injected environment (`game`, `script`, `_G`, etc.). No hand-written TS runtime.

2. **`setfenv` + `getfenv(0)` fallback** — `luau.load` is loadstring-style (no `environment` option). `setfenv(fn, setmetatable(env, { __index = getfenv(0) }))` injects custom env while preserving standard globals.

3. **`__index` child lookup** — Roblox `instance.Name` resolves children. Our Instance `__index` checks class methods first, then falls back to `FindFirstChild`.

4. **`init.lua`/`init.luau` detection** — directories with `init.*` are treated as ModuleScripts (roblox-ts package convention). Sibling `.luau`/`.lua` files become child ModuleScripts.

5. **`typeRoots`-based package mounting** — reads `typeRoots` from `tsconfig.json` and mounts packages into the virtual tree so `TS.getModule` can resolve `@rbxts/*` imports.

6. **Module cache reset between test files** — `instanceLib.resetCache()` prevents state leaking.

### How It Works

1. Parse `tsconfig.json` → `outDir` + `typeRoots`
2. Build virtual Instance tree from `outDir`
3. Mount `typeRoots` packages (e.g. `node_modules/@rbxts/*`) into the tree
4. Load real `RuntimeLib.lua` via `customRequire` → get `TS` table
5. Set shared environment (`game`, `print`, `task`, etc.) via `setEnv()`
6. For each test file: set `_G[script] = TS`, load with `luau.load` + `setfenv`
7. Test framework (`test.ts`) checks `_G.test_env` — only registers/runs tests when active

### Test Output

```
[runner] Found 4 test file(s):
  • tests/math.test.luau
  • tests/services.test.luau
  • tests/state.test.luau
  • tests/utils.test.luau
[runner] Mounted typeRoot: node_modules/@rbxts (4 packages)

  math.test:     10 passed, 0 failed
  services.test:  6 passed, 0 failed  (@rbxts/services)
  state.test:     4 passed, 0 failed  (@rbxts/state-management)
  utils.test:     9 passed, 0 failed

Test files: 4 passed, 0 failed out of 4
```

### Usage

```bash
# Build the roblox-ts package first
cd package && npx rbxtsc

# Run tests
cd runner && lune run cli.luau ../package
```
