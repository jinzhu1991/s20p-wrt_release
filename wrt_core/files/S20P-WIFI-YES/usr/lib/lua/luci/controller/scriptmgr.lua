module("luci.controller.scriptmgr", package.seeall)

local http = require "luci.http"
local sys = require "luci.sys"
local util = require "luci.util"
local disp = require "luci.dispatcher"
local template = require "luci.template"

function index()
	entry({"admin", "services", "scriptmgr"}, firstchild(), "脚本与触发器", 60).dependent = false
	entry({"admin", "services", "scriptmgr", "scripts"}, cbi("scriptmgr/scripts"), "脚本", 10).leaf = true
	entry({"admin", "services", "scriptmgr", "log"}, call("action_log"), nil, 20).leaf = true
	entry({"admin", "services", "scriptmgr", "run"}, call("action_run"), nil, 30).leaf = true
end

local function safe_name(name)
	return type(name) == "string" and name:match("^[%w_-]+$") ~= nil
end

local function root_only()
	local ctx = disp.context
	if ctx and ctx.authuser == "root" then
		return true
	end
	http.status(403, "Forbidden")
	return false
end

function action_run()
	if not root_only() then return end
	if http.getenv("REQUEST_METHOD") ~= "POST" then
		http.status(405, "Method Not Allowed")
		return
	end
	if not disp.test_post_security() then return end
	local name = http.formvalue("name")
	if safe_name(name) then
		sys.exec("/usr/bin/scriptmgr run " .. util.shellquote(name) .. " manual >/dev/null 2>&1 &")
	end
	http.redirect(disp.build_url("admin/services/scriptmgr/scripts"))
end

function action_log()
	if not root_only() then return end
	local name = http.formvalue("name")
	local log = ""
	if safe_name(name) then
		local f = io.open("/etc/scripts/logs/" .. name .. ".log", "r")
		if f then
			log = f:read("*a") or ""
			f:close()
		end
	end
	template.render("scriptmgr/log", { name = name or "", log = log })
end
