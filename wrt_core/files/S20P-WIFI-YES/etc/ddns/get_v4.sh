#!/bin/sh
# DDNS IPv4 source: pinned to the primary PPPoE WAN (never wanb/wan2)
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
for dev in pppoe-wan wan eth1; do
	ip=$(ip -4 addr show dev "$dev" scope global 2>/dev/null | awk '/inet /{print $2}' | cut -d/ -f1 | head -1)
	[ -n "$ip" ] && { echo "$ip"; exit 0; }
done
exit 1
