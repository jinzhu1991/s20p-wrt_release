module("luci.controller.routerbackup", package.seeall)

local fs = require "nixio.fs"
local uci = require "luci.model.uci"
local sys = require "luci.sys"
local http = require "luci.http"
local template = require "luci.template"
local xml = require "luci.xml"
local dispatcher = require "luci.dispatcher"

function index()
	entry({"admin", "system", "routerbackup"}, call("action_index"), "定时备份", 91).leaf = true
end

local function trim(s)
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function valid_abs_path(path)
	if type(path) ~= "string" or path:sub(1, 1) ~= "/" then return false end
	if path:find("..", 1, true) or path:find("//", 1, true) then return false end
	if path:find("/%./") or path:match("/%.$") then return false end
	if path:find("[^A-Za-z0-9._/-]") then return false end
	return true
end

local function cron_expr(freq, hour, minute, weekday, day, cron)
	if freq == "weekly" then
		return minute .. " " .. hour .. " * * " .. weekday
	elseif freq == "monthly" then
		return minute .. " " .. hour .. " " .. day .. " * *"
	elseif freq == "custom" and cron ~= "" then
		return cron
	end
	return minute .. " " .. hour .. " * * *"
end

local function getcfg()
	local c = uci.cursor()
	local target = c:get("backup", "main", "target") or ""
	local subdir = c:get("backup", "main", "subdir") or "router-backup"
	if target == "" then
		local mounts = fs.readfile("/proc/mounts") or ""
		for line in mounts:gmatch("[^\n]+") do
			local mountpoint = line:match("^%S+%s+(%S+)")
			if mountpoint then
				mountpoint = mountpoint:gsub("\\040", " "):gsub("\\011", "\t")
				if mountpoint:match("^/mnt/[^/]+$") then
					target = mountpoint
					break
				end
			end
		end
	end
	local dir = ""
	if target ~= "" then
		dir = target:gsub("/+$", "") .. "/" .. subdir
	end
	local freq = c:get("backup", "main", "freq") or "daily"
	local hour = c:get("backup", "main", "hour") or "4"
	local minute = c:get("backup", "main", "minute") or "0"
	local weekday = c:get("backup", "main", "weekday") or "0"
	local day = c:get("backup", "main", "day") or "1"
	local cron = c:get("backup", "main", "cron") or ""
	return {
		enabled = c:get("backup", "main", "enabled") == "1",
		target = target,
		subdir = subdir,
		keep = c:get("backup", "main", "keep") or "10",
		freq = freq,
		hour = hour,
		minute = minute,
		weekday = weekday,
		day = day,
		cron = cron,
		cron_line = cron_expr(freq, hour, minute, weekday, day, cron),
		include_config = c:get("backup", "main", "include_config") ~= "0",
		include_docker = c:get("backup", "main", "include_docker") == "1",
		include_opt = c:get("backup", "main", "include_opt") == "1",
		include_iptv = c:get("backup", "main", "include_iptv") == "1",
		include_paths = c:get("backup", "main", "include_paths") or "",
		exclude = c:get_list("backup", "main", "exclude") or {},
		dir = dir,
	}
end

local function is_mountpoint(path)
	if path == "" then return false end
	local mounts = fs.readfile("/proc/mounts") or ""
	for line in mounts:gmatch("[^\n]+") do
		local mountpoint = line:match("^%S+%s+(%S+)")
		if mountpoint then
			mountpoint = mountpoint:gsub("\\040", " "):gsub("\\011", "\t")
			if mountpoint == path then return true end
		end
	end
	return false
end

local function list_backups(dir, mounted)
	local out = {}
	if not mounted or dir == "" or not fs.stat(dir) then return out end
	for name in fs.dir(dir) do
		if name:match("^config%-.+%.tar%.gz$") then
			local p = dir .. "/" .. name
			local st = fs.stat(p)
			out[#out + 1] = {
				name = name,
				path = p,
				size = st and st.size or 0,
				mtime = st and st.mtime or 0,
			}
		end
	end
	table.sort(out, function(a, b) return a.mtime > b.mtime end)
	return out
end

local function human(n)
	if n >= 1048576 then return string.format("%.1f MB", n / 1048576) end
	if n >= 1024 then return string.format("%.1f KB", n / 1024) end
	return tostring(n) .. " B"
end

local function restore_state()
	return (fs.readfile("/var/run/router-restore.status") or ""):gsub("%s+$", "")
end

local function restore_output()
	local data = fs.readfile("/var/run/router-restore.log") or ""
	if #data > 65536 then data = data:sub(-65536) end
	return data
end

local function root_only()
	local ctx = dispatcher.context
	if ctx and ctx.authuser == "root" then
		return true
	end
	http.status(403, "Forbidden")
	return false
end

function action_index()
	local msg = nil
	local action = http.formvalue("action")
	if not root_only() then
		return
	end
	if action then
		if http.getenv("REQUEST_METHOD") ~= "POST" then
			http.status(405, "Method Not Allowed")
			return
		end
		if not dispatcher.test_post_security() then
			return
		end
	end
	if action == "save" then
		local keep = tonumber(trim(http.formvalue("keep") or "10"))
		local target = trim(http.formvalue("target") or "")
		local subdir = trim(http.formvalue("subdir") or "router-backup")
		local freq = trim(http.formvalue("freq") or "daily")
		local hour = tonumber(trim(http.formvalue("hour") or "4"))
		local minute = tonumber(trim(http.formvalue("minute") or "0"))
		local weekday = tonumber(trim(http.formvalue("weekday") or "0"))
		local day = tonumber(trim(http.formvalue("day") or "1"))
		local cron = trim(http.formvalue("cron") or "")
		local include_paths = {}
		local bad_path = nil
		for line in (http.formvalue("include_paths") or ""):gmatch("[^\r\n]+") do
			line = trim(line)
			if line ~= "" then
				if not valid_abs_path(line) then
					bad_path = line
				else
					include_paths[#include_paths + 1] = line
				end
			end
		end

		if not keep or keep < 1 or keep > 100 or keep % 1 ~= 0 then
			msg = "保留份数必须是 1 到 100 的整数"
		elseif target ~= "" and not valid_abs_path(target) then
			msg = "目标挂载点必须是无空格的绝对路径，且不能包含 .、.. 或通配符"
		elseif subdir == "" or subdir:sub(1, 1) == "/" or subdir:find("..", 1, true) or subdir:find("[^A-Za-z0-9._/-]") then
			msg = "子目录只能包含字母、数字、点、下划线、短横线和斜线"
		elseif freq ~= "daily" and freq ~= "weekly" and freq ~= "monthly" and freq ~= "custom" then
			msg = "无效的备份周期"
		elseif not hour or hour < 0 or hour > 23 or not minute or minute < 0 or minute > 59 then
			msg = "时间必须是 0-23 时、0-59 分"
		elseif not weekday or weekday < 0 or weekday > 6 then
			msg = "每周备份的星期必须是 0-6"
		elseif not day or day < 1 or day > 28 then
			msg = "每月备份的日期必须是 1-28"
		elseif freq == "custom" and not cron:match("^[%d%*%,/%-]+ [%d%*%,/%-]+ [%d%*%,/%-]+ [%d%*%,/%-]+ [%d%*%,/%-]+$") then
			msg = "自定义 cron 必须是 5 段，允许数字、*、,、/、-"
		elseif bad_path then
			msg = "自定义路径必须是无空格的绝对路径，且不能包含 .、.. 或通配符：" .. bad_path
		else
			local c = uci.cursor()
			c:set("backup", "main", "enabled", http.formvalue("enabled") == "1" and "1" or "0")
			c:set("backup", "main", "target", target)
			c:set("backup", "main", "subdir", subdir)
			c:set("backup", "main", "keep", tostring(keep))
			c:set("backup", "main", "freq", freq)
			c:set("backup", "main", "hour", tostring(hour))
			c:set("backup", "main", "minute", tostring(minute))
			c:set("backup", "main", "weekday", tostring(weekday))
			c:set("backup", "main", "day", tostring(day))
			c:set("backup", "main", "cron", cron)
			c:set("backup", "main", "include_config", http.formvalue("include_config") == "1" and "1" or "0")
			c:set("backup", "main", "include_docker", http.formvalue("include_docker") == "1" and "1" or "0")
			c:set("backup", "main", "include_opt", http.formvalue("include_opt") == "1" and "1" or "0")
			c:set("backup", "main", "include_iptv", http.formvalue("include_iptv") == "1" and "1" or "0")
			c:set("backup", "main", "include_paths", table.concat(include_paths, " "))
			local ex = {}
			for line in (http.formvalue("exclude") or ""):gmatch("[^\r\n]+") do
				line = trim(line)
				if line ~= "" then ex[#ex + 1] = line end
			end
			c:set_list("backup", "main", "exclude", ex)
			c:commit("backup")
			local sched = (sys.exec("/usr/sbin/router-backup schedule 2>/dev/null") or ""):gsub("\n", " ")
			msg = "配置已保存" .. (sched ~= "" and ("；计划：" .. sched) or "")
		end
	elseif action == "run" then
		local rc = sys.call("/usr/sbin/router-backup >/tmp/routerbackup.out 2>&1")
		msg = "备份退出码：" .. tostring(rc) .. "；" .. (fs.readfile("/tmp/routerbackup.out") or "无输出")
	elseif action == "restore" then
		local file = http.formvalue("file") or ""
		local cfg = getcfg()
		if restore_state() == "running" then
			msg = "已有恢复任务正在运行，请等待完成后再操作"
		elseif cfg.dir ~= "" and file:sub(1, #cfg.dir + 1) == cfg.dir .. "/" and file:match("%.tar%.gz$") then
			file = file:gsub("'", "'\\''")
			local packages = http.formvalue("packages") == "1"
			local want_data = http.formvalue("data") == "1"
			local mode = ""
			if want_data then mode = mode .. "--full " end
			if packages then mode = mode .. "--packages " end
			fs.remove("/var/run/router-restore.status")
			fs.remove("/var/run/router-restore.log")
			sys.call("(/usr/sbin/router-restore " .. mode .. "'" .. file .. "' >/var/run/router-restore.log 2>&1) &")
			msg = "恢复任务已启动；完成后刷新本页查看真实状态和日志"
		else
			msg = "非法的备份文件"
		end
	end

	local cfg = getcfg()
	local mounted = is_mountpoint(cfg.target)
	template.render("routerbackup", {
		cfg = cfg,
		backups = list_backups(cfg.dir, mounted),
		msg = msg,
		human = human,
		esc = xml.pcdata,
		mounted = mounted,
		restore_state = restore_state(),
		restore_output = restore_output(),
	})
end
