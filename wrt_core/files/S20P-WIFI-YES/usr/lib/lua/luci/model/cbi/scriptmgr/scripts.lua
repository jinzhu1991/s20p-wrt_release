local disp = require "luci.dispatcher"
local util = require "luci.util"
local sys = require "luci.sys"

local m, s, o

m = Map("scriptmgr", "脚本与触发器",
	"持久化保存自定义脚本；支持 cron、开机、WAN/LAN、USB、按键触发。脚本以 root 运行，请谨慎填写。")
m.apply_on_parse = false

s = m:section(TypedSection, "script", "脚本")
s.anonymous = true
s.addremove = true
s.sortable = true

o = s:option(Flag, "enabled", "启用")
o.default = "1"
o.rmempty = false

o = s:option(Value, "name", "名称")
o.rmempty = false
o.datatype = "and(minlength(1),maxlength(32))"
o.description = "只能使用字母、数字、下划线、短横线；用于生成 /etc/scripts/<名称>.sh，名称不要重复"
o.validate = function(self, value)
	if not value or not value:match("^[%w_-]+$") then
		return nil, "名称只能包含字母、数字、下划线、短横线"
	end
	local cursor = require "luci.model.uci".cursor()
	for _, section in ipairs(cursor:get_all("scriptmgr", "script") or {}) do
		if section[".name"] ~= self.section and section.name == value then
			return nil, "脚本名称已存在"
		end
	end
	return value
end

o = s:option(Value, "schedule", "Cron 表达式")
o.placeholder = "0 3 * * *"
o.description = "5 段：分 时 日 月 周；留空表示不按 cron 运行"
o.validate = function(self, value)
	if not value or value == "" then
		return value
	end
	local fields = {}
	for field in value:gmatch("%S+") do
		fields[#fields + 1] = field
	end
	if #fields ~= 5 then
		return nil, "需要 5 段 cron 表达式"
	end
	for _, field in ipairs(fields) do
		if not field:match("^[%d%*/,-]+$") then
			return nil, "cron 表达式包含非法字符"
		end
	end
	return value
end

o = s:option(MultiValue, "triggers", "触发器")
o.widget = "checkbox"
o:value("boot", "开机")
o:value("wan-up", "WAN 上线")
o:value("wan-down", "WAN 下线")
o:value("lan-up", "LAN 上线")
o:value("lan-down", "LAN 下线")
o:value("usb-add", "USB 插入")
o:value("usb-remove", "USB 拔出")
o:value("button", "按键")
o:value("manual", "手动")
o.description = "可多选；cron 触发不需要在这里勾选"

o = s:option(Value, "timeout", "超时秒数")
o.default = "300"
o.datatype = "uinteger"
o.rmempty = false

o = s:option(TextValue, "content", "脚本内容")
o.rows = 20
o.rmempty = false
o.description = "建议以 #!/bin/sh 开头；保存后写入 /etc/scripts/<名称>.sh"

o = s:option(DummyValue, "_actions", "操作")
o.rawhtml = true
o.cfgvalue = function(self, section)
	local name = self.map:get(section, "name") or section
	local token = disp.context and disp.context.authtoken or ""
	local run = disp.build_url("admin/services/scriptmgr/run")
	local log = disp.build_url("admin/services/scriptmgr/log") .. "?name=" .. util.urlencode(name)
	return '<form method="post" action="' .. run .. '" style="display:inline">' ..
	       '<input type="hidden" name="name" value="' .. util.pcdata(name) .. '" />' ..
	       '<input type="hidden" name="token" value="' .. util.pcdata(token) .. '" />' ..
	       '<button class="cbi-button cbi-button-action" type="submit">立即运行</button></form> ' ..
	       '<a class="cbi-button" href="' .. log .. '">查看日志</a>'
end

local function reload_scriptmgr()
	sys.call("uci commit scriptmgr >/dev/null 2>&1; /etc/init.d/scriptmgr reload >/dev/null 2>&1")
end

function m.on_after_save(self)
	reload_scriptmgr()
end

function m.on_after_commit(self)
	reload_scriptmgr()
end

return m
