module("luci.controller.sysload", package.seeall)

function index()
	entry({"admin", "services", "sysload", "card", "summary"}, call("action_summary")).leaf = true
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
