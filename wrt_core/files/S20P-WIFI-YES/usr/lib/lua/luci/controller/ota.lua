module("luci.controller.ota", package.seeall)

function index()
	-- Hidden route: quickstart's firmware tile points here; the real
	-- upgrade UI is LuCI's sysupgrade page at admin/system/flash.
	entry({"admin", "system", "ota"}, call("redirect_flash"), nil, 90).leaf = true
end

function redirect_flash()
	luci.http.redirect(luci.dispatcher.build_url("admin", "system", "flash"))
end
