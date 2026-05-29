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

## Package Mounting (typeRoots)

- Packages with `init.luau` → ModuleScript, not Folder
- Subdirectories inside init.luau packages may also have `init.luau` (e.g. `charm/src/`)
- Must recursively check for init.luau in subdirectories, not just call `buildTree`
