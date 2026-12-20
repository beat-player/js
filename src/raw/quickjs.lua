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

local here = debug.getinfo(1, "S").source:sub(2):match("(.*[/\\])")
local ext = jit.os == "Windows" and "dll" or (jit.os == "OSX" and "dylib" or "so")
-- From a directory the library sits beside this file. In a bundle the module has no directory, and
-- the bundle has written its native libraries out and put them on package.cpath; in an APK neither
-- applies, and the loader finds the library by name in the app's native library directory.
local file = here ~= nil and here .. "libquickjs." .. ext
	or package.searchpath("js.raw.libquickjs", package.cpath)
	or "libquickjs." .. ext
local lib = ffi.load(file)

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
