-- js: evaluate JavaScript from LuaJIT, on whichever engine the package was built with.
--
--   local js = require("js")
--   local ctx = js.new()
--   local result, err = ctx:eval("1 + 2")   -- "3"
--   ctx:close()
--
-- The engine is chosen by a feature flag (`quickjs`, the only one for now) and bound in
-- `js.raw.<engine>`; this module is the same whichever it is. `eval` runs a global script and its
-- pending promise jobs, so a `.then` callback has run by the time the next eval starts. A
-- JavaScript exception yields nil plus its message and stack; Lua errors are kept for misuse, such
-- as evaluating after close.

---@class js.Options
---@field memoryLimit integer? # Bytes; 0 or nil keeps the engine's default
---@field stackSize integer? # Bytes; 0 or nil keeps the engine's default

--- What an engine binding in `js.raw.<engine>` provides.
---@class js.raw
---@field name string
---@field version string
---@field open fun(opts: js.Options): any # A runtime and context handle; raises when it cannot
---@field eval fun(handle: any, code: string, filename: string): string?, string?
---@field close fun(handle: any)

local ENGINES = { "quickjs" }

---@type js.raw?
local raw
for _, name in ipairs(ENGINES) do
	local module = "js.raw." .. name
	local ok, loaded = pcall(require, module)
	if ok then
		raw = loaded --[[@as js.raw]]
		break
	end
	-- An engine that is not built is skipped; one that is built but fails to load is an error.
	if not tostring(loaded):find("module '" .. module .. "' not found", 1, true) then error(loaded, 0) end
end
if raw == nil then error("js: no engine is built; enable one of the features " .. table.concat(ENGINES, ", "), 0) end
---@cast raw js.raw

---@class js
---@field engine string # The engine's name, e.g. "quickjs"
---@field version string # The engine's version
local js = { engine = raw.name, version = raw.version }

---@class js.Context
---@field _handle any # nil once closed
local Context = {}
Context.__index = Context

--- Creates a JavaScript runtime and context.
---@param opts js.Options?
---@return js.Context
function js.new(opts)
	return setmetatable({ _handle = raw.open(opts or {}) }, Context)
end

--- Evaluates `code` as a global script, then runs its pending promise jobs.
---@param code string
---@param filename string? # Source name used in stacks; "<eval>" by default
---@return string? result # String() of the completion value
---@return string? err # "<exception>\n<stack>" when the script throws
function Context:eval(code, filename)
	if self._handle == nil then error("js: eval on a closed context", 2) end
	return raw.eval(self._handle, code, filename or "<eval>")
end

--- Releases the runtime. Safe to call more than once.
function Context:close()
	if self._handle == nil then return end
	local handle = self._handle
	self._handle = nil
	raw.close(handle)
end

return js
