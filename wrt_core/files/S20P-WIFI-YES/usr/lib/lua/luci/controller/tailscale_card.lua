module("luci.controller.tailscale_card", package.seeall)

function index()
	entry({"admin", "services", "tailscale", "card"}, call("summary"), nil).leaf = true
	entry({"admin", "services", "tailscale", "card", "summary"}, call("summary"), nil).leaf = true
end

function summary()
	local ubus = require "luci.util".ubus
	local status = ubus("tailscale", "get_status") or {}
	local peers = {}
	local online = 0
	local total = 0
	local self = status.self or {}
	local self_id = tostring(self.id or "")
	local self_ip = tostring(self.ipv4 or status.ipv4 or "")

	for id, peer in pairs(status.peers or {}) do
		local peer_ip = tostring(peer.ip or ""):match("^[^<]*") or ""
		if (self_id ~= "" and tostring(id) == self_id) or
		   (self_ip ~= "" and peer_ip == self_ip) then
			-- The local node is shown in the card hero, not in the peer list.
		else
		total = total + 1
		if peer.online then
			online = online + 1
		end

		local address = tostring(peer.ip or ""):match("^[^<]*") or ""
		peers[#peers + 1] = {
			id = id,
			hostname = peer.hostname or "",
			ip = address,
			online = peer.online and true or false,
			link = peer.linkadress or "",
			rx = tonumber(peer.rx) or 0,
			tx = tonumber(peer.tx) or 0,
			lastseen = peer.lastseen or ""
		}
		end
	end

	table.sort(peers, function(a, b)
		if a.online ~= b.online then
			return a.online
		end
		return (a.hostname or "") < (b.hostname or "")
	end)

	luci.http.prepare_content("application/json")
	luci.http.write_json({
		status = status.status or "unknown",
		ipv4 = status.ipv4 or "",
		domain_name = status.domain_name or "",
		online = online,
		total = total,
		self = {
			hostname = self.hostname or "",
			ipv4 = self.ipv4 or status.ipv4 or "",
			ipv6 = self.ipv6 or "",
			domain_name = self.domain_name or status.domain_name or "",
			rx = tonumber(self.rx) or 0,
			tx = tonumber(self.tx) or 0
		},
		peers = peers
	})
end
