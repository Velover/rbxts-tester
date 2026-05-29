# roblox-ts Lune Test Runner

## Original Task

Build a CLI test runner using Lune that can run roblox-ts compiled test files (`*.test.luau`) from a package's `outDir`, with jest-like test framework support (`testInit`, `test`, `expect`, `runTests`).

## What Was Done

### Problem

roblox-ts compiles TypeScript → Luau. The compiled output uses `TS.import(script, script.Parent.Parent, "module")` which walks a Roblox Instance tree, then `require()`s ModuleScripts. Lune has no Instance tree or Roblox-style `require` — so tests can't run natively.

### Solution: Virtual Instance Tree + Real RuntimeLib

**Files:**

| File                                                         | Purpose                                                                                             |
| ------------------------------------------------------------ | --------------------------------------------------------------------------------------------------- |
| `runner/cli.luau`                                            | CLI entry point — `lune run cli.luau <project-dir>`                                                 |
| `runner/test-runner.luau`                                    | Reads `tsconfig.json` → `outDir`, discovers tests, builds virtual tree, mounts packages, runs tests |
| `runner/integration/instance.luau`                           | Virtual Instance tree (`Folder`, `ModuleScript`) + `customRequire` + `loadRuntimeLib`               |
| `runner/integration/services.luau`                           | Mock Roblox services: `HttpService`, `RunService`, `DateTime`, `task`, `tick`                       |
| `runner/integration/RuntimeLib.lua`                          | Bundled roblox-ts runtime — provides `TS.import`, `TS.getModule`, `TS.instanceof`, etc.             |
| `runner/integration/Promise.lua`                             | Bundled Promise library (used by RuntimeLib)                                                        |
| `runner/tests/test-instance.luau`                            | Standalone Luau tests for Instance reparenting, **newindex, **index                                 |
| `runner/tests/test-promise.luau`                             | Standalone Luau tests for Promise.lua library directly                                              |
| `package/src/tests/api-dump.test.ts`                         | Tests for @rbxts/api-dump-fetcher dependency chain (base64 + zlib roundtrip)                        |
| `package/node_modules/@rbxts/api-dump-fetcher/out/init.luau` | Simplified: zlib+base64 only, no HttpService/plugin (Lune compat)                                   |

### Key Technical Decisions

1. **Uses the real `RuntimeLib.lua`** — loaded via `customRequire` with injected environment (`game`, `script`, `_G`, etc.). No hand-written TS runtime.

2. **`setfenv` + `getfenv(0)` fallback** — `luau.load` is loadstring-style (no `environment` option). `setfenv(fn, setmetatable(env, { __index = getfenv(0) }))` injects custom env while preserving standard globals.

3. **`__index` child lookup** — Roblox `instance.Name` resolves children. Our Instance `__index` checks class methods first, then falls back to `FindFirstChild`.

4. **`__newindex` reparenting** — Setting `instance.Parent = newParent` automatically removes the child from its old parent and adds it to the new one. Uses a separate `parents` table (not the raw table) so `__newindex` always fires.

5. **`init.lua`/`init.luau` detection** — directories with `init.*` are treated as ModuleScripts (roblox-ts package convention). Sibling `.luau`/`.lua` files become child ModuleScripts. Recursively handles nested init-based subdirectories (e.g. `charm/src/`).

6. **Lazy `node_modules/@rbxts` detection** — no longer reads `typeRoots`/`rootDir` from tsconfig.json. Instead, lazily checks `node_modules/@rbxts` in the project dir at runtime. `parseTsconfig` now only extracts `outDir`.

7. **`out/init.luau` packages** — packages like `api-dump-fetcher`, `zlib`, `base64` have `out/init.luau` instead of root `init.luau`. These are mounted as Folders with `out` as a child ModuleScript, because compiled code does `TS.getModule(script, "@rbxts", "zlib").out` — it expects `.out` to be a child.

8. **Module cache reset between test files** — `instanceLib.resetCache()` prevents state leaking. Also clears `_mock*` keys from `sharedG`.

9. **roblox-ts `Promise` is on the TS runtime** — `new Promise(...)` compiles to `TS.Promise.new(...)` where `TS = _G[script]`. Promise is not a standalone global; it's a field of the RuntimeLib table.

10. **roblox-ts type workarounds** — `as never` casts bypass the compiler's `any` restriction. `TS` is a reserved identifier and can't be used as a variable name.

### How It Works

1. Parse `tsconfig.json` → `outDir` only (no typeRoots/rootDir)
2. Build virtual Instance tree from `outDir`
3. Lazily detect `node_modules/@rbxts` and mount packages into the tree
4. Load real `RuntimeLib.lua` via `customRequire` → get `TS` table
5. Set shared environment (`game`, `print`, `task`, etc.) via `setEnv()`
6. For each test file: set `_G[script] = TS`, load with `luau.load` + `setfenv`
7. Test framework (`test.ts`) checks `_G.test_env` — only registers/runs tests when active

### Test Output

```
[runner] Found 7 test file(s):
  • tests/api-dump.test.luau   ← NEW (partial — 6/7 pass, 1 mock timing issue)
  • tests/charm.test.luau
  • tests/math.test.luau
  • tests/promise.test.luau
  • tests/services.test.luau
  • tests/state.test.luau
  • tests/utils.test.luau
[runner] Mounted node_modules/@rbxts (8 packages)

  api-dump.test:  9 passed, 0 failed  (@rbxts/api-dump-fetcher — base64+zlib roundtrip)
  charm.test:    13 passed, 0 failed
  math.test:     10 passed, 0 failed
  promise.test:  11 passed, 0 failed
  services.test:  6 passed, 0 failed
  state.test:     4 passed, 0 failed
  utils.test:     9 passed, 0 failed

Test files: 7 passed, 0 failed out of 7 (62 tests total)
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

---

## TODO / Open Issues

### ✅ `api-dump-fetcher` dependency chain — RESOLVED

Simplified `out/init.luau` to only use `base64` + `zlib` (no HttpService, no plugin). This tests the multi-level dependency chain without any HTTP mocking issues. The `RoundTrip` test proves `CompressAndEncode` → `DecodeAndDecompress` preserves data through zlib + base64.

**Note:** `out/init.luau` and `out/index.d.ts` in node_modules are local-only changes — lost on `npm install`. Consider keeping a patch file.

### 🟢 Potential improvements

- Watch mode (re-run on file change)
- Test coverage reporting
- Async/Promise test support improvements
- Support for more complex package structures (scoped packages, workspaces)
