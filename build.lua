-- Builds the JavaScript engine the enabled feature names into `raw/`, next to the Lua module that
-- binds it (`js.raw.<engine>`). Exactly one engine feature must be on; `quickjs` is the default
-- when this package is built from its own directory, and a dependent names it in its
-- `features` list.
--
-- quickjs: QuickJS-ng's amalgam plus `raw/quickjs.c`, a small bridge that owns the runtime and
-- context, evaluates a global script, drains promise jobs and turns exceptions into text. Built
-- into one shared library, `raw/libquickjs.<ext>`: not `raw/quickjs.<ext>`, which lde would take for
-- a native implementation of the `js.raw.quickjs` module when bundling. quickjs-libc is left out
-- (no QJS_BUILD_LIBC).
local build = require("lde-build")

local ENGINES = { "quickjs" }

local enabled = {}
for _, engine in ipairs(ENGINES) do
	if build:feature(engine) then enabled[#enabled + 1] = engine end
end
if #enabled ~= 1 then
	error(
		"js: enable exactly one engine feature (" .. table.concat(ENGINES, ", ") .. "), got " .. (#enabled == 0 and "none" or table.concat(
			enabled,
			", "
		)),
		0
	)
end

local isWindows = jit.os == "Windows"
local isMac = jit.os == "OSX"
local isAndroid = (build.target or ""):find("android", 1, true) ~= nil
local ext = isWindows and "dll" or (isMac and "dylib" or "so")

-- Strip only for a native build. `strip` on PATH is the host's and rejects a cross-compiled
-- object ("Unable to recognise the architecture"); build.target is the target triple, jit.arch
-- the host's.
---@param lib string
local function strip(lib)
	local hostArch = jit.arch == "arm64" and "aarch64" or jit.arch == "x64" and "x86_64" or jit.arch
	local targetArch = (build.target or ""):match("^([^-]+)")
	if isWindows or targetArch ~= hostArch then return end
	build:sh("strip " .. (isMac and "-x" or "--strip-unneeded") .. ' "' .. build.outDir .. "/" .. lib .. '"')
end

-- A full compile takes a while; the finished library is kept per target in the cache lde
-- preserves across rebuilds. `build:copy` does not create missing parents.
if not build:exists(build.cacheDir) then
	if isWindows then
		build:sh('mkdir "' .. build.cacheDir:gsub("/", "\\") .. '"')
	else
		build:sh('mkdir -p "' .. build.cacheDir .. '"')
	end
end

local function buildQuickjs()
	local version = "0.18.0"
	local lib = "raw/libquickjs." .. ext
	-- Sources live in the cache, beside the libraries, so nothing but the library lands in the output.
	local srcDir = build.cacheDir .. "/quickjs-ng-" .. version
	local amalgam = srcDir .. "/quickjs-amalgam.c"
	local zipName = srcDir .. ".zip"
	local srcAbs = build.outDir .. "/" .. srcDir

	local cached = build.cacheDir .. "/quickjs-" .. version .. "-" .. build.target .. "." .. ext
	if not build:exists(cached) then
		if not build:exists(amalgam) then
			build:write(
				zipName,
				build:fetch("https://github.com/quickjs-ng/quickjs/releases/download/v" .. version .. "/quickjs-amalgam.zip")
			)
			local extracted = pcall(function()
				build:extract(zipName, srcDir)
			end)
			if not extracted or not build:exists(amalgam) then
				if isWindows then
					build:sh('if not exist "' .. srcAbs .. '" mkdir "' .. srcAbs:gsub("/", "\\") .. '"')
					build:sh('tar -xf "' .. build.outDir .. "/" .. zipName .. '" -C "' .. srcAbs .. '"')
				else
					build:sh('unzip -o "' .. build.outDir .. "/" .. zipName .. '" -d "' .. srcAbs .. '"')
				end
			end
			build:delete(zipName)
		end

		local args = { "-O2", "-DNDEBUG", "-shared", "-I" .. srcDir, amalgam, "raw/quickjs.c", "-o", lib }
		if not isWindows then
			table.insert(args, 4, "-fPIC")
			args[#args + 1] = "-lm"
		end
		-- Older glibc keeps some of the atomics QuickJS uses in libpthread; Android's libc has them.
		local compiled, err = pcall(function()
			build:cc(args)
		end)
		if not compiled then
			if isWindows or isAndroid then error(err, 0) end
			args[#args + 1] = "-lpthread"
			build:cc(args)
		end

		strip(lib)
		build:copy(lib, cached)
	else
		build:copy(cached, lib)
	end

	-- The bridge is compiled in; its source does not ship.
	build:delete("raw/quickjs.c")
end

if enabled[1] == "quickjs" then buildQuickjs() end
