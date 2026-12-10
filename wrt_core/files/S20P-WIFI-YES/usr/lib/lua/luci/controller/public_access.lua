module("luci.controller.public_access", package.seeall)

local http = require "luci.http"
local sys = require "luci.sys"
local fs = require "nixio.fs"
local util = require "luci.util"
local template = require "luci.template"
local dispatcher = require "luci.dispatcher"
local xml = require "luci.xml"

function index()
	entry({"admin", "services", "public_access"}, call("action_index"), "公网访问", 70).leaf = true
end

local FILES = {
	{ key = "nginx_uci",    label = "/etc/config/nginx",                       path = "/etc/config/nginx",                       kind = "nginx" },
	{ key = "nginx_00",     label = "/etc/nginx/conf.d/00-http.conf",           path = "/etc/nginx/conf.d/00-http.conf",           kind = "nginx" },
	{ key = "nginx_backup",  label = "/etc/nginx/conf.d/backup.conf",             path = "/etc/nginx/conf.d/backup.conf",             kind = "nginx" },
	{ key = "nginx_common", label = "/etc/nginx/conf.d/luci-common.locations",  path = "/etc/nginx/conf.d/luci-common.locations",  kind = "nginx" },
	{ key = "nginx_hsts",   label = "/etc/nginx/conf.d/luci-hsts.locations",    path = "/etc/nginx/conf.d/luci-hsts.locations",    kind = "nginx" },
	{ key = "f2b_jail",     label = "/etc/fail2ban/jail.d/luci.conf",           path = "/etc/fail2ban/jail.d/luci.conf",           kind = "fail2ban" },
	{ key = "f2b_filter",   label = "/etc/fail2ban/filter.d/nginx-luci.conf",   path = "/etc/fail2ban/filter.d/nginx-luci.conf",   kind = "fail2ban" },
}

local function file_by_key(key)
	for _, f in ipairs(FILES) do
		if f.key == key then return f end
	end
end

local function trim(s)
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function readfile(path)
	return fs.readfile(path) or ""
end

local function writefile(path, data)
	return fs.writefile(path, data)
end

local function run(cmd)
	return sys.exec(cmd .. " 2>&1") or ""
end

local function backup(path)
	local dir = "/root/luci-public-backups"
	os.execute("mkdir -p " .. dir .. " && chmod 700 " .. dir)
	local base = path:match("([^/]+)$") or "config"
	local dst = dir .. "/" .. base .. "." .. os.date("%Y%m%d-%H%M%S")
	if os.execute("cp -p " .. util.shellquote(path) .. " " .. util.shellquote(dst) .. " 2>/dev/null") == 0 then
		return dst
	end
	return nil
end

local function restore(path, bak)
	if bak then
		os.execute("cp -p " .. util.shellquote(bak) .. " " .. util.shellquote(path) .. " 2>/dev/null")
	end
end

local function nginx_test()
	return run("nginx -t -c /etc/nginx/uci.conf")
end

local function nginx_apply()
	return run("/etc/init.d/nginx reload")
end

local function f2b_test()
	return run("fail2ban-client -t")
end

local function f2b_apply()
	return run("/etc/init.d/fail2ban restart")
end

local function nginx_status()
	local running = sys.call("pgrep -x nginx >/dev/null 2>&1") == 0
	local listen = run("netstat -lntp 2>/dev/null | grep ':8443 '")
	return {
		running = running,
		listen = listen ~= "" and listen or "未监听 8443",
		test = nginx_test(),
	}
end

local function cert_info(path)
	return run("openssl x509 -in " .. util.shellquote(path) .. " -noout -subject -issuer -dates -ext subjectAltName")
end

local function f2b_status()
	local jails = {}
	local raw = run("fail2ban-client status")
	local list = raw:match("Jail list:%s*([^\n]+)")
	if list then
		for name in list:gmatch("[^,%s]+") do
			local s = run("fail2ban-client status " .. util.shellquote(name))
			local j = {
				name = name,
				raw = s,
				currently_failed = tonumber(s:match("Currently failed:%s*(%d+)")) or 0,
				total_failed = tonumber(s:match("Total failed:%s*(%d+)")) or 0,
				currently_banned = tonumber(s:match("Currently banned:%s*(%d+)")) or 0,
				total_banned = tonumber(s:match("Total banned:%s*(%d+)")) or 0,
				banned = {},
			}
			local bl = s:match("Banned IP list:%s*([^\n]*)")
			if bl then
				for ip in bl:gmatch("%S+") do j.banned[#j.banned + 1] = ip end
			end
			jails[#jails + 1] = j
		end
	end
	return jails, raw
end

local function nft_rules()
	local out = run("nft list table inet f2b-table")
	if out:match("No such file") then
		return "当前没有封禁（nftables 表在首次封禁时创建）"
	end
	return out
end

local function action_message(action, f)
	if action == "nginx_test" then
		local out = nginx_test()
		return out, out:match("successful") and "ok" or "error"
	elseif action == "nginx_reload" then
		local out = nginx_apply()
		return out, out:match("NOT using") and "error" or "ok"
	elseif action == "nginx_restart" then
		return run("/etc/init.d/nginx restart"), "info"
	elseif action == "f2b_test" then
		local out = f2b_test()
		return out, out:match("OK") and "ok" or "error"
	elseif action == "f2b_restart" then
		return f2b_apply(), "info"
	elseif action == "acme_renew" then
		return run("/etc/init.d/acme renew"), "info"
	elseif action == "reset_auth" then
		return run("/usr/bin/luci-public-passwd"), "ok"
	elseif action == "ban" or action == "unban" then
		local jail = http.formvalue("jail") or ""
		local ip = trim(http.formvalue("ip") or "")
		local known = { ["nginx-http-auth"] = true, ["nginx-luci"] = true }
		if not known[jail] then
			return "未知 jail", "error"
		elseif not ip:match("^[0-9a-fA-F:.]+$") or #ip > 45 then
			return "IP 格式不正确", "error"
		end
		local verb = action == "ban" and " banip " or " unbanip "
		return run("fail2ban-client set " .. jail .. verb .. ip), "ok"
	elseif action == "save_file" then
		local content = http.formvalue("content") or ""
		if #content > 262144 then
			return "文件超过 256KB，拒绝保存", "error"
		end
		local bak = backup(f.path)
		if not bak then
			return "备份失败，未写入", "error"
		end
		if not writefile(f.path, content) then
			return "写入失败：" .. f.path, "error"
		end
		os.execute("chmod 644 " .. util.shellquote(f.path) .. " 2>/dev/null")
		if f.kind == "nginx" then
			local apply_out = nginx_apply()
			local test_out = nginx_test()
			if test_out:match("successful") and not apply_out:match("NOT using") then
				return "已保存并 reload nginx。\n\n" .. test_out .. "\n" .. apply_out .. "\n备份：" .. bak, "ok"
			end
			restore(f.path, bak)
			nginx_apply()
			return "nginx 配置校验失败，已自动回滚。\n\n" .. test_out .. "\n" .. apply_out .. "\n备份：" .. bak, "error"
		else
			local test_out = f2b_test()
			if not test_out:match("OK") then
				restore(f.path, bak)
				f2b_apply()
				return "fail2ban 配置校验失败，已自动回滚。\n\n" .. test_out .. "\n备份：" .. bak, "error"
			end
			local apply_out = f2b_apply()
			return "已保存并重启 fail2ban。\n\n" .. test_out .. "\n" .. apply_out .. "\n备份：" .. bak, "ok"
		end
	end
	return nil, nil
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
	local msg, msg_type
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

	local selected = http.formvalue("file") or "nginx_uci"
	local f = file_by_key(selected) or FILES[1]
	selected = f.key

	if action and http.getenv("REQUEST_METHOD") == "POST" then
		msg, msg_type = action_message(action, f)
	end

	local content = readfile(f.path)
	local size = fs.stat(f.path)
	local jails, f2b_raw = f2b_status()

	template.render("public_access", {
		msg = msg,
		msg_type = msg_type or "info",
		action = action or "",
		files = FILES,
		selected = selected,
		file = f,
		content = content,
		file_size = size and size.size or 0,
		nginx = nginx_status(),
		primary_cert = cert_info("/etc/nginx/luci-public.crt"),
		backup_cert = cert_info("/etc/nginx/backup.crt"),
		jails = jails,
		f2b_raw = f2b_raw,
		nft_rules = nft_rules(),
		esc = xml.pcdata,
	})
end
