module("luci.controller.reachability_card", package.seeall)

local CACHE = "/tmp/reachability.json"
local CHECK = "/usr/bin/reachability-check"
local MAX_AGE = 60

function index()
	entry({"admin", "services", "reachability", "card"}, call("summary"), nil).leaf = true
	entry({"admin", "services", "reachability", "card", "summary"}, call("summary"), nil).leaf = true
end

function summary()
	local raw = nil
	local handle = io.open(CACHE, "r")

	if handle then
		raw = handle:read("*a")
		handle:close()
	end

	local checked = raw and tonumber(raw:match('"checkedAt":(%d+)')) or 0
	local now = os.time()

	if checked == 0 or now - checked > MAX_AGE then
		os.execute(CHECK .. " >/dev/null 2>&1 &")
	end

	luci.http.prepare_content("application/json")
	if raw then
		luci.http.write(raw)
	else
		luci.http.write_json({ checkedAt = 0, sites = {} })
	end
end
