# js

Bindings to common JavaScript engines for LuaJIT.

## Backends

You must choose a backend via enabling the feature flag for this library.

- [x] QuickJS (`quickjs`, default)

## Example

```lua
local js = require("js")

local ctx = js.new()

local result, err = ctx:eval("throw new Error('boom')")
assert(result == nil)
assert(err and err:find("boom", 1, true))
```
