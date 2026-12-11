# S20P: interactive `reboot` goes through the safe-reboot script
# (sync, stop writers, cleanly unmount USB storage, then reboot).
# Emergency plain reboot without those steps: reboot -force
reboot() {
	if [ "$1" = "-force" ] || [ "$1" = "--force" ]; then
		command /sbin/reboot
	else
		/usr/bin/safereboot.sh "$@"
	fi
}
