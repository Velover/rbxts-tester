# Lune → Lute Migration Notes

## Key Differences

- `@lune/*` modules → `@lute/*` (low-level) or `@std/*` (high-level)
- `luau.load(source, opts)` → `luau.load(bytecode, chunkname, env?)` — must `luau.compile` first, then load bytecode
- No `injectGlobals` option — when providing an env, ALL builtins must be included
- No `@lute/serde` — use manual JSON encoding
- `@lute/time.now()` returns `instant` userdata, not a number — use `os.time()` for timestamps
- No built-in `warn` function — must mock it
- `@lute/fs` uses `open/read/write/close` pattern, not `readFile/writeFile`
- `@lute/net.client.request()` instead of `@lune/net.request()`

## Runner Architecture

- `runner/runner_lute.luau` replaces `runner/runner_lune.luau`
- Instance tree mocks Roblox Instance hierarchy for roblox-ts imports
- `customRequire` handles both string paths (native lute require) and Instance table args
- `@lune/*` compat shim maps old lune module paths to lute equivalents
- `sharedG` must be defined before `getModuleEnv` / `loadRuntimeLib` / `customRequire`

## roblox-ts Import Resolution

- Compiled code uses `local TS = _G[script]` and `TS.import(script, parent, "moduleName")`
- `_G` must be shared across all loaded modules via module env
- Instance `__index` metamethod needed for `script.Parent.Promise` style access
- `pcall` in roblox-ts compiles as `{ pcall(...) }` — use destructuring `const [ok] = pcall(...)`
- **`process.args[1]` is the script path itself** in lute — user args start at index 2. Skipping index 1 prevents recursive self-invocation.

## Integration Modules (`runner/integration/`)

Services and mocks are separated into individual modules under `runner/integration/`:

- `serde.luau` — JSON encode/decode (replaces @lune/serde)
- `run_service.luau` — Mock Roblox RunService
- `http_service.luau` — Mock Roblox HttpService (depends on net, serde)
- `task_library.luau` — Roblox task/DateTime/tick shims (depends on @lute/task)
- `lune_compat.luau` — Maps `@lune/*` require paths to lute equivalents
- `game_datamodel.luau` — Mock Roblox DataModel (`game` global)

Each module exports an `init(deps)` function that receives dependencies.
