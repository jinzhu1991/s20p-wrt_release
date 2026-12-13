#!/usr/bin/env lua
local source_path = assert(arg[1], "controller path required")
local test_dir = assert(arg[2], "test directory required")
local cache_path = test_dir .. "/reachability.json"

local method = "GET"
local headers = {}
local form = {}
local request_body = ""
local request_table = nil
local response_body = ""
local response_json = nil
local response_status = nil
local response_headers = {}
local triggers = {}
local current_generation = "aaaaaaaaaaaa"
local uci_writes = 0
local commits = 0

local config = {
	config = { configured = "1", interval = "300" },
	sites = {
		{ [".name"] = "site1", name = "Initial", short = "I", url = "https://initial.example" }
	}
}

local cursor = {}
function cursor:get(package_name, section, option)
	if package_name ~= "reachability" then return nil end
	local value = config[section]
	if not value then return nil end
	if option == nil then return "reachability" end
	return value[option]
end
function cursor:foreach(package_name, section_type, callback)
	if package_name ~= "reachability" or section_type ~= "site" then return end
	for _, section in ipairs(config.sites) do callback(section) end
end
function cursor:delete(package_name, section)
	if package_name ~= "reachability" then return end
	for index, value in ipairs(config.sites) do
		if value[".name"] == section then
			table.remove(config.sites, index)
			config[section] = nil
			return
		end
	end
end
function cursor:set(package_name, section, option_or_type, value)
	if package_name ~= "reachability" then return end
	if value == nil then
		if section == "config" then
			config.config = config.config or { [".name"] = "config", [".type"] = option_or_type }
		else
			local created = { [".name"] = section, [".type"] = option_or_type }
			config.sites[#config.sites + 1] = created
			config[section] = created
		end
	else
		if not config[section] then
			local created = { [".name"] = section, [".type"] = "site" }
			config.sites[#config.sites + 1] = created
			config[section] = created
		end
		config[section][option_or_type] = tostring(value)
		uci_writes = uci_writes + 1
	end
end
function cursor:commit(package_name)
	if package_name == "reachability" then commits = commits + 1 end
end

local http = {}
function http.getenv(name)
	if name == "REQUEST_METHOD" then return method end
	return headers[name]
end
function http.formvalue(name, _noparse) return form[name] end
function http.content() return request_body end
function http.prepare_content(_mime) end
function http.write(value) response_body = response_body .. value end
function http.write_json(value)
	response_json = value
	response_body = response_body .. "json"
end
function http.status(value) response_status = value end
function http.header(name, value) response_headers[name] = value end

local sys = {}
function sys.exec(command)
	if command:match("%-%-generation") then return current_generation .. "\n" end
	return ""
end

_G.luci = {
	http = http,
	jsonc = { parse = function() return request_table end },
	sys = sys,
	dispatcher = { context = { authtoken = "test-token" } }
}
package.preload["luci.model.uci"] = function() return { cursor = function() return cursor end } end
package.preload["luci.jsonc"] = function() return luci.jsonc end
package.preload["luci.sys"] = function() return sys end
package.preload["luci.dispatcher"] = function() return luci.dispatcher end

local real_execute = os.execute
os.execute = function(command)
	triggers[#triggers + 1] = command
	return 0
end

local file = assert(io.open(source_path, "r"))
local source = file:read("*a")
file:close()
source = source:gsub('local CACHE = "/tmp/reachability.json"', 'local CACHE = "' .. cache_path .. '"')
assert(loadstring(source, "@" .. source_path))()
local controller = assert(package.loaded["luci.controller.reachability_card"])

local function reset_http(request_method, token, parsed_request)
	method = request_method
	headers = {}
	form = {}
	request_body = ""
	request_table = parsed_request
	response_body = ""
	response_json = nil
	response_status = nil
	response_headers = {}
	if token then headers.HTTP_X_CSRF_TOKEN = token end
end

local function write_cache(raw)
	local handle = assert(io.open(cache_path, "w"))
	handle:write(raw)
	handle:close()
end

reset_http("POST", nil, { sites = { { name = "Bad", url = "https://bad.example" } } })
local writes_before = uci_writes
controller.sites()
assert(response_status == 403 and response_json.error == "csrf")
assert(uci_writes == writes_before)

reset_http("POST", "wrong-token", { sites = { { name = "Bad", url = "https://bad.example" } } })
controller.sites()
assert(response_status == 403 and response_json.error == "csrf")
assert(uci_writes == writes_before)
print("PASS: reachability POST endpoints reject missing and invalid CSRF tokens")

reset_http("POST", "test-token", {
	sites = { { name = "Example", short = "E", url = "https://example.com" } },
	interval = 60
})
controller.sites()
assert(response_status == nil)
assert(config.sites[1].name == "Example")
assert(config.config.interval == "60")
assert(#triggers == 1)
print("PASS: valid CSRF token allows reachability site updates")

reset_http("POST", nil, nil)
controller.reset()
assert(response_status == 403)
reset_http("POST", "test-token", nil)
controller.refresh()
assert(response_status == nil and #triggers == 2)
reset_http("GET", nil, nil)
controller.refresh()
assert(response_status == 405 and response_headers.Allow == "POST")
print("PASS: reset/refresh enforce POST and CSRF validation")

current_generation = "bbbbbbbbbbbb"
write_cache('{"checkedAt":' .. os.time() .. ',"interval":300,"generation":"aaaaaaaaaaaa","sites":[]}')
triggers = {}
reset_http("GET", nil, nil)
controller.summary()
assert(#triggers == 1)
assert(response_json and response_json.checkedAt == 0)
print("PASS: old-generation cache is rejected and refreshed")

local fresh = '{"checkedAt":' .. os.time() .. ',"interval":300,"generation":"bbbbbbbbbbbb","sites":[]}'
write_cache(fresh)
triggers = {}
reset_http("GET", nil, nil)
controller.summary()
assert(#triggers == 0 and response_body == fresh)
print("PASS: current-generation fresh cache is served without another probe")

write_cache('{"checkedAt":' .. os.time() .. ',"interval":300,"sites":[]}')
triggers = {}
reset_http("GET", nil, nil)
controller.summary()
assert(#triggers == 1 and response_json.checkedAt == 0)
print("PASS: legacy cache without a generation is treated as stale")

config.config.interval = "0"
write_cache('{"checkedAt":' .. os.time() .. ',"interval":0,"generation":"aaaaaaaaaaaa","sites":[]}')
triggers = {}
reset_http("GET", nil, nil)
controller.summary()
assert(#triggers == 0 and response_json.checkedAt == 0)
print("PASS: interval=0 still disables automatic probes for stale cache")

os.execute = real_execute
