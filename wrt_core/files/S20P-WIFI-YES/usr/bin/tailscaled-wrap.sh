#!/bin/sh
# S20P: tailscaled wrapper for log control.
#
# tailscaled logs everything (route monitor, disco, control) to stderr,
# which procd forwards to syslog at daemon.err and floods logread.
# procd stdout/stderr params cannot discard it (0 = inherit procd's
# syslog pipe, a string is ignored), so redirect here instead: with
# UCI log_stdout/log_stderr off (the S20P default) output goes to
# /dev/null; set either to 1 in /etc/config/tailscale and restart the
# service to get syslog logging back for debugging. exec keeps the
# PID/signalling identical to running tailscaled directly.
if [ "$(uci -q get tailscale.settings.log_stderr)" = "1" ] || \
   [ "$(uci -q get tailscale.settings.log_stdout)" = "1" ]; then
	exec /usr/sbin/tailscaled "$@"
else
	exec /usr/sbin/tailscaled "$@" >/dev/null 2>/dev/null
fi
