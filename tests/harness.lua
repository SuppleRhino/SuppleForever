-- Tiny test harness for Lua 5.1 (no dependencies).

local Harness = {}

function Harness.New()
	local T = {
		passed = 0,
		failed = 0,
		failures = {},
		currentSuite = "",
	}

	function T.suite(name)
		T.currentSuite = name
		if T.passed + T.failed > 0 then
			io.write("\n")
		end
		io.write("== " .. name .. " ==\n")
	end

	function T.test(name, fn)
		local label = T.currentSuite ~= "" and (T.currentSuite .. " :: " .. name) or name
		local ok, err = xpcall(fn, function(message)
			return tostring(message) .. "\n" .. debug.traceback("", 2)
		end)
		if ok then
			T.passed = T.passed + 1
			io.write(".")
		else
			T.failed = T.failed + 1
			T.failures[#T.failures + 1] = { name = label, err = err }
			io.write("F")
		end
		io.flush()
	end

	local function fail(message, level)
		error(message or "assertion failed", (level or 1) + 2)
	end
	T.fail = fail

	function T.isTrue(value, message)
		if not value then
			fail(message or ("expected truthy value, got " .. tostring(value)))
		end
	end

	function T.isFalse(value, message)
		if value then
			fail(message or ("expected falsy value, got " .. tostring(value)))
		end
	end

	function T.isNil(value, message)
		if value ~= nil then
			fail(message or ("expected nil, got " .. tostring(value)))
		end
	end

	function T.equal(actual, expected, message)
		if actual ~= expected then
			fail((message or "values differ") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
		end
	end

	function T.deepEqual(actual, expected, message)
		local function render(value, depth)
			depth = depth or 0
			if type(value) ~= "table" then
				return type(value) == "string" and string.format("%q", value) or tostring(value)
			end
			if depth > 4 then
				return "{...}"
			end
			local parts = {}
			local keys = {}
			for key in pairs(value) do
				keys[#keys + 1] = key
			end
			table.sort(keys, function(a, b)
				return tostring(a) < tostring(b)
			end)
			for _, key in ipairs(keys) do
				parts[#parts + 1] = tostring(key) .. "=" .. render(value[key], depth + 1)
			end
			return "{" .. table.concat(parts, ", ") .. "}"
		end
		local function same(a, b, depth)
			if type(a) ~= type(b) then
				return false
			end
			if type(a) ~= "table" then
				return a == b
			end
			if depth > 6 then
				return true
			end
			for key, value in pairs(a) do
				if not same(value, b[key], depth + 1) then
					return false
				end
			end
			for key in pairs(b) do
				if a[key] == nil then
					return false
				end
			end
			return true
		end
		if not same(actual, expected, 0) then
			fail((message or "tables differ") .. "\n  expected: " .. render(expected) .. "\n  actual:   " .. render(actual))
		end
	end

	function T.contains(haystack, needle, message)
		if type(haystack) ~= "string" or not string.find(haystack, needle, 1, true) then
			fail((message or "missing substring") .. ": expected " .. tostring(haystack) .. " to contain " .. tostring(needle))
		end
	end

	return T
end

function Harness.Finish(T)
	io.write("\n")
	for _, failure in ipairs(T.failures) do
		io.write("\nFAIL: " .. failure.name .. "\n" .. failure.err .. "\n")
	end
	io.write(string.format("\n%d passed, %d failed\n", T.passed, T.failed))
	return T.failed == 0
end

return Harness
