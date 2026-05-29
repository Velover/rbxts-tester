# roblox-ts Lune Test Runner

## Packages

### `@rbxts/tester` — Test Framework (npm package)

A jest-like test framework for roblox-ts. Import `test`, `expect`, `testInit`, `runTests` and write tests in TypeScript that compile to Luau.

```typescript
import { test, expect, testInit, runTests } from "@rbxts/tester";
import { add } from "../math";

testInit(() => print("Setting up..."));

test("add: positive numbers", () => {
  expect(add(2, 3)).toBe(5);
});

runTests();
```

**Location:** `rbxts-tester-pkg/` — publishable roblox-ts package.

### `rbxts-tester` — CLI Runner (npm package)

Bundles Lune binaries for all platforms + the runner scripts. Run tests with:

```bash
npx rbxts-tester .
```

**Location:** `rbxts-tester/` — includes Lune v0.10.4 binaries for linux/macos/windows (x86_64 + aarch64).

---

## Architecture

### Problem

roblox-ts compiles TypeScript → Luau. The compiled output uses `TS.import(script, script.Parent.Parent, "module")` which walks a Roblox Instance tree, then `require()`s ModuleScripts. Lune has no Instance tree or Roblox-style `require` — so tests can't run natively.

### Solution: Virtual Instance Tree + Real RuntimeLib

**Files:**

| File                                | Purpose                                                                                             |
| ----------------------------------- | --------------------------------------------------------------------------------------------------- |
| `runner/cli.luau`                   | CLI entry point — `lune run cli.luau <project-dir>`                                                 |
| `runner/test-runner.luau`           | Reads `tsconfig.json` → `outDir`, discovers tests, builds virtual tree, mounts packages, runs tests |
| `runner/integration/instance.luau`  | Virtual Instance tree + signals + `customRequire` + `loadRuntimeLib`                                |
| `runner/integration/services.luau`  | Mock Roblox services: `HttpService`, `RunService`, `DateTime`, `task`, `tick`                       |
| `runner/integration/RuntimeLib.lua` | Bundled roblox-ts runtime — provides `TS.import`, `TS.getModule`, `TS.instanceof`, etc.             |
| `runner/integration/Promise.lua`    | Bundled Promise library (used by RuntimeLib)                                                        |
| `runner/tests/test-instance.luau`   | Standalone Luau tests for Instance reparenting, **newindex, **index                                 |
| `runner/tests/test-promise.luau`    | Standalone Luau tests for Promise.lua library directly                                              |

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
7. Test framework (`@rbxts/tester`) checks `_G.test_env` — only registers/runs tests when active

### Instance API

Full virtual Instance with:

**Properties:** `Name`, `ClassName`, `Parent`, `Archivable`

**Methods:**

- `FindFirstChild`, `FindFirstChildOfClass`, `FindFirstChildWhichIsA` (with `recursive` support)
- `FindFirstAncestor`, `FindFirstAncestorOfClass`, `FindFirstAncestorWhichIsA`
- `GetChildren`, `GetDescendants`, `GetFullName`
- `Clone`, `Destroy`, `ClearAllChildren`
- `IsA`, `IsAncestorOf`, `IsDescendantOf`, `WaitForChild`
- `AddTag`, `RemoveTag`, `HasTag`, `GetTags`
- `GetAttribute`, `SetAttribute`, `GetAttributes`

**RBXScriptSignal / RBXScriptConnection:**

- `signal:Connect(callback)` → returns `RBXScriptConnection`
- `signal:Wait()` → yields until fired
- `signal:Once(callback)` → auto-disconnects after first fire
- `connection:Disconnect()`
- Events: `ChildAdded`, `ChildRemoved`, `AncestryChanged`, `DescendantAdded`, `DescendantRemoving`, `Destroying`

### Test Output

```
[runner] Found 6 test file(s):
  • tests/charm.test.luau
  • tests/math.test.luau
  • tests/promise.test.luau
  • tests/services.test.luau
  • tests/state.test.luau
  • tests/utils.test.luau
[runner] Mounted node_modules/@rbxts (9 packages)

  charm.test:    13 passed, 0 failed
  math.test:     10 passed, 0 failed
  promise.test:  11 passed, 0 failed
  services.test:  6 passed, 0 failed
  state.test:     4 passed, 0 failed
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
# Install the CLI globally
npm install -g rbxts-tester

# Or use npx
npx rbxts-tester .

# Run tests in a specific project
npx rbxts-tester ./path/to/roblox-ts-project
```

For package authors, add `@rbxts/tester` as a dev dependency:

```bash
npm install -D @rbxts/tester
```

---

## TODO / Open Issues

### 🟢 Potential improvements

- Watch mode (re-run on file change)
- Test coverage reporting
- Async/Promise test support improvements
- Support for more complex package structures (scoped packages, workspaces)
- Publish `@rbxts/tester` and `rbxts-tester` to npm
