local sys = require "luci.sys"
local dispatcher = require "luci.dispatcher"

local m = Map("fastnet", translate("FastNet"))
m.description = translate("FastNet provides network testing tools and a Web UI.")

local st = m:section(SimpleSection, translate("Status"))
local running = (sys.call("pidof FastNet >/dev/null") == 0)
local url = dispatcher.build_url("admin", "services", "fastnet", "embed")

st.template = "fastnet/status"
st.running = running
st.url = url

local s = m:section(TypedSection, "fastnet", translate("Settings"))
s.anonymous = true

local enabled = s:option(Flag, "enabled", translate("Enable"))
enabled.default = enabled.enabled

-- Port is fixed: the nginx same-origin proxy and the embed URL both target
-- 127.0.0.1:3200. Making it editable here silently broke the Web UI.
local port = s:option(DummyValue, "port", translate("Listen Port"))
port.default = "3200"
port.description = translate("Fixed at 3200 (nginx same-origin proxy depends on it).")

local token = s:option(Value, "token", translate("API Token"))
token.password = true
token.rmempty = true

local logger = s:option(Flag, "logger", translate("Enable Logging"))
logger.rmempty = true

return m
