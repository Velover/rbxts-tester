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
| `runner/tests/test-instance.luau`   | Standalone Luau tests for Instance reparenting, **newindex, **index                                  |
| `runner/tests/test-promise.luau`    | Standalone Luau tests for Promise.lua library directly                                               |

### Key Technical Decisions

1. **Uses the real `RuntimeLib.lua`** — loaded via `customRequire` with injected environment (`game`, `script`, `_G`, etc.). No hand-written TS runtime.

2. **`setfenv` + `getfenv(0)` fallback** — `luau.load` is loadstring-style (no `environment` option). `setfenv(fn, setmetatable(env, { __index = getfenv(0) }))` injects custom env while preserving standard globals.

3. **`__index` child lookup** — Roblox `instance.Name` resolves children. Our Instance `__index` checks class methods first, then falls back to `FindFirstChild`.

4. **`__newindex` reparenting** — Setting `instance.Parent = newParent` automatically removes the child from its old parent and adds it to the new one. Uses a separate `parents` table (not the raw table) so `__newindex` always fires.

5. **`init.lua`/`init.luau` detection** — directories with `init.*` are treated as ModuleScripts (roblox-ts package convention). Sibling `.luau`/`.lua` files become child ModuleScripts. Recursively handles nested init-based subdirectories (e.g. `charm/src/`).

6. **`typeRoots`-based package mounting** — reads `typeRoots` from `tsconfig.json` and mounts packages into the virtual tree so `TS.getModule` can resolve `@rbxts/*` imports.

7. **Module cache reset between test files** — `instanceLib.resetCache()` prevents state leaking.

8. **roblox-ts `Promise` is on the TS runtime** — `new Promise(...)` compiles to `TS.Promise.new(...)` where `TS = _G[script]`. Promise is not a standalone global; it's a field of the RuntimeLib table.

9. **roblox-ts type workarounds** — `as never` casts bypass the compiler's `any` restriction. `TS` is a reserved identifier and can't be used as a variable name.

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
[runner] Found 6 test file(s):
  • tests/charm.test.luau
  • tests/math.test.luau
  • tests/promise.test.luau
  • tests/services.test.luau
  • tests/state.test.luau
  • tests/utils.test.luau
[runner] Mounted typeRoot: node_modules/@rbxts (5 packages)

  charm.test:    13 passed, 0 failed  (@rbxts/charm — atom, computed, subscribe, batch)
  math.test:     10 passed, 0 failed
  promise.test:  11 passed, 0 failed  (Promise via TS.Promise — new, resolve, reject, all, chaining)
  services.test:  6 passed, 0 failed  (@rbxts/services)
  state.test:     4 passed, 0 failed  (@rbxts/state-management)
  utils.test:     9 passed, 0 failed

Test files: 6 passed, 0 failed out of 6 (53 tests total)
```

### Standalone Luau Tests

Additional tests for Lune-side Instance and Promise behavior (not via roblox-ts):

```
runner/tests/test-instance.luau   — 20 tests (reparenting, __newindex, __index, GetChildren, RemoveChild)
runner/tests/test-promise.luau    — 13 tests (Promise.lua directly — new, resolve, reject, all, chaining)
```

### Usage

```bash
# Build the roblox-ts package first
cd package && npx rbxtsc

# Run tests
cd runner && lune run cli.luau ../package
```
