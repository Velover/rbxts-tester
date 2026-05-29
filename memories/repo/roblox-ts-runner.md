# roblox-ts Runner Notes

## Promise in roblox-ts

- `new Promise(...)` compiles to `TS.Promise.new(...)` where `TS = _G[script]`
- Promise is NOT a standalone global — it's a field on the RuntimeLib TS table
- `.then()` compiles to `:andThen()` in Luau
- `Promise.all([...])` compiles to `TS.Promise.all({ ... })`

## roblox-ts Type Workarounds

- `as never` casts bypass the compiler's `any` restriction (preferred over `as any`)
- `TS` is a reserved compiler identifier — can't use it as a variable name
- `_G[script]` works at runtime but is hard to type — use `as never` or `as unknown as Record<string, unknown>`

## Instance \_\_newindex / Reparenting

- `__newindex` only fires when the key does NOT exist in the raw table
- Use a separate `parents` table (not rawset) for Parent storage to ensure \_\_newindex always fires
- `AddChild` and `RemoveChild` must update the `parents` table, not rawset

## Package Mounting

- **Lazy detection**: no longer reads `typeRoots`/`rootDir` from tsconfig. Just checks `node_modules/@rbxts` in project dir.
- Packages with root `init.luau` (e.g. charm, services) → ModuleScript
- Packages with `out/init.luau` (e.g. api-dump-fetcher, zlib, base64) → **Folder** with `out` as child **ModuleScript**. Compiled code does `TS.getModule(script, "@rbxts", "zlib").out` — expects `.out` child.
- Subdirectories inside packages may also have `init.luau` (e.g. `charm/src/`) — recursively handle

## `@rbxts/services` lazy metatable

- `@rbxts/services/init.lua` is: `setmetatable({}, {__index = function(self, name) self[name] = game:GetService(name) return self[name] end})`
- First access to `.HttpService` triggers `__index` → `game:GetService("HttpService")` → our `servicesLib.HttpService` table
- The result is cached on the lazy table: `self["HttpService"] = service`
- **Problem**: if `game` object is rebuilt (e.g. by `resetCache`), the cached reference becomes stale. The lazy table still holds the OLD `HttpService`.

## Mock/override architecture (RESOLVED)

- `_G` in `services.luau` (loaded via Lune native require) = Lune's global `_G`
- `_G` in test files (loaded via `customRequire` + `setfenv`) = `sharedG`
- They are **different tables**. `_G._mock*` patterns don't work across this boundary.
- **Workaround**: For packages that use HttpService (like api-dump-fetcher), simplify the compiled Luau to remove HTTP calls and just test the dependency chain (e.g. base64 + zlib roundtrip).
- Direct mutation of `HttpService.GetAsync` doesn't survive because the function pointer changes between module load time and test execution time (likely due to game object rebuild).
- Possible fix: mock at `@lune/net` level, or don't rebuild game between test files.

## api-dump-fetcher test status

- **6/7 tests pass**: dependency chain resolves, exports exist, constants correct
- **1 failure**: `GetApiDumpVersion` mock not taking effect (returns real HTTP response)
- `api-dump-fetcher/out/init.luau` was modified to remove `assert(plugin ~= nil)` for Lune compat
