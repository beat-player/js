-- The QuickJS-ng engine: binds `raw/libquickjs.<ext>`, which build.lua compiles from the amalgam and
-- `raw/quickjs.c`. `eval` runs a global script and drains its promise jobs before returning.
local ffi = require("ffi")

ffi.cdef([[
	typedef struct qjs_ctx qjs_ctx;

	qjs_ctx *qjs_new(size_t memory_limit, size_t stack_size);
	char *qjs_eval(qjs_ctx *c, const char *code, size_t len, const char *filename, size_t *out_len, int *is_error);
	void qjs_free_string(char *s);
	void qjs_free(qjs_ctx *c);
]])

-- A file on package.cpath, like any module, and a part of the program once that is compiled.
local lib = ffi.load(package.searchpath("js.raw.libquickjs", package.cpath) or "js.raw.libquickjs")

---@type js.raw
local raw = { name = "quickjs", version = "0.18.0" }

---@param opts js.Options
---@return ffi.ptr<qjs_ctx>
function raw.open(opts)
	local ptr = lib.qjs_new(opts.memoryLimit or 0, opts.stackSize or 0)
	if ptr == nil then error("js: quickjs cannot create a runtime and context", 0) end
	return ffi.gc(ptr, lib.qjs_free)
end

---@param handle ffi.ptr<qjs_ctx>
---@param code string
---@param filename string
---@return string? result
---@return string? err
function raw.eval(handle, code, filename)
	local len = ffi.new("size_t[1]")
	local isError = ffi.new("int[1]")
	local buf = lib.qjs_eval(handle, code, #code, filename, len, isError)
	if buf == nil then error("js: quickjs ran out of memory while evaluating", 0) end

	local ok, result = pcall(ffi.string, buf, len[0])
	lib.qjs_free_string(buf)
	if not ok then error(result, 0) end

	if isError[0] ~= 0 then return nil, result end
	return result
end

---@param handle ffi.ptr<qjs_ctx>
function raw.close(handle)
	ffi.gc(handle, nil)
	lib.qjs_free(handle)
end

return raw
