module("luci.controller.routerbackup", package.seeall)

local fs = require "nixio.fs"
local uci = require "luci.model.uci"
local sys = require "luci.sys"
local http = require "luci.http"
local template = require "luci.template"
local xml = require "luci.xml"

function index()
	entry({"admin", "system", "routerbackup"}, call("action_index"), "定时备份", 91).leaf = true
end

local function trim(s)
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function getcfg()
	local c = uci.cursor()
	local target = c:get("backup", "main", "target") or ""
	local subdir = c:get("backup", "main", "subdir") or "router-backup"
	local dir = ""
	if target ~= "" then
		dir = target:gsub("/+$", "") .. "/" .. subdir
	end
	return {
		enabled = c:get("backup", "main", "enabled") == "1",
		target = target,
		subdir = subdir,
		keep = c:get("backup", "main", "keep") or "10",
		exclude = c:get_list("backup", "main", "exclude") or {},
		dir = dir,
	}
end

local function list_backups(dir)
	local out = {}
	if dir == "" or not fs.stat(dir) then return out end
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

function action_index()
	local msg = nil
	local action = http.formvalue("action")
	if action == "save" then
		local c = uci.cursor()
		c:set("backup", "main", "enabled", http.formvalue("enabled") and "1" or "0")
		c:set("backup", "main", "target", trim(http.formvalue("target") or ""))
		c:set("backup", "main", "subdir", trim(http.formvalue("subdir") or "router-backup"))
		c:set("backup", "main", "keep", trim(http.formvalue("keep") or "10"))
		local ex = {}
		for line in (http.formvalue("exclude") or ""):gmatch("[^\r\n]+") do
			line = trim(line)
			if line ~= "" then ex[#ex + 1] = line end
		end
		c:set_list("backup", "main", "exclude", ex)
		c:commit("backup")
		msg = "配置已保存"
	elseif action == "run" then
		sys.call("/usr/sbin/router-backup >/tmp/routerbackup.out 2>&1")
		msg = "备份结果：" .. (fs.readfile("/tmp/routerbackup.out") or "无输出")
	elseif action == "restore" then
		local file = http.formvalue("file") or ""
		local cfg = getcfg()
		if cfg.dir ~= "" and file:sub(1, #cfg.dir + 1) == cfg.dir .. "/" and file:match("%.tar%.gz$") then
			file = file:gsub("'", "'\\''")
			sys.call("(/usr/sbin/router-restore '" .. file .. "' >/tmp/routerrestore.out 2>&1) &")
			msg = "已开始恢复，设备将在约 5 秒后重启"
		else
			msg = "非法的备份文件"
		end
	end

	local cfg = getcfg()
	template.render("routerbackup", {
		cfg = cfg,
		backups = list_backups(cfg.dir),
		msg = msg,
		human = human,
		esc = xml.pcdata,
		mounted = cfg.dir ~= "" and fs.stat(cfg.dir) ~= nil,
	})
end
