module("luci.controller.reachability_card", package.seeall)

local CACHE = "/tmp/reachability.json"
local CHECK = "/usr/bin/reachability-check"
local DEFAULT_INTERVAL = 300
local MAX_SITES = 20
local sys = require "luci.sys"
local dispatcher = require "luci.dispatcher"

local DEFAULTS = {
	{ name = "百度", short = "百", url = "https://www.baidu.com" },
	{ name = "腾讯", short = "腾", url = "https://www.qq.com" },
	{ name = "阿里云", short = "阿", url = "https://www.aliyun.com" },
	{ name = "微软", short = "微", url = "https://www.microsoft.com" },
	{ name = "苹果", short = "苹", url = "https://www.apple.com" },
	{ name = "谷歌", short = "G", url = "https://www.google.com" },
	{ name = "维基百科", short = "W", url = "https://zh.wikipedia.org" },
	{ name = "GitHub", short = "GH", url = "https://github.com" },
	{ name = "OpenAI", short = "AI", url = "https://api.openai.com" },
	{ name = "YouTube", short = "YT", url = "https://www.youtube.com" }
}

local function uci_cursor()
	return require("luci.model.uci").cursor()
end

local function interval()
	local uci = uci_cursor()
	local value = tonumber(uci:get("reachability", "config", "interval")) or DEFAULT_INTERVAL

	if value < 0 then
		return 0
	end
	if value > 604800 then
		return 604800
	end
	return value
end

local function trigger()
	os.execute(CHECK .. " >/dev/null 2>&1 &")
end

local function current_generation()
	local generation = sys.exec(CHECK .. " --generation 2>/dev/null") or ""
	return generation:match("^%s*([%x]+)%s*$")
end

local function origin_valid()
	local host = luci.http.getenv("HTTP_HOST") or ""
	if host == "" then return false end
	local origin = luci.http.getenv("HTTP_ORIGIN")
	if origin and origin ~= "" then
		return origin:match("^https?://(.+)$") == host
	end
	local referer = luci.http.getenv("HTTP_REFERER") or ""
	return referer:match("^https?://([^/]+)") == host
end

local function require_post()
	local ctx = dispatcher.context
	if not ctx or ctx.authuser ~= "root" then
		luci.http.status(403, "Forbidden")
		return false
	end
	if luci.http.getenv("REQUEST_METHOD") ~= "POST" then
		luci.http.status(405, "Method Not Allowed")
		luci.http.header("Allow", "POST")
		return false
	end
	-- The card runtime sends no token (uhttpd does not forward custom
	-- headers), so when no token is supplied validate Origin/Referer plus the
	-- SameSite session cookie instead.
	local token = luci.http.getenv("HTTP_X_CSRF_TOKEN")
		or luci.http.getenv("HTTP_X-CSRF-TOKEN")
		or luci.http.formvalue("token", true)
	if token ~= nil then
		local expected = dispatcher.context and dispatcher.context.authtoken
		if type(expected) ~= "string" or expected == "" or token ~= expected then
			luci.http.status(403, "Forbidden")
			luci.http.prepare_content("application/json")
			luci.http.write_json({ error = "csrf" })
			return false
		end
	elseif not origin_valid() then
		luci.http.status(403, "Forbidden")
		luci.http.prepare_content("application/json")
		luci.http.write_json({ error = "csrf" })
		return false
	end
	return true
end

local function read_sites()
	local uci = uci_cursor()
	local sites = {}
	local configured = uci:get("reachability", "config", "configured")

	if configured == nil then
		for _, site in ipairs(DEFAULTS) do
			sites[#sites + 1] = {
				id = "default" .. #sites,
				name = site.name,
				short = site.short,
				url = site.url
			}
		end
		return sites
	end

	uci:foreach("reachability", "site", function(section)
		sites[#sites + 1] = {
			id = section[".name"],
			name = section.name or "",
			short = section.short or "",
			url = section.url or ""
		}
	end)

	return sites
end

local function valid_name(value)
	return type(value) == "string"
		and #value >= 1
		and #value <= 64
		and not value:find("[%c\"\\|]")
end

local function valid_url(value)
	return type(value) == "string"
		and #value >= 8
		and #value <= 512
		and value:match("^https?://") ~= nil
		and not value:find("[%s\"'\\|]")
end

local function write_sites(sites)
	local uci = uci_cursor()
	local old = {}

	uci:foreach("reachability", "site", function(section)
		old[#old + 1] = section[".name"]
	end)

	for _, section in ipairs(old) do
		uci:delete("reachability", section)
	end

	if uci:get("reachability", "config") == nil then
		uci:set("reachability", "config", "reachability")
	end
	uci:set("reachability", "config", "configured", "1")

	for index, site in ipairs(sites) do
		local section = "site" .. index
		uci:set("reachability", section, "site")
		uci:set("reachability", section, "name", site.name)
		uci:set("reachability", section, "short", site.short)
		uci:set("reachability", section, "url", site.url)
	end

	uci:commit("reachability")
end

local function write_interval(value)
	local uci = uci_cursor()

	if uci:get("reachability", "config") == nil then
		uci:set("reachability", "config", "reachability")
	end
	uci:set("reachability", "config", "configured", "1")
	uci:set("reachability", "config", "interval", tostring(value))
	uci:commit("reachability")
end

local function parse_sites()
	local jsonc = require("luci.jsonc")
	local request = jsonc.parse(luci.http.content() or "")

	if type(request) ~= "table" or type(request.sites) ~= "table" then
		return nil, nil, "无效的站点列表"
	end

	local interval_value = tonumber(request.interval)
	if interval_value ~= nil and (interval_value < 0 or interval_value > 604800) then
		return nil, nil, "自动刷新间隔必须在 0 到 604800 秒之间（0 表示关闭）"
	end

	local sites = {}
	for _, site in ipairs(request.sites) do
		if type(site) ~= "table" then
			return nil, nil, "站点格式无效"
		end

		local name = type(site.name) == "string" and site.name:match("^%s*(.-)%s*$") or ""
		local url = type(site.url) == "string" and site.url:match("^%s*(.-)%s*$") or ""
		local short = type(site.short) == "string" and site.short:match("^%s*(.-)%s*$") or ""

		if not valid_name(name) then
			return nil, nil, "站点名称不能为空，且不能包含引号、反斜杠或竖线"
		end
		if not valid_url(url) then
			return nil, nil, "站点地址必须以 http:// 或 https:// 开头，且不能包含空格"
		end
		if #short > 12 or short:find("[%c\"\\|]") then
			return nil, nil, "站点简称过长或包含非法字符"
		end

		sites[#sites + 1] = {
			name = name,
			short = short ~= "" and short or name:sub(1, 3),
			url = url
		}
	end

	if #sites < 1 or #sites > MAX_SITES then
		return nil, nil, "站点数量必须在 1 到 " .. MAX_SITES .. " 之间"
	end

	return sites, interval_value, nil
end

function index()
	entry({"admin", "services", "reachability", "card"}, call("summary"), nil).leaf = true
	entry({"admin", "services", "reachability", "card", "summary"}, call("summary"), nil).leaf = true
	entry({"admin", "services", "reachability", "card", "sites"}, call("sites"), nil).leaf = true
	entry({"admin", "services", "reachability", "card", "reset"}, call("reset"), nil).leaf = true
	entry({"admin", "services", "reachability", "card", "refresh"}, call("refresh"), nil).leaf = true
end

-- Live connection statistics from conntrack, computed per summary request.
-- The card polls every 5s; parsing nf_conntrack (capped) is cheap compared
-- to a probe round. Counts original-direction destinations for the top list.
local function conn_stats()
	local stats = { total = 0, tcp = 0, udp = 0, established = 0, top = {} }
	local handle = io.open("/proc/net/nf_conntrack", "r")
	if not handle then
		return stats
	end
	local dst_counts = {}
	local lines = 0
	for line in handle:lines() do
		lines = lines + 1
		if lines > 200000 then break end
		stats.total = stats.total + 1
		if line:find(" tcp ", 1, true) then
			stats.tcp = stats.tcp + 1
		elseif line:find(" udp ", 1, true) then
			stats.udp = stats.udp + 1
		end
		if line:find("ESTABLISHED", 1, true) then
			stats.established = stats.established + 1
		end
		local dst = line:match("dst=([0-9a-fA-F%.:]+)")
		-- Loopback destinations dominate the raw counts and say nothing
		-- about the network; keep them in totals but out of the top list.
		if dst and dst ~= "127.0.0.1" and dst ~= "::1"
			and not dst:match("^0*:0*:0*:0*:0*:0*:0*:0*1$") then
			dst_counts[dst] = (dst_counts[dst] or 0) + 1
		end
	end
	handle:close()

	local ranked = {}
	for ip, count in pairs(dst_counts) do
		ranked[#ranked + 1] = { ip = ip, count = count }
	end
	table.sort(ranked, function(a, b)
		if a.count ~= b.count then return a.count > b.count end
		return a.ip < b.ip
	end)
	for i = 1, math.min(#ranked, 8) do
		stats.top[#stats.top + 1] = ranked[i]
	end
	return stats
end

function summary()
	local raw = nil
	local handle = io.open(CACHE, "r")

	if handle then
		raw = handle:read("*a")
		handle:close()
	end

	local checked = raw and tonumber(raw:match('"checkedAt":(%d+)')) or 0
	local cached_generation = raw and raw:match('"generation"%s*:%s*"([^"]+)"') or nil
	local generation = current_generation()
	local stale_generation = generation ~= nil and cached_generation ~= generation
	local now = os.time()

	local current_interval = interval()
	if current_interval > 0 and (stale_generation or checked == 0 or now - checked > current_interval) then
		trigger()
	end

	local payload = nil
	if raw and not stale_generation then
		local ok, decoded = pcall(require("luci.jsonc").parse, raw)
		if ok and type(decoded) == "table" then
			payload = decoded
		end
	end
	if not payload then
		payload = { checkedAt = 0, interval = current_interval, sites = {} }
	end
	payload.connections = conn_stats()

	luci.http.prepare_content("application/json")
	luci.http.write_json(payload)
end

function sites()
	if luci.http.getenv("REQUEST_METHOD") == "POST" then
		if not require_post() then
			return
		end
		local sites, interval_value, error_message = parse_sites()
		if not sites then
			luci.http.status(400, "Bad Request")
			luci.http.prepare_content("application/json")
			luci.http.write_json({ error = error_message })
			return
		end

		write_sites(sites)
		if interval_value ~= nil then
			write_interval(interval_value)
		end
		os.remove(CACHE)
		trigger()
		luci.http.prepare_content("application/json")
		luci.http.write_json({ sites = read_sites(), interval = interval() })
		return
	end

	luci.http.prepare_content("application/json")
	luci.http.write_json({ sites = read_sites(), interval = interval() })
end

function reset()
	if not require_post() then
		return
	end

	write_sites(DEFAULTS)
	write_interval(DEFAULT_INTERVAL)
	os.remove(CACHE)
	trigger()
	luci.http.prepare_content("application/json")
	luci.http.write_json({ sites = read_sites(), interval = interval() })
end

function refresh()
	if not require_post() then
		return
	end

	os.remove(CACHE)
	trigger()
	luci.http.prepare_content("application/json")
	luci.http.write_json({ ok = true, interval = interval() })
end
