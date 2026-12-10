module("luci.controller.sysload", package.seeall)

function index()
	entry({"admin", "services", "sysload", "card", "summary"}, call("action_summary")).leaf = true
	entry({"admin", "services", "sysload", "card", "disks"}, call("action_disks")).leaf = true
end

local function require_root_get()
	local http = require "luci.http"
	local ctx = require("luci.dispatcher").context
	if http.getenv("REQUEST_METHOD") ~= "GET" then http.status(405); return false end
	if not ctx.authsession or ctx.authuser ~= "root" then http.status(403); return false end
	return true
end

local function trim(s)
	return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Disk usage for the quickstart system card: df rows for real devices,
-- with the parent disk model from sysfs when available.
function action_disks()
	if not require_root_get() then return end
	local http = require "luci.http"
	local disks = {}
	local handle = io.popen("df -k 2>/dev/null")
	if handle then
		local first = true
		for line in handle:lines() do
			if first then
				first = false
			else
				local fs, size, used, avail, pct, mount =
					line:match("^(%S+)%s+(%d+)%s+(%d+)%s+(%d+)%s+(%d+)%%%s+(%S.*)$")
				if fs and mount and fs:match("^/dev/") and trim(mount) ~= "/rom" then
					local base = fs:match("^/dev/(sd[a-z]+)")
						or fs:match("^/dev/(nvme%d+n%d+)")
						or fs:match("^/dev/(mmcblk%d+)")
						or ""
					local model = ""
					if base ~= "" then
						local vender = io.open("/sys/block/" .. base .. "/device/vendor", "r")
						local mdl = io.open("/sys/block/" .. base .. "/device/model", "r")
						local v = vender and vender:read("*l") or ""
						local m = mdl and mdl:read("*l") or ""
						if vender then vender:close() end
						if mdl then mdl:close() end
						model = trim(trim(v) .. " " .. trim(m))
					end
					disks[#disks + 1] = {
						fs = fs,
						size = tonumber(size) or 0,
						used = tonumber(used) or 0,
						avail = tonumber(avail) or 0,
						pct = tonumber(pct) or 0,
						mount = trim(mount),
						model = model
					}
				end
			end
		end
		handle:close()
	end
	http.header("Content-Type", "application/json")
	http.write_json({ disks = disks })
end

function action_summary()
	local http = require "luci.http"
	local ctx = require("luci.dispatcher").context
	if http.getenv("REQUEST_METHOD") ~= "GET" then http.status(405); return end
	if not ctx.authsession or ctx.authuser ~= "root" then http.status(403); return end

	local load1, load5, load15 = 0, 0, 0
	local f = io.open("/proc/loadavg", "r")
	if f then
		local line = f:read("*l")
		f:close()
		if line then
			load1, load5, load15 = line:match("([%d%.]+)%s+([%d%.]+)%s+([%d%.]+)")
			load1, load5, load15 = tonumber(load1) or 0, tonumber(load5) or 0, tonumber(load15) or 0
		end
	end

	local uptime = 0
	local up = io.open("/proc/uptime", "r")
	if up then
		local line = up:read("*l")
		up:close()
		if line then uptime = math.floor(tonumber(line:match("^([%d%.]+)")) or 0) end
	end

	local sys = require "luci.sys"
	local ncpu = tonumber(sys.exec("/bin/sh -c 'grep -c ^processor /proc/cpuinfo'")) or 4
	if ncpu and ncpu > 0 then cores = ncpu end

	http.header("Content-Type", "application/json")
	http.write_json({
		load1 = load1,
		load5 = load5,
		load15 = load15,
		uptime = uptime,
		cores = cores
	})
end
