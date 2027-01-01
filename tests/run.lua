-- SuppleCrafter test runner. Run from the repository root:
--   lua5.1.exe tests\run.lua
-- Pass a file name to run only one test file, e.g. tests\run.lua test_core.lua

local scriptPath = (arg and arg[0]) or "tests/run.lua"
local testDir = scriptPath:match("^(.*)[/\\][^/\\]+$") or "."
local rootDir = testDir .. "/.."

local harness = assert(loadfile(testDir .. "/harness.lua"))()
local T = harness.New()

local explicitFile = arg and arg[1]
local testFiles = { "test_core.lua", "test_ui_smoke.lua", "test_talents_core.lua", "test_talents_ui.lua", "test_quest_sparkles_core.lua", "test_quest_sparkles_ui.lua", "test_bag_markers_core.lua", "test_bag_markers_ui.lua", "test_quick_actions.lua", "test_options.lua", "test_bridge.lua" }
if explicitFile then
	testFiles = { explicitFile }
end

for _, fileName in ipairs(testFiles) do
	local path = testDir .. "/" .. fileName
	local chunk, loadError = loadfile(path)
	if not chunk then
		if explicitFile then
			-- An explicitly named file must exist; a typo should not pass silently.
			T.suite(fileName)
			T.test("loads", function()
				error(loadError, 0)
			end)
		else
			print("SKIP " .. fileName .. " (not present yet)")
		end
	else
		local ok, runError = xpcall(function()
			chunk(T, rootDir)
		end, debug.traceback)
		if not ok then
			T.suite(fileName)
			T.test("runs without crashing the runner", function()
				error(runError, 0)
			end)
		end
	end
end

local ok = harness.Finish(T)
if not ok then
	os.exit(1)
end
